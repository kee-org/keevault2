import 'dart:convert' show base64Url, json, utf8;

import 'package:dart_jsonwebtoken/dart_jsonwebtoken.dart' as jwt;
import 'package:keevault/vault_backend/exceptions.dart';
import 'package:keevault/logging/logger.dart';

import 'claim.dart';
import 'remote_service.dart';

class VerificationResult {
  String audience;
  VerificationResult({required this.audience});
}

class ClientVerificationResult extends VerificationResult {
  Claim claim;
  ClientVerificationResult({required super.audience, required this.claim});
}

class JWT {
  static Claim parse(String sig) {
    final sigParts = sig.split('.');

    if (sigParts.length != 3) {
      throw KeeInvalidJWTException();
    }

    final claimJSON = utf8.decode(base64Url.decode(base64Url.normalize(sigParts[1])));
    return Claim.fromJson(json.decode(claimJSON));
  }

  static Future<VerificationResult> verify(String sig, Stage? expectedStage) async {
    final sigParts = sig.split('.');

    if (sigParts.length != 3) {
      throw KeeInvalidJWTException();
    }

    final claimJSON = utf8.decode(base64Url.decode(base64Url.normalize(sigParts[1])));
    Claim claim;

    try {
      claim = Claim.fromJson(json.decode(claimJSON));
      if (claim.aud != 'client') {
        // We'll just echo all other tokens back to the server at suitable points
        // and it's up to the server to validate them.
        return VerificationResult(audience: claim.aud);
      }
    } catch (e) {
      throw KeeInvalidClaimException();
    }

    // Untrusted source might tell us which key to use but they can't actually pick the
    // key material so we only have to defend against cross-stage server-side breaches
    if ((expectedStage == Stage.dev && claim.iss != 'idDev') ||
        (expectedStage == Stage.beta && claim.iss != 'idBeta') ||
        (expectedStage == Stage.prod && claim.iss != 'idProd')) {
      throw KeeInvalidClaimIssuerException();
    }
    /* spell-checker: disable */
    Map<String, String> jwk;
    switch (claim.iss) {
      case 'idProd':
        jwk = {
          'kty': 'EC',
          'crv': 'P-256',
          'x': 'O6bWMktjPnOtZAkmz9NzMTO9O2VzuECTa9Jj5g90QSA',
          'y': 'aIE-8dLpJIoAnLIzH1XDCPxK_asKtIC_fVlSLJyGpcg',
        };
        break;
      case 'idBeta':
        jwk = {
          'kty': 'EC',
          'crv': 'P-256',
          'x': 'CinRkFHv6IGNcd52YlzD3BF_WruIMs-6Nn5oI7QmgjU',
          'y': 'pJ66MRPoCC2MUBFdYyRqGPfw3pZEnPGtHVhvspLTVDA',
        };
        break;
      case 'idDev':
        jwk = {
          'kty': 'EC',
          'crv': 'P-256',
          'x': 'mk8--wDgrkPyHttzjQH6jxmjfZS9MaHQ5Qzj53OnNLo',
          'y': 'XAFQCFwKL7qrV27vI1tug3X2v50grAk_ioieHRe8h18',
        };
        break;
      default:
        throw KeeInvalidClaimIssuerException();
    }
    /* spell-checker: enable */

    try {
      final keyPair = jwt.JWTKey.fromJWK(jwk);
      // If this does not throw an exception then we know the signature is valid
      final _ = jwt.JWT.verify(sig, keyPair, checkHeaderType: false);
      return ClientVerificationResult(claim: claim, audience: claim.aud);
    } on jwt.JWTExpiredException {
      l.w('JWT expired. Token should therefore be ignored.');
      return ClientVerificationResult(claim: claim, audience: claim.aud);
    } on jwt.JWTException catch (ex) {
      l.e('Failed to verify JWT', error: ex.message); // e.g. invalid signature
      throw KeeInvalidJWTException();
    } catch (e, stacktrace) {
      l.e('General cryptography error during JWT verification', error: e, stackTrace: stacktrace);
      throw KeeInvalidJWTException();
    }
  }
}

/// The unverified contents of the token in an account reset email. It is only ever used to find out what to ask the
/// server and to show the user how long is left; the server checks it properly when it is sent back.
class ResetToken {
  ResetToken({this.sub, this.expiry, this.costFactor, this.costTarget});

  final String? sub;

  /// Milliseconds since the epoch
  final int? expiry;
  final int? costFactor;
  final String? costTarget;

  factory ResetToken.parse(String token) {
    final parts = token.split('.');
    if (parts.length != 3) {
      throw KeeInvalidJWTException();
    }
    final Map<String, dynamic> claims;
    try {
      claims = json.decode(utf8.decode(base64Url.decode(base64Url.normalize(parts[1])))) as Map<String, dynamic>;
    } on FormatException {
      throw KeeInvalidJWTException();
    }
    return ResetToken(
      sub: claims['sub'] as String?,
      expiry: claims['exp'] as int?,
      costFactor: claims['costFactor'] as int?,
      costTarget: claims['costTarget'] as String?,
    );
  }

  /// Minutes left until the token expires, as claimed by the token itself. Zero if unknown or already expired.
  static int allegedRemainingMinutes(String? token, {DateTime? now}) {
    if (token == null || token.isEmpty) return 0;
    try {
      final expiry = ResetToken.parse(token).expiry;
      if (expiry == null) return 0;
      final remaining = ((expiry - (now ?? DateTime.now()).millisecondsSinceEpoch) / 60000).floor();
      return remaining < 0 ? 0 : remaining;
    } on KeeInvalidJWTException {
      return 0;
    }
  }
}
