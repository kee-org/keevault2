import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:http_parser/http_parser.dart' show parseHttpDate;
import 'package:kdbx/kdbx.dart';
import 'package:keevault/password_strength.dart';
import 'package:keevault/vault_backend/user.dart';

import 'kdbx_format_factory.dart';
import 'locked_vault_file.dart';
import 'logging/logger.dart';
import 'sync_record.dart';
import 'vault_backend/exceptions.dart';
import 'vault_backend/storage_item.dart';
import 'vault_backend/storage_service.dart';
import 'vault_backend/user_service.dart';

import 'package:keevault/extension_methods.dart';

// Orchestrate loading a kdbx file from some service and process that into a model that this app can work with
class RemoteVaultRepository {
  final UserService userService;
  final StorageService storageService;

  RemoteVaultRepository(this.userService, this.storageService);

  // KdbxFormat orchestrates methods for dealing with files and data streams in the form of a kdbx file
  static KdbxFormat kdbxFormat() {
    return createKdbxFormat();
  }

  Future<LockedVaultFile?> download(User user, Credentials? credentials, String? lastRemoteEtag) async {
    final lockedFile = await _downloadPrimaryFile(user, credentials, lastRemoteEtag);
    return lockedFile;
  }

  Future<LockedVaultFile> downloadWithoutEtagCheck(User user, Credentials? credentials) async {
    final lockedFile = await _downloadPrimaryFile(user, credentials, null);
    return lockedFile!;
  }

  /// The ETag of the server's copy, normalised ([SyncRecord.normaliseEtag])
  Future<String> latestEtag(User user) =>
      _withFreshLinksIfRefused(user, 'check version', (siList) => _headPrimaryFile(user, siList));

  Future<LockedVaultFile> upload(User user, LockedVaultFile vault) => _withFreshLinksIfRefused(
    user,
    'upload',
    (siList) => _putPrimaryFile(user, vault.kdbxBytes, siList, vault.credentials),
  );

  Future<List<StorageItem>> _storageItems(User user) async {
    final siList = await storageService.list(user);
    if (siList.isEmpty) {
      throw KeeMissingPrimaryDBException();
    }
    return siList;
  }

  /// Runs [request] with the storage links, and once more with new ones if the storage refuses it. The links are
  /// presigned URLs that expire (and are reused for a few minutes), so a refusal is first taken to mean an expired link,
  /// as Kee Vault 1 did, and only a second one to mean that the user has to sign in again. Before, the first refusal
  /// asked for the password, or (with changes open) to save first, which then failed the same way again.
  Future<T> _withFreshLinksIfRefused<T>(
    User user,
    String operation,
    Future<T> Function(List<StorageItem> siList) request,
  ) async {
    try {
      return await request(await _storageItems(user));
    } on _LinkRefused {
      l.w('[sync] The storage refused the $operation link; trying again with new links');
      storageService.forgetLinks();
      try {
        return await request(await _storageItems(user));
      } on _LinkRefused {
        throw KeeLoginRequiredException();
      }
    }
  }

  Future<LockedVaultFile> create(User user, StrengthAssessedCredentials credentialsWithStrength) async {
    final credentials = credentialsWithStrength.credentials;
    final vault = kdbxFormat().create(
      credentials,
      'My Kee Vault',
      generator: 'Kee Vault 2',
      header: credentialsWithStrength.createNewKdbxHeader(),
    );
    final lockedFile = LockedVaultFile(await vault.save(), DateTime.now(), credentials, null, null);
    await storageService.create(user, lockedFile);

    // We skip the redownloading of the file we just uploaded. That means we can't know
    // the etag, etc. from S3 but it is faster this way and we don't risk AWS race
    // conditions causing failures to download the file. Only consider implementing
    // a reliable download operation if we can't avoid the need for that metadata.

    // We don't call list again because we already have the SI list from the create response.
    // However, that means we bypass some of the storage token caching code paths and
    // thus if bugs after sign-up occur, this is worth closer inspection.
    //final lockedFile = await _getPrimaryFile(user, credentials, [si]);
    return lockedFile;
  }

  Future<LockedVaultFile?> _downloadPrimaryFile(User user, Credentials? kdbxCredentials, String? lastRemoteEtag) {
    return _withFreshLinksIfRefused(user, 'download', (siList) async {
      if (lastRemoteEtag != null) {
        final latestEtag = await _headPrimaryFile(user, siList);
        if (SyncRecord.sameEtag(latestEtag, lastRemoteEtag)) {
          return null;
        }
      }
      return _getPrimaryFile(user, kdbxCredentials, siList);
    });
  }

