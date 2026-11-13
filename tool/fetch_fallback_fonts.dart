// Downloads the Noto fallback fonts that the Flutter web engine would otherwise fetch from fonts.gstatic.com at run time
// (which breaks offline use and the content security policy) into web/fonts/s/, the layout that `fontFallbackBaseUrl:
// 'fonts/s/'` expects. The list of fonts and their versioned paths comes from the engine itself, so run this again
// (with the same flutter version that builds the app) whenever Flutter is upgraded.
//
//   dart run tool/fetch_fallback_fonts.dart [--flutter-root=PATH] [--groups=notocoloremoji,notosanssymbols2,...] [--list]
//
// The default groups are the ones that cover emoji and common symbols. Scripts that are not here (for example CJK) show
// as boxes in the web app until they are added; each group is a few hundred KB to several MB so add only what is needed
// and re-check the precache size budget (see web/fonts/README.md).
import 'dart:io';

const defaultGroups = ['notocoloremoji', 'notosanssymbols2', 'notosanssymbols', 'notosansmath', 'notosans'];

Future<void> main(List<String> args) async {
  String? root;
  var groups = defaultGroups;
  var listOnly = false;
  for (final a in args) {
    if (a.startsWith('--flutter-root=')) root = a.substring('--flutter-root='.length);
    if (a.startsWith('--groups=')) groups = a.substring('--groups='.length).split(',');
    if (a == '--list') listOnly = true;
  }
  root ??= Platform.environment['FLUTTER_ROOT'] ?? File(Platform.resolvedExecutable).parent.parent.parent.parent.path;
  final data = File('$root/bin/cache/flutter_web_sdk/lib/ui/src/engine/font_fallback_data.dart');
  if (!data.existsSync()) {
    stderr.writeln('Cannot find ${data.path}. Pass --flutter-root.');
    exit(1);
  }
  final fonts = RegExp(r"NotoFont\(\s*'([^']+)',\s*'([^']+)'")
      .allMatches(data.readAsStringSync())
      .map((m) => m.group(2)!)
      .toList();
  final byGroup = <String, List<String>>{};
  for (final path in fonts) {
    byGroup.putIfAbsent(path.split('/').first, () => []).add(path);
  }
  if (listOnly) {
    byGroup.forEach((g, files) => stdout.writeln('$g (${files.length} files)'));
    return;
  }
  final client = HttpClient();
  var total = 0;
  for (final group in groups) {
    for (final path in byGroup[group] ?? const <String>[]) {
      final target = File('web/fonts/s/$path')..parent.createSync(recursive: true);
      if (target.existsSync()) {
        total += target.lengthSync();
        continue;
      }
      final request = await client.getUrl(Uri.parse('https://fonts.gstatic.com/s/$path'));
      final response = await request.close();
      if (response.statusCode != 200) {
        stderr.writeln('${response.statusCode} for $path');
        exit(1);
      }
      await response.pipe(target.openWrite());
      total += target.lengthSync();
    }
  }
  client.close();
  stdout.writeln('web/fonts/s now holds ${groups.length} groups, $total bytes');
}
