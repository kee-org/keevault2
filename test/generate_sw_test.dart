import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../tool/generate_sw.dart' hide main;
import '../tool/generate_sw.dart' as tool show run;

/// The build id the worker in [dir] was generated with
String buildIdOf(Directory dir) =>
    RegExp(r"const BUILD_ID = '([0-9a-f]{16})'").firstMatch(File('${dir.path}/sw.js').readAsStringSync())!.group(1)!;

void main() {
  late Directory dir;
  final template = File('web/sw.template.js').readAsStringSync();

  void write(String path, String content) {
    File('${dir.path}/$path')
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(content);
  }

  /// Runs the tool on its own output, as tool/e2e_web does to make variants of a build. With the template beside the worker the
  /// tool takes the files at the root for a new build (see below), so the first run has none: it restores the plain layout and
  /// stops for want of the template, which `flutter build web` brings with every build. Then the real run.
  int runAgain(List<String> args) {
    expect(tool.run(args), 66);
    write('sw.template.js', template);
    return tool.run(args);
  }

  setUp(() {
    dir = Directory.systemTemp.createTempSync('generate_sw_test');
    write('index.html', '<html></html>');
    write('flutter_bootstrap.js', 'boot();');
    write('main.dart.wasm', 'wasm');
    write('manifest.json', '{"name":"Kee Vault","short_name":"Kee Vault"}');
    write('assets/AssetManifest.json', '{}');
    write('sw.template.js', template);
  });
  tearDown(() => dir.deleteSync(recursive: true));

  group('which files are cached', () {
    test('source maps, dotfiles, the worker itself and Flutter\'s own worker are not', () {
      for (final excluded in [
        'main.dart.js.map',
        'canvaskit/canvaskit.js.map',
        'sw.js',
        'sw.template.js',
        'flutter_service_worker.js',
        '.last_build_id',
        'canvaskit/skwasm.js.symbols',
        'assets/.hidden',
      ]) {
        expect(isPrecached(excluded), isFalse, reason: excluded);
      }
      for (final included in [
        'index.html',
        'main.dart.wasm',
        'assets/fonts/Roboto-Regular.ttf',
        'argon2/argon2_worker.js',
      ]) {
        expect(isPrecached(included), isTrue, reason: included);
      }
    });

    test('entries are sorted, use forward slashes and carry the SHA-256 the worker will compute', () {
      write('main.dart.js.map', 'map');
      final entries = collectEntries(dir);
      expect(entries.map((e) => e.url), [
        'assets/AssetManifest.json',
        'flutter_bootstrap.js',
        'index.html',
        'main.dart.wasm',
        'manifest.json',
      ]);
      // echo -n boot(); | openssl dgst -sha256 -binary | base64
      expect(entries.firstWhere((e) => e.url == 'flutter_bootstrap.js').hash, hashBytes(utf8.encode('boot();')));
      expect(hashBytes(utf8.encode('abc')), 'ungWv48Bz+pBQUDeXa4iI7ADYaOWF3qctBD/YfIAFa0=');
      expect(entries.firstWhere((e) => e.url == 'main.dart.wasm').size, 4);
    });
  });

  group('groups (one program and one renderer per browser)', () {
    test('compiled programs and renderer variants have a group, everything else has none', () {
      const expected = {
        'main.dart.wasm': 'dart2wasm',
        'main.dart.mjs': 'dart2wasm',
        'main.dart.js': 'dart2js',
        'main.dart.js_1.part.js': 'dart2js',
        'main.dart.js_12.part.js': 'dart2js',
        'canvaskit/skwasm.js': 'canvaskit/skwasm',
        'canvaskit/skwasm.wasm': 'canvaskit/skwasm',
        'canvaskit/skwasm_heavy.wasm': 'canvaskit/skwasm_heavy',
        'canvaskit/wimp.js': 'canvaskit/wimp',
        'canvaskit/canvaskit.wasm': 'canvaskit/canvaskit',
        'canvaskit/chromium/canvaskit.js': 'canvaskit/chromium',
        'canvaskit/chromium/canvaskit.wasm': 'canvaskit/chromium',
        'canvaskit/webparagraph/canvaskit.wasm': 'canvaskit/webparagraph',
        'index.html': null,
        'flutter.js': null,
        'flutter_bootstrap.js': null,
        'argon2/argon2.wasm': null,
        'assets/fonts/Roboto-Regular.ttf': null,
        'fonts/s/notosans/v1/x.woff2': null,
      };
      for (final MapEntry(key: path, value: group) in expected.entries) {
        expect(groupOf(path), group, reason: path);
      }
    });

    test('the worker gets each file\'s group, and none for shared files', () {
      write('canvaskit/skwasm.wasm', 'renderer');
      final js = renderServiceWorker(template, 'x', collectEntries(dir));
      final list = (json.decode(RegExp(r'const PRECACHE = (\[.*?\]);', dotAll: true).firstMatch(js)!.group(1)!) as List)
          .cast<Map<String, dynamic>>();
      expect(list.firstWhere((e) => e['url'] == 'canvaskit/skwasm.wasm')['group'], 'canvaskit/skwasm');
      expect(list.firstWhere((e) => e['url'] == 'main.dart.wasm')['group'], 'dart2wasm');
      expect(list.firstWhere((e) => e['url'] == 'index.html').containsKey('group'), isFalse);
    });

    test('one browser stores the shared files, the largest program and the largest renderer', () {
      final entries = [
        const PrecacheEntry('index.html', 'h', 10),
        const PrecacheEntry('assets/a', 'h', 20),
        const PrecacheEntry('main.dart.wasm', 'h', 300, 'dart2wasm'),
        const PrecacheEntry('main.dart.mjs', 'h', 5, 'dart2wasm'),
        const PrecacheEntry('main.dart.js', 'h', 200, 'dart2js'),
        const PrecacheEntry('canvaskit/skwasm.wasm', 'h', 4000, 'canvaskit/skwasm'),
        const PrecacheEntry('canvaskit/canvaskit.wasm', 'h', 7000, 'canvaskit/canvaskit'),
      ];
      expect(perBrowserBytes(entries), 10 + 20 + 305 + 7000);
      expect(perBrowserBytes(entries.take(2).toList()), 30);
    });
  });

  group('build id', () {
    test('is stable for identical content and changes when any file changes', () {
      final first = computeBuildId(collectEntries(dir));
      expect(computeBuildId(collectEntries(dir)), first);
      expect(first, matches(RegExp(r'^[0-9a-f]{16}$')));
      write('main.dart.wasm', 'wasm2');
      expect(computeBuildId(collectEntries(dir)), isNot(first));
    });

    test('changes when a file is added or renamed', () {
      final first = computeBuildId(collectEntries(dir));
      write('extra.txt', 'x');
      expect(computeBuildId(collectEntries(dir)), isNot(first));
    });
  });

  group('rendering', () {
    test('fills in the build id and a valid precache list', () {
      final entries = collectEntries(dir);
      final js = renderServiceWorker(template, 'abc123', entries);
      expect(js, contains("const BUILD_ID = 'abc123';"));
      expect(js, isNot(contains('__BUILD_ID__')));
      expect(js, isNot(contains('__PRECACHE__')));
      final listText = RegExp(r'const PRECACHE = (\[.*?\]);', dotAll: true).firstMatch(js)!.group(1)!;
      final list = json.decode(listText) as List;
      expect(list, hasLength(entries.length));
      expect(list.first, {'url': 'assets/AssetManifest.json', 'hash': entries.first.hash});
    });

    test('refuses a template without placeholders', () {
      expect(() => renderServiceWorker('nothing here', 'x', []), throwsFormatException);
    });
  });

  test('the manifest name gets the stage suffix', () {
    final result = json.decode(applyNameSuffix('{"name":"Kee Vault","short_name":"Kee Vault","id":"/"}', ' (beta)'));
    expect(result['name'], 'Kee Vault (beta)');
    expect(result['short_name'], 'Kee Vault (beta)');
    expect(result['id'], '/');
  });

  test('the size report shows the totals, the shared files by directory and the groups', () {
    final report = describeSize([
      const PrecacheEntry('a.js', 'h', 1048576),
      const PrecacheEntry('assets/x', 'h', 2097152),
      const PrecacheEntry('assets/y', 'h', 1048576),
      const PrecacheEntry('main.dart.wasm', 'h', 1048576, 'dart2wasm'),
      const PrecacheEntry('main.dart.js', 'h', 2097152, 'dart2js'),
    ]);
    expect(report, contains('5 files, 7.00 MiB; one browser stores at most 6.00 MiB'));
    expect(report, contains('Every browser: 3 files, 4.00 MiB'));
    expect(report, contains('assets/'));
    expect(report, contains('(top level)'));
    expect(report, contains('dart2js'));
  });

  group('download progress sizes', () {
    test('are the sizes of the files of each group, and nothing else', () {
      write('main.dart.mjs', 'mjs!');
      write('canvaskit/skwasm.wasm', 'x' * 10);
      write('assets/AssetManifest.bin', 'ignored');
      expect(bootFileSizes(collectEntries(dir)), {
        'dart2wasm': {'main.dart.wasm': 4, 'main.dart.mjs': 4},
        'canvaskit/skwasm': {'canvaskit/skwasm.wasm': 10},
      });
    });

    test('are written into the page script, in place of the marker', () {
      final rendered = renderBootstrap('var BOOT_FILES = $bootGroupsMarker;', {
        'dart2wasm': {'main.dart.wasm': 4},
      });
      expect(rendered, 'var BOOT_FILES = {"dart2wasm":{"main.dart.wasm":4}};');
    });

    test('a script without the marker is left alone', () {
      expect(
        renderBootstrap('boot();', {
          'a': {'b': 1},
        }),
        'boot();',
      );
    });

    test('the real page script has the marker, and the generator fills it in before the worker lists the script', () {
      final real = File('web/flutter_bootstrap.js').readAsStringSync();
      expect(real, contains(bootGroupsMarker));
      write('flutter_bootstrap.js', real);
      expect(tool.run([dir.path]), 0);
      final script = File('${dir.path}/${buildDirFor(buildIdOf(dir))}flutter_bootstrap.js');
      final written = script.readAsStringSync();
      expect(written, isNot(contains(bootGroupsMarker)));
      // relative to the build directory, which is where the page resolves them
      expect(written, contains('{"dart2wasm":{"main.dart.wasm":4}}'));
      // the worker verifies the hash of the script as served, so it must be the hash of the finished script
      expect(File('${dir.path}/sw.js').readAsStringSync(), contains(hashBytes(script.readAsBytesSync())));
    });
  });

  group('layout: every build in its own directory', () {
    test('files are found, grouped and excluded by their path within the build', () {
      expect(withoutBuildDir('b/0123456789abcdef/main.dart.wasm'), 'main.dart.wasm');
      expect(withoutBuildDir('main.dart.wasm'), 'main.dart.wasm');
      // not a build directory: left alone
      expect(withoutBuildDir('b/short/main.dart.wasm'), 'b/short/main.dart.wasm');
      expect(groupOf('b/0123456789abcdef/canvaskit/chromium/canvaskit.wasm'), 'canvaskit/chromium');
      expect(groupOf('b/0123456789abcdef/main.dart.wasm'), 'dart2wasm');
      expect(groupOf('b/0123456789abcdef/assets/AssetManifest.bin'), isNull);
      expect(isPrecached('b/0123456789abcdef/flutter_service_worker.js'), isFalse);
      expect(isPrecached('b/0123456789abcdef/canvaskit/skwasm.js.symbols'), isFalse);
      expect(isPrecached('b/0123456789abcdef/main.dart.wasm'), isTrue);
    });

    test("Flutter's version.json is deleted: the app knows its version at build time", () {
      write('version.json', '{"version":"1.0.0","build_number":"1"}');
      expect(tool.run([dir.path]), 0);
      final id = buildIdOf(dir);
      expect(File('${dir.path}/version.json').existsSync(), isFalse);
      expect(File('${dir.path}/b/$id/version.json').existsSync(), isFalse);
      expect(File('${dir.path}/sw.js').readAsStringSync(), isNot(contains('version.json')));
    });

    test('index.html links point into the build directory, except absolute ones, fragments and the manifest', () {
      const html = '''
<base href="/">
<link rel="icon" href="favicon.png">
<link rel="manifest" href="manifest.json">
<link rel="stylesheet" href="https://example.com/a.css">
<link rel="x" href="//cdn.example.com/a.css">
<link rel="y" href="data:image/png;base64,AAAA">
<a href="#section">in page</a>
<img src="icons/Icon.png" alt="">
<source srcset="icons/Icon-dark.png" media="(prefers-color-scheme: dark)">
<script src="flutter_bootstrap.js" async></script>''';
      final result = versionIndexHtml(html, 'b/x/');
      expect(result, contains('<base href="/">'));
      expect(result, contains('href="b/x/favicon.png"'));
      expect(result, contains('href="manifest.json"'));
      expect(result, contains('href="https://example.com/a.css"'));
      expect(result, contains('href="//cdn.example.com/a.css"'));
      expect(result, contains('href="data:image/png;base64,AAAA"'));
      expect(result, contains('href="#section"'));
      expect(result, contains('src="b/x/icons/Icon.png"'));
      expect(result, contains('srcset="b/x/icons/Icon-dark.png"'));
      expect(result, contains('src="b/x/flutter_bootstrap.js"'));
    });

    test('the manifest keeps its identity, start URL and scope and gets icon URLs inside the build directory', () {
      final result = json.decode(
        versionManifest(
          '{"id":"/","start_url":"./","scope":"./","icons":[{"src":"icons/a.png"},{"src":"/abs.png"},{"src":"https://x/y.png"}]}',
          'b/x/',
        ),
      ) as Map<String, dynamic>;
      expect([result['id'], result['start_url'], result['scope']], ['/', './', './']);
      expect((result['icons'] as List).map((i) => i['src']), ['b/x/icons/a.png', '/abs.png', 'https://x/y.png']);
    });

    test('only the entry points stay at the root, and the worker lists the files with their directory', () {
      expect(tool.run([dir.path]), 0);
      final id = buildIdOf(dir);
      expect(dir.listSync().map((e) => e.path.split('/').last).toList()..sort(), [
        'b',
        'index.html',
        'manifest.json',
        'sw.js',
      ]);
      expect(Directory('${dir.path}/b').listSync().map((e) => e.path.split('/').last), [id]);
      for (final moved in ['main.dart.wasm', 'flutter_bootstrap.js', 'assets/AssetManifest.json']) {
        expect(File('${dir.path}/b/$id/$moved').existsSync(), isTrue, reason: moved);
        expect(File('${dir.path}/$moved').existsSync(), isFalse, reason: moved);
      }
      final sw = File('${dir.path}/sw.js').readAsStringSync();
      expect(sw, contains('"url": "b/$id/main.dart.wasm"'));
      expect(sw, contains('"url": "index.html"'));
      expect(sw, contains('"url": "manifest.json"'));
      expect(sw, isNot(contains('"url": "main.dart.wasm"')));
    });

    test('the worker lists index.html and the manifest as they are served, with the directory in them', () {
      write('index.html', '<script src="flutter_bootstrap.js"></script>');
      write('manifest.json', '{"name":"Kee Vault","short_name":"Kee Vault","icons":[{"src":"icons/a.png"}]}');
      expect(tool.run([dir.path]), 0);
      final id = buildIdOf(dir);
      final sw = File('${dir.path}/sw.js').readAsStringSync();
      for (final name in ['index.html', 'manifest.json']) {
        final served = File('${dir.path}/$name');
        expect(served.readAsStringSync(), contains('b/$id/'), reason: name);
        expect(sw, contains(hashBytes(served.readAsBytesSync())), reason: name);
      }
    });

    test('running the tool on its own output gives the same build, and a changed file gives a new directory', () {
      write('index.html', '<script src="flutter_bootstrap.js"></script>');
      expect(tool.run([dir.path]), 0);
      final first = buildIdOf(dir);
      final html = File('${dir.path}/index.html').readAsStringSync();
      expect(runAgain([dir.path]), 0);
      expect(buildIdOf(dir), first);
      expect(File('${dir.path}/index.html').readAsStringSync(), html);
      expect(Directory('${dir.path}/b').listSync(), hasLength(1));

      // a variant, as tool/e2e_web makes them
      write('b/$first/extra.txt', 'x');
      expect(runAgain([dir.path]), 0);
      final second = buildIdOf(dir);
      expect(second, isNot(first));
      expect(File('${dir.path}/b/$second/extra.txt').existsSync(), isTrue);
      expect(Directory('${dir.path}/b/$first').existsSync(), isFalse);
      expect(File('${dir.path}/index.html').readAsStringSync(), contains('b/$second/'));
      expect(File('${dir.path}/index.html').readAsStringSync(), isNot(contains('b/$first/')));
    });

    test(
      'a template beside the worker means a new build landed on top: the old build directory and worker are dropped',
      () {
        expect(tool.run([dir.path]), 0);
        final first = buildIdOf(dir);
        // what `flutter build web` leaves when it runs over the previous output: new files at the root, the template, and the
        // old build directory and worker still there
        write('main.dart.wasm', 'new wasm');
        write('sw.template.js', template);
        expect(tool.run([dir.path]), 0);
        expect(buildIdOf(dir), isNot(first));
        expect(Directory('${dir.path}/b').listSync(), hasLength(1));
        expect(File('${dir.path}/b/${buildIdOf(dir)}/main.dart.wasm').readAsStringSync(), 'new wasm');
      },
    );

    test('refuses to run where b/ is something else', () {
      write('b/readme.txt', 'not ours');
      expect(() => tool.run([dir.path]), throwsStateError);
    });
  });

  group('stages and the files for search engines, AI agents and link previews', () {
    const stagedIndex = '''<head>
  <!-- kv-stage-head -->
  <meta name="robots" content="noindex, nofollow">
  <!-- /kv-stage-head -->
  <script src="landing_mode.js"></script>
</head>''';

    test('production is indexed and names its canonical URL; other stages ask not to be indexed', () {
      final prod = applyStageHead(stagedIndex, 'prod');
      expect(prod, contains('<link rel="canonical" href="https://keevault.pm/">'));
      expect(prod, contains('<meta property="og:image" content="https://keevault.pm/social.png">'));
      expect(prod, isNot(contains('robots')));
      final beta = applyStageHead(stagedIndex, 'beta');
      expect(beta, contains('<meta name="robots" content="noindex, nofollow">'));
      expect(beta, contains('<meta property="og:url" content="https://app-beta.kee.pm/">'));
      expect(beta, isNot(contains('canonical')));
      // made again for another stage, as when the tool runs on its own output
      expect(applyStageHead(prod, 'beta'), beta);
      expect(applyStageHead(stagedIndex, 'dev'), contains('https://app-dev.kee.pm:8087/social.png'));
    });

    test('refuses an unknown stage or a page without the markers', () {
      expect(() => applyStageHead(stagedIndex, 'staging'), throwsArgumentError);
      expect(() => applyStageHead('<head></head>', 'prod'), throwsFormatException);
      write('index.html', stagedIndex);
      expect(tool.run([dir.path, '--stage=staging']), 64);
    });

    test('robots.txt allows everything in production only, which also has a sitemap', () {
      expect(robotsTxt('prod'), contains('Allow: /'));
      expect(robotsTxt('prod'), contains('Sitemap: https://keevault.pm/sitemap.xml'));
      expect(robotsTxt('beta'), contains('Disallow: /'));
      expect(sitemapXml('prod'), contains('<loc>https://keevault.pm/</loc>'));
    });

    test('--stage writes the files, which stay at the root and are not precached', () {
      write('index.html', stagedIndex);
      write('llms.txt', '# Kee Vault');
      write('social.png', 'png');
      write('landing_mode.js', 'mode();');
      expect(tool.run([dir.path, '--stage=prod']), 0);
      final id = buildIdOf(dir);
      for (final name in ['robots.txt', 'sitemap.xml', 'llms.txt', 'social.png']) {
        expect(File('${dir.path}/$name').existsSync(), isTrue, reason: name);
        expect(isPrecached(name), isFalse, reason: name);
      }
      final index = File('${dir.path}/index.html').readAsStringSync();
      expect(index, contains('canonical'));
      expect(index, contains('src="b/$id/landing_mode.js"'));
      final sw = File('${dir.path}/sw.js').readAsStringSync();
      expect(sw, contains('"url": "b/$id/landing_mode.js"'));
      expect(sw, isNot(contains('robots.txt')));
      expect(sw, isNot(contains('social.png')));

      // the same output made for beta: not indexed, and no sitemap
      write('sw.template.js', template);
      expect(tool.run([dir.path, '--stage=beta']), 0);
      expect(File('${dir.path}/robots.txt').readAsStringSync(), contains('Disallow: /'));
      expect(File('${dir.path}/sitemap.xml').existsSync(), isFalse);
      expect(File('${dir.path}/index.html').readAsStringSync(), contains('noindex'));
    });

    test('without --stage nothing is written for crawlers and the page keeps its development content', () {
      write('index.html', stagedIndex);
      expect(tool.run([dir.path]), 0);
      expect(File('${dir.path}/robots.txt').existsSync(), isFalse);
      expect(File('${dir.path}/index.html').readAsStringSync(), contains('noindex'));
    });

    test('fails when index.html is too large for a page that must appear at once', () {
      write('index.html', 'x' * (maxIndexHtmlBytes + 1));
      expect(tool.run([dir.path]), 1);
    });

    test('the real page has the stage markers and stays within its budget', () {
      final html = File('web/index.html').readAsStringSync();
      expect(applyStageHead(html, 'prod'), contains('canonical'));
      expect(File('web/index.html').lengthSync(), lessThan(maxIndexHtmlBytes));
    });
  });

  group('command line', () {
    test('writes sw.js, removes the template and applies the suffix', () {
      expect(tool.run([dir.path, '--name-suffix= (dev)']), 0);
      final sw = File('${dir.path}/sw.js').readAsStringSync();
      expect(sw, contains("const BUILD_ID = '"));
      expect(File('${dir.path}/sw.template.js').existsSync(), isFalse);
      expect(json.decode(File('${dir.path}/manifest.json').readAsStringSync())['name'], 'Kee Vault (dev)');
      // the hash recorded for the manifest is that of the renamed manifest, since the worker verifies what is served
      final manifestHash = hashBytes(File('${dir.path}/manifest.json').readAsBytesSync());
      expect(sw, contains(manifestHash));
    });

    test('the generated worker is valid JavaScript', () {
      tool.run([dir.path]);
      final check = Process.runSync('node', ['--check', '${dir.path}/sw.js']);
      expect(check.exitCode, 0, reason: '${check.stderr}');
    }, skip: Process.runSync('node', ['--version']).exitCode != 0 ? 'node is not installed' : false);

    test('fails when over the size budget but still writes the worker', () {
      expect(tool.run([dir.path, '--max-bytes=10']), 1);
      expect(File('${dir.path}/sw.js').existsSync(), isTrue);
    });

    test('the budget counts what one browser stores, not every renderer variant', () {
      write('canvaskit/skwasm.wasm', 'x' * 1000);
      write('canvaskit/canvaskit.wasm', 'x' * 2000);
      expect(tool.run([dir.path]), 0);
      // the files as deployed: index.html and the manifest are a little longer for the directory they name
      final deployed = collectEntries(dir);
      final perBrowser = perBrowserBytes(deployed);
      expect(perBrowser, lessThan(deployed.fold<int>(0, (sum, e) => sum + e.size)));
      expect(runAgain([dir.path, '--max-bytes=$perBrowser']), 0);
      expect(runAgain([dir.path, '--max-bytes=${perBrowser - 1}']), 1);
    });

    test('rejects a directory that is not a build', () {
      dir.deleteSync(recursive: true);
      dir = Directory.systemTemp.createTempSync('generate_sw_test');
      expect(tool.run([dir.path]), 66);
      expect(tool.run([]), 64);
    });
  });
}
