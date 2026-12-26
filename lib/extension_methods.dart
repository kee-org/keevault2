import 'dart:collection';
import 'dart:typed_data';

import 'package:collection/collection.dart' show IterableExtension;
import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_inapp_purchase/flutter_inapp_purchase.dart';
import 'package:kdbx/kdbx.dart';
// ignore: implementation_imports
import 'package:kdbx/src/kdbx_xml.dart';
import 'package:keevault/config/platform.dart';
import 'package:keevault/kdf_cache.dart';
import 'package:keevault/logging/logger.dart';
import 'package:keevault/vault_settings/vault_display_name.dart';
import 'package:keevault/web/browser_online.dart';
import 'package:keevault/web/connectivity_monitor.dart';
import 'package:keevault/vault_backend/exceptions.dart';
import 'package:argon2_ffi_base/argon2_ffi_base.dart';

import 'colors.dart';

extension StringExt on String {
  String? takeUnlessBlank() => nullIfBlank();
  String? nullIfBlank() {
    if (isEmpty) {
      return null;
    }
    return this;
  }

  String prepend(String prefix) => '$prefix$this';
}

extension KdbxFileUsernames on KdbxFile {
  /// Returns all unique, non-empty usernames in the database.
  List<String> get allUsernames {
    final entries = body.rootGroup.getAllEntriesExceptBin().values;
    final usernames = entries
        .map((e) => e.getString(KdbxKeyCommon.USER_NAME)?.getText().trim() ?? '')
        .where((u) => u.isNotEmpty)
        .toSet()
        .toList(growable: false);
    return usernames;
  }
}

extension KdbxFileDisplayName on KdbxFile {
  /// The vault's name for display: the database name if not blank, else the root group name, else 'My Kee Vault'
  String get displayName => vaultDisplayName(this);
}

extension KdbxObjectDeletion on KdbxObject {
  /// Whether deleting this entry or group removes it for good (and so cannot be undone): it is already in the bin, or
  /// the vault's bin is disabled. Otherwise deleting moves it to the bin. Delete confirmations choose their wording
  /// with this.
  bool get isDeletedPermanently => isInRecycleBin || !file!.isRecycleBinEnabled;
}

extension StringToInt on String {
  int toInt() => int.parse(this);
}

extension ListOptGet<T> on List<T> {
  T? optGet(int index) => length > index ? this[index] : null;
}

extension EdgeInsetsExt on EdgeInsets {
  EdgeInsets get onlyTop => EdgeInsets.only(top: top);
}

extension ObjectExt<T> on T {
  T? takeIf(bool Function(T that) predicate) => predicate(this) ? this : null;
  R let<R>(R Function(T that) op) => op(this);
}

Argon2Arguments createArgon2Args(Uint8List key, KdfType kdfType, VarDictionary kdfParameters) {
  return Argon2Arguments(
    key,
    KdfField.salt.read(kdfParameters)!,
    KdfField.memory.read(kdfParameters)! ~/ 1024,
    KdfField.iterations.read(kdfParameters)!,
    32,
    KdfField.parallelism.read(kdfParameters)!,
    kdfType == KdfType.Argon2id ? 2 : 0,
    KdfField.version.read(kdfParameters)!,
  );
}

extension KdbxFileKDF on KdbxFile {
  /// The Argon2 run that derives this file's key from its credentials. Throws for a file that does not use Argon2 (an AES
  /// file has no memory parameter).
  Argon2Arguments get kdfArguments {
    final kdfParameters = header.readKdfParameters;
    return createArgon2Args(credentials.getHash(), KeyEncrypterKdf.kdfTypeFor(kdfParameters), kdfParameters);
  }

  Future<String> get kdfCacheKey async {
    // The KDF type is part of the key (Argon2id is type 2, Argon2d type 0). Argon2d keeps its existing key so that
    // cached quick unlock data stays valid.
    return await KeeVaultKdfCache().argon2ArgumentsKey(kdfArguments);
  }

