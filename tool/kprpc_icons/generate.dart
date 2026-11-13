// Writes assets/kprpc/standard_icons.json: the 69 KeePass standard icons (index 0 to 68, PwIcon order) as base64 PNG.
//
// The source is Kee Vault 1's icon map (kprpc/icons.ts, `iconMap`). With --keepass <dir> the tool also checks the order
// against KeePass's own client icon set (Ext/Images_Client_16 in the KeePass source, whose file names start with the
// index, C00_ to C68_): each icon, composited on white, must be closest to the KeePass image of its own index.
//
// Usage (from the repository root):
//   dart run tool/kprpc_icons/generate.dart <path to kprpc/icons.ts> [--keepass <path to Ext/Images_Client_16>]
//
// The script exits non-zero when the source does not hold 69 PNGs or when the order check fails.

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:image/image.dart' as img;

const _outputPath = 'assets/kprpc/standard_icons.json';
const _expectedCount = 69;

void main(List<String> args) {
  final sourceArg = args.where((a) => !a.startsWith('--')).firstOrNull;
  final keepassIndex = args.indexOf('--keepass');
  final keepassDir = keepassIndex >= 0 && keepassIndex + 1 < args.length ? args[keepassIndex + 1] : null;
  if (sourceArg == null) {
    stderr.writeln('usage: dart run tool/kprpc_icons/generate.dart <kprpc/icons.ts> [--keepass <dir>]');
    exit(64);
  }

  final icons = _readIconMap(File(sourceArg).readAsStringSync());
  if (icons.length != _expectedCount) {
    stderr.writeln('expected $_expectedCount icons in iconMap, found ${icons.length}');
    exit(1);
  }
  final decoded = <img.Image>[];
  for (var i = 0; i < icons.length; i++) {
    final image = img.decodePng(base64.decode(icons[i]));
    if (image == null) {
      stderr.writeln('icon $i is not a PNG');
      exit(1);
    }
    decoded.add(image);
  }
  stdout.writeln('${icons.length} PNG icons, sizes: ${{for (final d in decoded) '${d.width}x${d.height}'}}');

  if (keepassDir != null && !_checkOrder(decoded, keepassDir)) exit(1);

  File(_outputPath)
    ..createSync(recursive: true)
    ..writeAsStringSync('${jsonEncode(icons)}\n');
  stdout.writeln('wrote $_outputPath');
}

/// The base64 strings of `export const iconMap = [ "...", ... ]`.
List<String> _readIconMap(String source) {
  final start = source.indexOf('iconMap = [');
  if (start < 0) throw const FormatException('no iconMap in the source');
  final end = source.indexOf('];', start);
  final body = source.substring(start, end);
  return RegExp(r'"([A-Za-z0-9+/=]+)"').allMatches(body).map((m) => m.group(1)!).toList();
}

/// True when every icon is nearest to the KeePass image with its own index.
bool _checkOrder(List<img.Image> icons, String keepassDir) {
  final files =
      Directory(keepassDir)
          .listSync()
          .whereType<File>()
          .where((f) => RegExp(r'/C\d\d_[^/]*\.png$').hasMatch(f.path))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));
  if (files.length != icons.length) {
    stderr.writeln('expected ${icons.length} KeePass images in $keepassDir, found ${files.length}');
    return false;
  }
  final references = [for (final f in files) _flatten(img.decodePng(f.readAsBytesSync())!)];
  var ok = true;
  for (var i = 0; i < icons.length; i++) {
    final own = _flatten(icons[i]);
    var best = 0;
    var bestError = double.infinity;
    for (var j = 0; j < references.length; j++) {
      final error = _meanError(own, references[j]);
      if (error < bestError) {
        bestError = error;
        best = j;
      }
    }
    if (best != i) {
      stderr.writeln('icon $i is nearest to KeePass image $best (${files[best].uri.pathSegments.last})');
      ok = false;
    }
  }
  stdout.writeln(ok ? 'order check: every icon is nearest to its own KeePass index' : 'order check failed');
  return ok;
}

/// RGB over white, one value per channel, so transparent pixels with different colour values compare equal.
Float64List _flatten(img.Image image) {
  final out = Float64List(image.width * image.height * 3);
  var o = 0;
  for (var y = 0; y < image.height; y++) {
    for (var x = 0; x < image.width; x++) {
      final p = image.getPixel(x, y);
      final a = p.a / 255.0;
      out[o++] = p.r * a + 255 * (1 - a);
      out[o++] = p.g * a + 255 * (1 - a);
      out[o++] = p.b * a + 255 * (1 - a);
    }
  }
  return out;
}

double _meanError(Float64List a, Float64List b) {
  if (a.length != b.length) return double.infinity;
  var sum = 0.0;
  for (var i = 0; i < a.length; i++) {
    sum += (a[i] - b[i]).abs();
  }
  return sum / a.length;
}
