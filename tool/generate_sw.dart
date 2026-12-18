// Turns a finished `flutter build web` output into a deployable, offline-capable site: names the manifest for the stage,
// moves the build into its own directory, lists every file with its SHA-256 (and, for the compiled programs and renderer
// variants, its group) and writes sw.js from web/sw.template.js (spec 8.6).
//
//   dart run tool/generate_sw.dart build/web [--stage=prod] [--name-suffix=" (beta)"] [--max-bytes=22000000]
//
// Run it after `flutter build web` (see tool/build_web.sh). The build id is derived from the file contents, so the same
// build always produces the same worker and any change to any file makes browsers install a new version.
//
// Layout: Flutter gives its files the same names in every build (main.dart.wasm ...), so a CDN or browser holding the
// previous build's copy cannot be told apart from the new one, and a visitor could be served files from two builds.
// Instead every file except the few entry points moves to `b/<build id>/`, a path that has never existed before and whose
// content never changes, so it can be cached forever and never needs purging. What stays at the site root are the files
// that must live at fixed URLs and say which build is current: index.html (its links point into the build directory),
// manifest.json (its icon URLs likewise) and sw.js. Flutter's version.json is deleted: the app knows its version at build
// time (lib/app_package_info.dart), and a file at a fixed URL could only name the newest build, not the one that runs. flutter_bootstrap.js finds its own directory at run time
// and tells Flutter's loader to use it. Running the tool again on its own output first restores the plain layout.
//
// --stage (dev, beta or prod) makes the files that differ between stages: the part of index.html between its kv-stage-head
// markers (indexing, canonical and absolute URLs) and robots.txt and sitemap.xml, so that only production is indexed.
// Without it, index.html keeps its development-server content and those files are not written.
//
// --max-bytes is a budget for what one browser stores: every file outside a group, plus the largest program and the
// largest renderer (the worker stores only the program and renderer that browser uses, see web/sw.template.js).
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';

/// Files that stay at the site root because their URL is fixed or they say which build is current (see the header)
const rootFiles = {'index.html', 'manifest.json', 'sw.js', 'sw.template.js', ...crawlerFiles};

/// Files at fixed URLs for search engines, AI agents and link previews. The app never uses them, so they are not precached.
const crawlerFiles = {'robots.txt', 'sitemap.xml', 'llms.txt', 'social.png'};

/// The most index.html may weigh: it carries the first-visit page, which must appear at once
const maxIndexHtmlBytes = 40 * 1024;

/// Where each stage's web app is served (the same as EnvironmentConfig.webUrl)
const stageOrigins = {
  'dev': 'https://app-dev.kee.pm:8087',
  'beta': 'https://app-beta.kee.pm',
  'prod': 'https://keevault.pm',
};

final _stageHead = RegExp(r'(<!-- kv-stage-head -->)[\s\S]*?(\s*<!-- /kv-stage-head -->)');

/// [html] with the part between its kv-stage-head markers made for [stage]: production is indexed and names its canonical
/// URL; other stages ask not to be. Link previews get absolute URLs on the stage's own origin.
String applyStageHead(String html, String stage) {
  final origin = stageOrigins[stage];
  if (origin == null) throw ArgumentError.value(stage, 'stage', 'not one of ${stageOrigins.keys.join(', ')}');
  if (!_stageHead.hasMatch(html)) throw const FormatException('index.html is missing its kv-stage-head markers');
  final lines = [
    if (stage == 'prod')
      '<link rel="canonical" href="$origin/">'
    else
      '<meta name="robots" content="noindex, nofollow">',
    '<meta property="og:url" content="$origin/">',
    '<meta property="og:image" content="$origin/social.png">',
  ];
  return html.replaceFirstMapped(_stageHead, (m) => '${m.group(1)}\n  ${lines.join('\n  ')}${m.group(2)}');
}

/// robots.txt for [stage]: everything may be crawled in production, nothing elsewhere
String robotsTxt(String stage) => stage == 'prod'
    ? 'User-agent: *\nAllow: /\n\nSitemap: ${stageOrigins[stage]}/sitemap.xml\n'
    : 'User-agent: *\nDisallow: /\n';