  Future<LockedVaultFile> _getPrimaryFile(User user, Credentials? kdbxCredentials, List<StorageItem> siList) async {
    if (siList[0].urls == null) {
      throw Exception('Missing URLs from storage service.');
    }
    final dlUrl = siList[0].urls!.dl;
    final dio = Dio(
      BaseOptions(connectTimeout: Duration(milliseconds: 20000), receiveTimeout: Duration(milliseconds: 30000)),
    );
    var retriesRemaining = 3;
    do {
      retriesRemaining--;
      try {
        var response = await dio.get(
          dlUrl,
          options: Options(responseType: ResponseType.bytes, headers: _notFromCache),
        );
        final fileModifiedAt = parseHttpDate(response.headers['last-modified']![0]);
        final etag = SyncRecord.normaliseEtag(response.headers['etag']![0]);
        final versionId = response.headers['x-amz-version-id']![0];
        return LockedVaultFile(response.data, fileModifiedAt, kdbxCredentials, etag, versionId);
      } on DioException catch (e, s) {
        await e.handle('Get primary file', s, retriesRemaining, () async {
          throw _LinkRefused();
        });
      } on Exception {
        continue;
      }
    } while (retriesRemaining > 0);
    throw KeeUnexpectedException('Failed to get primary file for unknown reason');
  }

  Future<LockedVaultFile> _putPrimaryFile(
    User user,
    Uint8List fileData,
    List<StorageItem> siList,
    Credentials? credentials,
  ) async {
    if (siList[0].urls == null) {
      throw Exception('Missing URLs from storage service.');
    }
    final ulUrl = siList[0].urls!.ul;
    final dio = Dio(
      BaseOptions(connectTimeout: Duration(milliseconds: 20000), sendTimeout: Duration(milliseconds: 30000)),
    );
    var retriesRemaining = 3;
    do {
      retriesRemaining--;
      try {
        final response = await dio.put(
          ulUrl,
          // Dio sets content-length itself for byte data and the browser adapter removes it (browsers forbid scripts
          // from setting it).
          data: fileData,
          options: Options(responseType: ResponseType.bytes, headers: {'content-type': 'binary/octet-stream'}),
        );
        final etag = SyncRecord.normaliseEtag(response.headers['etag']![0]);
        final versionId = response.headers['x-amz-version-id']![0];
        return LockedVaultFile(fileData, DateTime.now(), credentials, etag, versionId);
      } on DioException catch (e, s) {
        await e.handle('Put primary file', s, retriesRemaining, () async {
          throw _LinkRefused();
        });
      } on Exception {
        continue;
      }
    } while (retriesRemaining > 0);
    throw KeeUnexpectedException('Failed to put primary file for unknown reason');
  }

  Future<String> _headPrimaryFile(User user, List<StorageItem> siList) async {
    if (siList[0].urls == null) {
      throw Exception('Missing URLs from storage service.');
    }
    final headUrl = siList[0].urls!.st;
    final dio = Dio(
      BaseOptions(connectTimeout: Duration(milliseconds: 20000), receiveTimeout: Duration(milliseconds: 15000)),
    );
    var retriesRemaining = 3;
    do {
      retriesRemaining--;
      try {
        var response = await dio.head(
          headUrl,
          options: Options(responseType: ResponseType.bytes, headers: _notFromCache),
        );
        return SyncRecord.normaliseEtag(response.headers['etag']![0]);
      } on DioException catch (e, s) {
        await e.handle('Head primary file', s, retriesRemaining, () async {
          throw _LinkRefused();
        });
      } on Exception {
        continue;
      }
    } while (retriesRemaining > 0);
    throw KeeUnexpectedException('Failed to head primary file for unknown reason');
  }
}

/// Asks the browser (or any cache on the way) not to answer from its cache: the links are reused for a few minutes and
/// S3's responses allow caching by heuristics, so a cached answer could describe the server's copy as it was before
/// this device's last upload. The storage's CORS rules allow any request header.
const _notFromCache = {'cache-control': 'no-cache'};

/// The storage refused a presigned link (HTTP 403)
class _LinkRefused implements Exception {}