  bool ensureLatestVersion() {
    if (header.version < KdbxVersion.V4_1) {
      upgrade(4, 1);
      return true;
    }
    return false;
  }

  List<String> get trimmedTags {
    return tags.map((tag) => tag.trim()).where((tag) => tag.isNotEmpty).toSet().toList(growable: false);
  }
}

extension KdbxEntryColor on KdbxEntry {
  EntryColor? get color {
    final c = backgroundColor.get() ?? KdbxColor.nullColor;
    final colorString = c.rgb;
    return colorString.isNotEmpty ? entryColorFromHex(colorString) : null;
  }

  set color(EntryColor? color) {
    backgroundColor.set(kdbxColors[color]);
  }
}

extension KdbxGroupRecursion on KdbxGroup {
  /// Returns all entries of this group and all sub groups, except for the recycle bin
  LinkedHashMap<String, KdbxEntry> getAllEntriesExceptBin() {
    // ignore: prefer_collection_literals
    final flattenedEntries = LinkedHashMap<String, KdbxEntry>();

    final binUuid = file!.recycleBin?.uuid.uuid;

    groups.forEach((key, value) {
      if (key != binUuid) {
        flattenedEntries.addAll(value.getAllEntries());
      }
    });
    return flattenedEntries..addAll(entries);
  }
}

extension DioHelperHandleException on DioException {
  Future<void> handle(String context, StackTrace s, int retriesRemaining, loginRequiredHandler) async {
    // The request was made and the server responded with a status code
    // that falls out of the range of 2xx and is also not 304.
    if (response != null) {
      switch (response!.statusCode) {
        case 404:
          throw KeeNotFoundException();
        case 403:
          await loginRequiredHandler();
          return;
        case 402:
          throw KeeExceededQuotaException();
        case 400:
          throw KeeInvalidRequestException();
        case 409:
          throw KeeServerConflictException();
        case 500:
          if (retriesRemaining > 0) return;
          throw KeeServerFailException();
        default:
          if (retriesRemaining > 0) return;
          throw KeeUnexpectedException('[$context] DioException with invalid response', this, s);
      }
    } else if (retriesRemaining > 0) {
      return;
    } else {
      // Something happened in setting up or sending the request that triggered an Error
      if (type == DioExceptionType.connectionTimeout || type == DioExceptionType.connectionError) {
        // A browser reports a CORS failure to the page in exactly the same way as a lack of connectivity and we would
        // then silently fall back to offline mode, so leave a clue for support and development.
        if (KeeVaultPlatform.isWeb && browserIsOnline == true) {
          l.w(
            '[$context] Connection failed although the browser reports being online. This is probably a CORS, '
            'content security policy or tracker-blocker problem rather than a lack of connectivity. Request: '
            '${requestOptions.uri.origin}',
          );
        }
        ConnectivityMonitor.instance.noteTransportFailure();
        throw KeeServerUnreachableException();
      }
      if (type == DioExceptionType.receiveTimeout || type == DioExceptionType.sendTimeout) {
        throw KeeServerTimeoutException();
      }
      if (type == DioExceptionType.badCertificate ||
          type == DioExceptionType.cancel ||
          type == DioExceptionType.unknown) {
        throw KeeServerUnreachableException();
      }
      throw KeeUnexpectedException('[$context] DioException with no response', this, s);
    }
  }
}

String? enumToString(Enum? o) => o?.toString().split('.').last;

T? enumFromString<T>(Iterable<T> values, String value) {
  return values.firstWhereOrNull((type) => type.toString().split('.').last == value);
}

extension KVPurchasedItem on Purchase {
  String get keeVaultSubscriptionId {
    final prefix = this is PurchaseAndroid ? 'gp_' : 'ap_';
    if (KeeVaultPlatform.isIOS) {
      // Apple does not give us the information needed to derive this information
      //TODO:f: maybe now available in purchaseToken with StoreKit2 but we already
      // have implemented support for the ID to be changed upon receiving the real
      // ID from the server so not likely to be worth changing this.
      return prefix;
    }
    return prefix + (purchaseToken ?? '');
  }
}