/// sitemap.xml for production: the app's one page
String sitemapXml(String stage) =>
    '<?xml version="1.0" encoding="UTF-8"?>\n'
    '<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n'
    '  <url><loc>${stageOrigins[stage]}/</loc></url>\n'
    '</urlset>\n';

/// Makes the files that differ between stages (see the header)
void applyStage(Directory root, String stage) {
  final index = File('${root.path}/index.html');
  index.writeAsStringSync(applyStageHead(index.readAsStringSync(), stage));
  File('${root.path}/robots.txt').writeAsStringSync(robotsTxt(stage));
  final sitemap = File('${root.path}/sitemap.xml');
  if (stage == 'prod') {
    sitemap.writeAsStringSync(sitemapXml(stage));
  } else if (sitemap.existsSync()) {
    sitemap.deleteSync();
  }
}

final _buildDirPrefix = RegExp(r'^b/[0-9a-f]{16}/');

/// The path of a file relative to its build, without the `b/<build id>/` directory it is deployed in
String withoutBuildDir(String relativePath) => relativePath.replaceFirst(_buildDirPrefix, '');

/// Not part of the precache: source maps are for developers, and the worker files cannot list themselves.
bool isPrecached(String path) {
  final relativePath = withoutBuildDir(path);
  if (relativePath.endsWith('.map')) return false;
  // Engine debug symbols are never fetched by the app
  if (relativePath.endsWith('.symbols')) return false;
  if (relativePath.startsWith('.') || relativePath.contains('/.')) return false;
  if (crawlerFiles.contains(path)) return false;
  const excluded = {
    'sw.js',
    'sw.template.js',
    // Flutter's own (deprecated) worker, which this app does not use
    'flutter_service_worker.js',
  };
  return !excluded.contains(relativePath);
}

/// The optional part of the build a file belongs to, or null for a file that every browser needs. Flutter's loader picks
/// one compiled program (`dart2wasm` or `dart2js`) and one renderer variant (`canvaskit/...`) per browser, and the worker
/// stores only those.
String? groupOf(String path) {
  final relativePath = withoutBuildDir(path);
  if (RegExp(r'^main\.dart\b.*\.(wasm|mjs)$').hasMatch(relativePath)) return 'dart2wasm';
  if (RegExp(r'^main\.dart\.js(_.*\.part\.js)?$').hasMatch(relativePath)) return 'dart2js';
  if (relativePath.startsWith('canvaskit/')) {
    // A variant in its own directory (canvaskit/chromium/, canvaskit/webparagraph/) or a family of files next to each
    // other (canvaskit/skwasm.js and canvaskit/skwasm.wasm)
    final rest = relativePath.substring('canvaskit/'.length);
    final slash = rest.indexOf('/');
    return 'canvaskit/${slash >= 0 ? rest.substring(0, slash) : rest.split('.').first}';
  }
  return null;
}

class PrecacheEntry {
  const PrecacheEntry(this.url, this.hash, this.size, [this.group]);

  /// Relative to the site root, with '/' separators
  final String url;

  /// base64 SHA-256 of the file contents, as the worker computes it
  final String hash;
  final int size;

  /// See [groupOf]
  final String? group;
}

String hashBytes(List<int> bytes) => base64.encode(sha256.convert(bytes).bytes);

List<PrecacheEntry> collectEntries(Directory root) {
  final prefix = root.absolute.path.endsWith(Platform.pathSeparator)
      ? root.absolute.path
      : root.absolute.path + Platform.pathSeparator;
  final entries = <PrecacheEntry>[];
  for (final entity in root.listSync(recursive: true, followLinks: false)) {
    if (entity is! File) continue;
    final relative = entity.absolute.path.substring(prefix.length).replaceAll(Platform.pathSeparator, '/');
    if (!isPrecached(relative)) continue;
    final bytes = entity.readAsBytesSync();
    entries.add(PrecacheEntry(relative, hashBytes(bytes), bytes.length, groupOf(relative)));
  }
  entries.sort((a, b) => a.url.compareTo(b.url));
  return entries;
}

