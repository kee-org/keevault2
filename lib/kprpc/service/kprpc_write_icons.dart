/// The icon of an incoming entry, as KeePassRPC's `IconConverter.dtoToIcon` chooses it (plan §7.3, §8.1).
///
/// Order, as in C#: a standard index, then a custom icon id (refId), then a base64 PNG. A base64 PNG that is one of the
/// standard icons becomes that index. Any other PNG is decoded, reduced to the size limit and added to the vault as a
/// custom icon, unless the vault already has the same PNG.
library;

import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as imagelib;
import 'package:kdbx/kdbx.dart' as k;
import 'package:keevault/kprpc/dto/icon.dart';

/// The result of [kprpcIconFromDto].
class KprpcIconChoice {
  const KprpcIconChoice({required this.matched, this.standard = k.KdbxIcon.Key, this.custom});

  /// No icon was chosen: the entry keeps the default icon (C# `dtoToIcon` returns false).
  static const KprpcIconChoice none = KprpcIconChoice(matched: false);

  /// True when a standard icon was matched or a custom icon was found or added (C# returns true).
  final bool matched;

  /// The standard icon. Only used when [custom] is null.
  final k.KdbxIcon standard;

  /// The custom icon, or null for a standard icon.
  final k.KdbxUuid? custom;
}

final RegExp _hex32 = RegExp(r'^[0-9a-fA-F]{32}$');

/// Chooses the icon for [icon] (null means the DTO had none). [standardIconsBase64] is the standard icon list, with
/// the index as the icon id. [maxImageSize] is 64 with `KPRPC_FEATURE_ICON_REFERENCES` and 16 without it, as C# uses.
///
/// Differences from C#, all for values that KeePass does not produce: an index outside the standard icon range gives
/// no match (C# stores the number), and an image that cannot be decoded gives no match (C# gives no match too). The
/// resize keeps the sizes C# asks for, but the PNG bytes come from the `image` package, not GDI+, so a new custom
/// icon is not byte-identical to the one KeePassRPC would store. Duplicates are found by comparing these bytes.
KprpcIconChoice kprpcIconFromDto(
  k.KdbxFile file,
  Icon? icon, {
  required List<String> standardIconsBase64,
  required int maxImageSize,
}) {
  if (icon == null) return KprpcIconChoice.none;

  final index = icon.index;
  if (index != null && index.isNotEmpty) {
    final value = int.tryParse(index.trim());
    if (value != null) {
      if (value < 0 || value >= k.KdbxIcon.values.length) return KprpcIconChoice.none;
      return KprpcIconChoice(matched: true, standard: k.KdbxIcon.values[value]);
    }
  }

  final refId = icon.refId;
  if (refId != null && _hex32.hasMatch(refId)) {
    return KprpcIconChoice(matched: true, custom: _uuidFromHex(refId));
  }

  return _fromBase64(file, icon.base64, standardIconsBase64, maxImageSize);
}

KprpcIconChoice _fromBase64(k.KdbxFile file, String? data, List<String> standard, int maxImageSize) {
  if (data == null || data.isEmpty) return KprpcIconChoice.none;

  final standardIndex = standard.indexOf(data);
  if (standardIndex >= 0 && standardIndex < k.KdbxIcon.values.length) {
    return KprpcIconChoice(matched: true, standard: k.KdbxIcon.values[standardIndex]);
  }

  final Uint8List bytes;
  try {
    bytes = base64.decode(data);
  } on FormatException {
    return KprpcIconChoice.none;
  }
  final decoded = imagelib.decodeImage(bytes);
  if (decoded == null) return KprpcIconChoice.none;

  // C#: new Bitmap(img, new Size(min(max, width), min(max, height))), which is the same size when nothing is too big.
  final width = math.min(maxImageSize, decoded.width);
  final height = math.min(maxImageSize, decoded.height);
  final sized = width == decoded.width && height == decoded.height
      ? decoded
      : imagelib.copyResize(decoded, width: width, height: height);
  final png = Uint8List.fromList(imagelib.encodePng(sized));

  final meta = file.body.meta;
  for (final existing in meta.customIcons.values) {
    if (_sameBytes(existing.data, png)) {
      return KprpcIconChoice(matched: true, custom: existing.uuid);
    }
  }
  final uuid = k.KdbxUuid.random();
  meta.addCustomIcon(k.KdbxCustomIcon(uuid: uuid, data: png));
  return KprpcIconChoice(matched: true, custom: uuid);
}

k.KdbxUuid _uuidFromHex(String hex) {
  final bytes = Uint8List(16);
  for (var i = 0; i < 16; i++) {
    bytes[i] = int.parse(hex.substring(i * 2, i * 2 + 2), radix: 16);
  }
  return k.KdbxUuid.fromBytes(bytes);
}

bool _sameBytes(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
