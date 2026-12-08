import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import 'webauthn.dart';

WebAuthnPlatform createWebAuthnPlatform() => _WebWebAuthnPlatform();

/// The ceremony timeout the plan asks for (two minutes).
const _timeoutMs = 120000;

/// A plain JS object with the given fields.
JSObject _obj(Map<String, JSAny?> fields) {
  final object = JSObject();
  fields.forEach((name, value) => object.setProperty(name.toJS, value));
  return object;
}

Uint8List _bytes(JSArrayBuffer? buffer) => buffer == null ? Uint8List(0) : buffer.toDart.asUint8List();

/// Turns whatever a rejected promise carried into a [WebAuthnException]. Only the name and message are read.
WebAuthnException _exception(JSAny? error) {
  try {
    final object = error as JSObject?;
    final name = object?.getProperty<JSString?>('name'.toJS)?.toDart ?? 'Error';
    final message = object?.getProperty<JSString?>('message'.toJS)?.toDart ?? '';
    return WebAuthnException(name, message);
  } catch (_) {
    return const WebAuthnException('Error', '');
  }
}

/// Starts a promise-returning call and completes with the value it resolves to, or with a [WebAuthnException] when it
/// is rejected or could not start.
Future<JSAny?> _settle(JSAny? Function() start) {
  final completer = Completer<JSAny?>();
  try {
    final promise = start() as JSObject;
    // Using then() rather than toDart keeps the rejection's DOMException intact, so its name can be read.
    promise.callMethod<JSAny?>(
      'then'.toJS,
      ((JSAny? value) {
        if (!completer.isCompleted) completer.complete(value);
      }).toJS,
      ((JSAny? error) {
        if (!completer.isCompleted) completer.completeError(_exception(error));
      }).toJS,
    );
  } catch (_) {
    if (!completer.isCompleted) {
      completer.completeError(const WebAuthnException('Error', 'The WebAuthn request could not be started'));
    }
  }
  return completer.future;
}

/// As [_settle], for a credential ceremony. The result is null when the browser resolved with no credential.
Future<JSObject?> _ceremony(JSAny? Function() start) async => (await _settle(start)) as JSObject?;

/// The PRF extension results of a credential (from getClientExtensionResults), or null.
JSObject? _prfResults(JSObject credential) {
  final extensions = credential.callMethod<JSObject?>('getClientExtensionResults'.toJS);
  return extensions?.getProperty<JSObject?>('prf'.toJS);
}

Uint8List? _prfFirst(JSObject credential) {
  final results = _prfResults(credential)?.getProperty<JSObject?>('results'.toJS);
  final first = results?.getProperty<JSArrayBuffer?>('first'.toJS);
  return first == null ? null : _bytes(first);
}

class _WebWebAuthnPlatform implements WebAuthnPlatform {
  /// navigator.credentials, read on each call so a missing API surfaces as a [WebAuthnException].
  JSObject get _credentials =>
      globalContext.getProperty<JSObject>('navigator'.toJS).getProperty<JSObject>('credentials'.toJS);

  @override
  String get rpId => web.window.location.hostname;

  @override
  Future<WebAuthnSupport> support() async {
    try {
      final secure = globalContext.getProperty<JSBoolean?>('isSecureContext'.toJS)?.toDart ?? false;
      final pkc = globalContext.getProperty<JSObject?>('PublicKeyCredential'.toJS);
      if (pkc == null) {
        return WebAuthnSupport(secureContext: secure, apiPresent: false, platformAuthenticator: false);
      }

      var platform = false;
      try {
        final available = await _settle(
          () => pkc.callMethod<JSAny?>('isUserVerifyingPlatformAuthenticatorAvailable'.toJS),
        );
        platform = (available as JSBoolean?)?.toDart ?? false;
      } catch (_) {
        platform = false;
      }

      bool? prf;
      if (pkc.getProperty<JSAny?>('getClientCapabilities'.toJS) != null) {
        try {
          final capabilities = await _ceremony(() => pkc.callMethod<JSAny?>('getClientCapabilities'.toJS));
          prf = capabilities?.getProperty<JSBoolean?>('extension:prf'.toJS)?.toDart;
        } catch (_) {
          prf = null;
        }
      }

      return WebAuthnSupport(
        secureContext: secure,
        apiPresent: true,
        platformAuthenticator: platform,
        prfCapability: prf,
      );
    } catch (_) {
      return const WebAuthnSupport(secureContext: false, apiPresent: false, platformAuthenticator: false);
    }
  }

  @override
  Future<WebAuthnCreateResult> createPrfCredential({
    required Uint8List userId,
    required String userName,
    required String userDisplayName,
    required Uint8List salt,
    required Uint8List challenge,
  }) async {
    final publicKey = _obj({
      'rp': _obj({'id': rpId.toJS, 'name': 'Kee Vault'.toJS}),
      'user': _obj({'id': userId.toJS, 'name': userName.toJS, 'displayName': userDisplayName.toJS}),
      'challenge': challenge.toJS,
      'pubKeyCredParams': <JSObject>[
        _obj({'type': 'public-key'.toJS, 'alg': (-7).toJS}),
        _obj({'type': 'public-key'.toJS, 'alg': (-257).toJS}),
      ].toJS,
      'authenticatorSelection': _obj({
        'authenticatorAttachment': 'platform'.toJS,
        'residentKey': 'discouraged'.toJS,
        'requireResidentKey': false.toJS,
        'userVerification': 'required'.toJS,
      }),
      'attestation': 'none'.toJS,
      'timeout': _timeoutMs.toJS,
      'hints': <JSString>['client-device'.toJS].toJS,
      'extensions': _obj({
        'prf': _obj({
          'eval': _obj({'first': salt.toJS}),
        }),
      }),
    });
    final credential = await _ceremony(
      () => _credentials.callMethod<JSAny?>('create'.toJS, _obj({'publicKey': publicKey})),
    );
    if (credential == null) {
      throw const WebAuthnException('Error', 'No credential was created');
    }
    final prf = _prfResults(credential);
    return WebAuthnCreateResult(
      rawId: _bytes(credential.getProperty<JSArrayBuffer?>('rawId'.toJS)),
      prfFirst: _prfFirst(credential),
      prfEnabled: prf?.getProperty<JSBoolean?>('enabled'.toJS)?.toDart ?? false,
    );
  }

  @override
  Future<Uint8List?> getPrf({
    required Uint8List credentialId,
    required Uint8List salt,
    required Uint8List challenge,
  }) async {
    final publicKey = _obj({
      'challenge': challenge.toJS,
      'rpId': rpId.toJS,
      'allowCredentials': <JSObject>[
        _obj({'type': 'public-key'.toJS, 'id': credentialId.toJS}),
      ].toJS,
      'userVerification': 'required'.toJS,
      'timeout': _timeoutMs.toJS,
      'hints': <JSString>['client-device'.toJS].toJS,
      'extensions': _obj({
        'prf': _obj({
          'eval': _obj({'first': salt.toJS}),
        }),
      }),
    });
    final credential = await _ceremony(
      () => _credentials.callMethod<JSAny?>('get'.toJS, _obj({'publicKey': publicKey})),
    );
    if (credential == null) return null;
    return _prfFirst(credential);
  }
}