String computeBuildId(List<PrecacheEntry> entries) {
  final text = entries.map((e) => '${e.url}:${e.hash}').join('\n');
  return sha256.convert(utf8.encode(text)).toString().substring(0, 16);
}

String renderServiceWorker(String template, String buildId, List<PrecacheEntry> entries) {
  if (!template.contains('__BUILD_ID__') || !template.contains('__PRECACHE__')) {
    throw const FormatException('The service worker template is missing its placeholders');
  }
  final list = entries.map((e) => {'url': e.url, 'hash': e.hash, 'group': ?e.group}).toList();
  return template
      .replaceFirst('__BUILD_ID__', buildId)
      .replaceFirst('__PRECACHE__', const JsonEncoder.withIndent('  ').convert(list));
}

/// What the loading page measures its download progress against: the size of each file of each group (the compiled
/// programs and renderer variants), which are most of what a first visit downloads. Group name -> file -> bytes.
Map<String, Map<String, int>> bootFileSizes(List<PrecacheEntry> entries) {
  final groups = <String, Map<String, int>>{};
  for (final e in entries) {
    final group = e.group;
    if (group != null) (groups[group] ??= {})[e.url] = e.size;
  }
  return groups;
}

/// The marker in web/flutter_bootstrap.js that [renderBootstrap] fills in. Without it (the development server serves the
/// unprocessed file) the loading page simply has no progress bar.
const bootGroupsMarker = '/*__KV_BOOT_GROUPS__*/{}';

/// Returns [bootstrap] with the sizes of the downloads the loading page reports progress on, or as it was when it has no
/// [bootGroupsMarker]
String renderBootstrap(String bootstrap, Map<String, Map<String, int>> groups) {
  return bootstrap.replaceFirst(bootGroupsMarker, json.encode(groups));
}

/// Gives the manifest the stage's display name, for example "Kee Vault (beta)"
String applyNameSuffix(String manifestJson, String suffix) {
  final manifest = json.decode(manifestJson) as Map<String, dynamic>;
  manifest['name'] = '${manifest['name']}$suffix';
  manifest['short_name'] = '${manifest['short_name']}$suffix';
  return '${const JsonEncoder.withIndent('    ').convert(manifest)}\n';
}

/// Bytes per group; the key null holds the files every browser needs
Map<String?, int> groupBytes(List<PrecacheEntry> entries) {
  final bytes = <String?, int>{};
  for (final e in entries) {
    bytes[e.group] = (bytes[e.group] ?? 0) + e.size;
  }
  return bytes;
}

/// The most one browser stores: every file outside a group, plus the largest program and the largest renderer
int perBrowserBytes(List<PrecacheEntry> entries) {
  final bytes = groupBytes(entries);
  int largest(String prefix) =>
      bytes.entries.where((e) => e.key?.startsWith(prefix) ?? false).map((e) => e.value).fold(0, max);
  return (bytes[null] ?? 0) + largest('dart2') + largest('canvaskit/');
}

/// A short report of what is precached: totals, the files every browser stores by top-level directory, and the groups
String describeSize(List<PrecacheEntry> entries) {
  String mb(int bytes) => '${(bytes / 1048576).toStringAsFixed(2)} MiB';
  final shared = entries.where((e) => e.group == null).toList();
  final byDirectory = <String, int>{};
  for (final e in shared) {
    final path = withoutBuildDir(e.url);
    final directory = path.contains('/') ? '${path.split('/').first}/' : '(top level)';
    byDirectory[directory] = (byDirectory[directory] ?? 0) + e.size;
  }
  final groups = groupBytes(entries).entries.where((e) => e.key != null).toList()
    ..sort((a, b) => b.value.compareTo(a.value));
  final directories = byDirectory.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
  final total = entries.fold<int>(0, (sum, e) => sum + e.size);
  return [
    'Precache: ${entries.length} files, ${mb(total)}; one browser stores at most ${mb(perBrowserBytes(entries))}',
    '  Every browser: ${shared.length} files, ${mb(shared.fold(0, (sum, e) => sum + e.size))}',
    for (final e in directories) '    ${e.key.padRight(24)} ${mb(e.value)}',
    '  One program and one renderer per browser:',
    for (final e in groups) '    ${e.key!.padRight(24)} ${mb(e.value)}',
  ].join('\n');
}

