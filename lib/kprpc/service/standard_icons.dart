/// The KeePass standard icons (index 0 to 68, PwIcon order) as base64 PNG, for DTO v2 icons without references and for
/// `AllIcons`. The data is `assets/kprpc/standard_icons.json`, made by `tool/kprpc_icons/generate.dart`.
library;

import 'dart:convert';

import 'package:flutter/services.dart';

/// The asset path, as listed in pubspec.yaml under `assets/kprpc/`.
const String kprpcStandardIconsAsset = 'assets/kprpc/standard_icons.json';

/// KeePass has 69 standard icons, 0 (Key) to 68 (BlackBerry).
const int kprpcStandardIconCount = 69;

/// Reads the standard icon list from its JSON text. Throws [FormatException] unless it is an array of
/// [kprpcStandardIconCount] non-empty base64 strings.
List<String> parseKprpcStandardIcons(String json) {
  final decoded = jsonDecode(json);
  if (decoded is! List) throw const FormatException('The standard icons must be a JSON array');
  if (decoded.length != kprpcStandardIconCount) {
    throw FormatException('The standard icons must have $kprpcStandardIconCount items, not ${decoded.length}');
  }
  return [
    for (final item in decoded)
      if (item is String && item.isNotEmpty)
        item
      else
        throw const FormatException('Each standard icon must be a non-empty base64 string'),
  ];
}

/// Loads the standard icons from the app's asset bundle. Tests pass their own [bundle] or use placeholder icons.
Future<List<String>> loadKprpcStandardIcons({AssetBundle? bundle}) async {
  final text = await (bundle ?? rootBundle).loadString(kprpcStandardIconsAsset);
  return parseKprpcStandardIcons(text);
}