/// The directory, relative to the site root and ending in '/', that holds a build's files
String buildDirFor(String buildId) => 'b/$buildId/';

final _relativeUrlAttribute = RegExp(r'\b(src|href|srcset)="([^"]*)"');

/// True for a URL that is a path relative to the page (or the manifest), as opposed to an absolute one, a fragment or a
/// URL with a scheme
bool _isRelativeFile(String url) =>
    url.isNotEmpty &&
    !url.startsWith('/') &&
    !url.startsWith('#') &&
    !RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*:').hasMatch(url);

/// [html] with every relative file link pointing into [buildDir]. The page stays at the root, and so does the manifest
/// its link names.
String versionIndexHtml(String html, String buildDir) {
  return html.replaceAllMapped(_relativeUrlAttribute, (match) {
    final url = match.group(2)!;
    if (!_isRelativeFile(url) || url == 'manifest.json') return match.group(0)!;
    return '${match.group(1)}="$buildDir$url"';
  });
}

/// [manifestJson] with the icon (and screenshot) URLs pointing into [buildDir]. The manifest itself is a root file.
String versionManifest(String manifestJson, String buildDir) {
  final manifest = json.decode(manifestJson) as Map<String, dynamic>;
  void rewrite(Object? images) {
    if (images is! List) return;
    for (final image in images) {
      if (image is Map<String, dynamic> && image['src'] is String && _isRelativeFile(image['src'] as String)) {
        image['src'] = '$buildDir${image['src']}';
      }
    }
  }

  rewrite(manifest['icons']);
  rewrite(manifest['screenshots']);
  for (final shortcut in (manifest['shortcuts'] as List?) ?? const []) {
    if (shortcut is Map<String, dynamic>) rewrite(shortcut['icons']);
  }
  return '${const JsonEncoder.withIndent('    ').convert(manifest)}\n';
}

/// Moves everything except [rootFiles] into `b/<buildId>/` (deleting version.json, see the header) and points index.html
/// and manifest.json there
void moveIntoBuildDir(Directory root, String buildId) {
  final buildDir = buildDirFor(buildId);
  final target = Directory('${root.path}/$buildDir');
  if (Directory('${root.path}/b').existsSync()) {
    throw StateError('${root.path}/b exists already: it is where the build directories go');
  }
  target.createSync(recursive: true);
  for (final entity in root.listSync(followLinks: false)) {
    final name = entity.path.substring(root.path.length + 1);
    if (rootFiles.contains(name) || name == 'b') continue;
    if (name == 'version.json') {
      entity.deleteSync();
      continue;
    }
    entity.renameSync('${target.path}/$name');
  }
  final index = File('${root.path}/index.html');
  if (index.existsSync()) index.writeAsStringSync(versionIndexHtml(index.readAsStringSync(), buildDir));
  final manifest = File('${root.path}/manifest.json');
  if (manifest.existsSync()) manifest.writeAsStringSync(versionManifest(manifest.readAsStringSync(), buildDir));
}

/// If [root] is this tool's own output, restores the plain `flutter build web` layout (and removes the worker, which
/// is generated again). Lets the tool run on its output, as tool/e2e_web does to make variants of a build.
void restorePlainLayout(Directory root) {
  final worker = File('${root.path}/sw.js');
  if (!worker.existsSync()) return;
  // `flutter build web` writes into the existing directory without clearing it, and always copies the template afresh
  // (this tool deletes it when done). So a template beside a worker means a new build landed on top of old output: the
  // files at the root are the new ones, and the old build directory and worker are stale and must not be moved over them.
  if (File('${root.path}/sw.template.js').existsSync()) {
    final stale = Directory('${root.path}/b');
    if (stale.existsSync()) stale.deleteSync(recursive: true);
    worker.deleteSync();
    return;
  }
  final match = RegExp(r"const BUILD_ID = '([0-9a-f]{16})'").firstMatch(worker.readAsStringSync());
  if (match == null) return;
  final buildDir = buildDirFor(match.group(1)!);
  final directory = Directory('${root.path}/$buildDir');
  if (!directory.existsSync()) return;
  for (final entity in directory.listSync(followLinks: false)) {
    entity.renameSync('${root.path}/${entity.path.substring(directory.path.length)}');
  }
  Directory('${root.path}/b').deleteSync(recursive: true);
  for (final name in ['index.html', 'manifest.json']) {
    final file = File('${root.path}/$name');
    if (file.existsSync()) file.writeAsStringSync(file.readAsStringSync().replaceAll(buildDir, ''));
  }
  worker.deleteSync();
}

/// Returns the process exit code (a Dart `main` cannot: its return value is ignored)
int run(List<String> args) {
  final positional = args.where((a) => !a.startsWith('--')).toList();
  if (positional.length != 1) {
    stderr.writeln(
      'Usage: dart run tool/generate_sw.dart <build/web> [--stage=dev|beta|prod] [--name-suffix=" (beta)"] [--max-bytes=N]',
    );
    return 64;
  }
  String option(String name, String fallback) {
    final prefix = '--$name=';
    return args.where((a) => a.startsWith(prefix)).map((a) => a.substring(prefix.length)).followedBy([fallback]).first;
  }

  final root = Directory(positional.single);
  if (root.existsSync()) restorePlainLayout(root);
  final templateFile = File('${root.path}/sw.template.js');
  if (!templateFile.existsSync()) {
    stderr.writeln('${templateFile.path} not found. Is this the output of `flutter build web`?');
    return 66;
  }
  final suffix = option('name-suffix', '');
  final manifest = File('${root.path}/manifest.json');
  // Also without a suffix, so that the manifest is always in the form this tool writes: the build id then does not depend
  // on how the input was formatted, and running the tool on its own output gives the same build
  if (manifest.existsSync()) {
    manifest.writeAsStringSync(applyNameSuffix(manifest.readAsStringSync(), suffix));
  }

  // The page's script carries the sizes of what it downloads, and is itself one of the files the worker stores, so it must
  // be finished before the list is made
  final bootstrap = File('${root.path}/flutter_bootstrap.js');
  if (bootstrap.existsSync()) {
    bootstrap.writeAsStringSync(renderBootstrap(bootstrap.readAsStringSync(), bootFileSizes(collectEntries(root))));
  }

  if (!collectEntries(root).any((e) => e.url == 'index.html')) {
    stderr.writeln('index.html missing from ${root.path}');
    return 66;
  }
  final stage = option('stage', '');
  if (stage.isNotEmpty) {
    if (!stageOrigins.containsKey(stage)) {
      stderr.writeln('Unknown stage $stage');
      return 64;
    }
    applyStage(root, stage);
  }
  // The id comes from the files as built, so that it can name the directory they are then moved into
  final buildId = computeBuildId(collectEntries(root));
  moveIntoBuildDir(root, buildId);
  final entries = collectEntries(root);
  File('${root.path}/sw.js').writeAsStringSync(renderServiceWorker(templateFile.readAsStringSync(), buildId, entries));
  templateFile.deleteSync();

  stdout.writeln('Service worker build id $buildId');
  stdout.writeln(describeSize(entries));
  final indexBytes = File('${root.path}/index.html').lengthSync();
  if (indexBytes > maxIndexHtmlBytes) {
    stderr.writeln('index.html is $indexBytes bytes, over the budget of $maxIndexHtmlBytes for the first-visit page');
    return 1;
  }
  final maxBytes = int.tryParse(option('max-bytes', ''));
  final perBrowser = perBrowserBytes(entries);
  if (maxBytes != null && perBrowser > maxBytes) {
    stderr.writeln('One browser can store $perBrowser bytes, over the budget of $maxBytes');
    return 1;
  }
  return 0;
}

void main(List<String> args) {
  exitCode = run(args);
}
