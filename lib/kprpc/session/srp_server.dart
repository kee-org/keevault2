import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:convert/convert.dart' show hex;
import 'package:crypto/crypto.dart' as crypto;
import 'package:keevault/kprpc/session/constant_time.dart';
import 'package:keevault/kprpc/session/kprpc_error_code.dart';

/// Supplies random bytes. Production uses [secureRandomBytes]; tests inject fixed bytes.
typedef RandomBytes = Uint8List Function(int length);

final Random _secureRandom = Random.secure();

/// Cryptographically secure random bytes (`Random.secure()`, which dart2js and wasm also provide).
Uint8List secureRandomBytes(int length) {
  final bytes = Uint8List(length);
  for (var i = 0; i < length; i++) {
    bytes[i] = _secureRandom.nextInt(256);
  }
  return bytes;
}

/// The Base32 alphabet of KeePassRPC's pairing password (`Utils.Base32Characters`).
const String kprpcPairingAlphabet = 'ybndrfg8ejkmcpqxot1vwisza345h769';

/// The pairing code the user types into the browser, from 4 random bytes (`Utils.GetTypeablePassword` and
/// `Utils.EncodeToBase32`).
///
/// The 4 bytes are read as a little-endian `uint32` (`BitConverter.ToUInt32` on the machine KeePassRPC runs on, which
/// is little-endian in practice), then written in base 32 with [kprpcPairingAlphabet] and minimal digits. The first
/// digit is never `y`, because `y` is digit 0 and only the most significant digit can be zero. The code is 1 to 7
/// characters.
String kprpcPairingCode(Uint8List fourBytes) {
  if (fourBytes.length != 4) {
    throw ArgumentError.value(fourBytes.length, 'fourBytes.length', 'must be 4');
  }
  // Multiplication, not shifts: `<< 24` is a 32-bit signed operation on dart2js and would go negative for high bytes.
  var input = fourBytes[0] + fourBytes[1] * 0x100 + fourBytes[2] * 0x10000 + fourBytes[3] * 0x1000000;
  if (input == 0) return kprpcPairingAlphabet[0];
  var code = '';
  while (input > 0) {
    code = kprpcPairingAlphabet[input % kprpcPairingAlphabet.length] + code;
    input ~/= kprpcPairingAlphabet.length;
  }
  return code;
}

/// The KeePassRPC SRP variant, server side (`SRP.cs`).
///
/// Fixed parameters: a 512-bit N, g = 2 and the multiplier k = `b7867f12...`. The hash-to-integer steps use UTF-8
/// text as KeePassRPC does (`Utils.Hash`): x, u, M, M2 and K are SHA-256 of a string.
///
/// Usage, in the same order as `KeePassRPCClientConnection.SRPIdentifyToServer` and `SRPProofToServer`:
/// 1. [calculatePasswordHash] with the pairing code (draws 32 bytes for s);
/// 2. [setup] (draws 32 bytes for b) and send `s` and [bigB] as hex;
/// 3. [handshake] with the client's I and A;
/// 4. [authenticate] with the client's M; on success [key] is the session key.
///
/// Values are kept as [BigInt] so that tests can check every intermediate. Hex strings are produced where KeePassRPC
/// produces them, with `BigInteger.ToString(16)` semantics: uppercase, minimal digits.
final class KprpcSrpServer {
  KprpcSrpServer({RandomBytes? random}) : _random = random ?? secureRandomBytes;

  /// N from the `SRP` constructor, 512 bits.
  static final BigInt modulusN = BigInt.parse(
    'd4c7f8a2b32c11b8fba9581ec4ba4f1b04215642ef7355e37c0fc0443ef756ea2c6b8eeb755a1c723027663caa265ef785b8ff6a9b35227a52d86633dbdfca43',
    radix: 16,
  );

  /// g from the `SRP` constructor.
  static final BigInt generatorG = BigInt.two;

  /// k from the `SRP` constructor.
  static final BigInt multiplierK = BigInt.parse('b7867f1299da8cc24ab93e08986ebc4d6a478ad0', radix: 16);

  /// Longest client A (hex) that is accepted: the 128 hex digits of N. The extension sends A = g^a mod N, which is
  /// below N, so a genuine A is never longer. KeePassRPC's `SRP.Handshake` also bounds A before parsing it, and refuses
  /// a longer one with the same AUTH_INVALID_PARAM (its fixed-size `BigInteger` overflows well inside its own limit).
  static const int maxClientAHexLength = 128;

  final RandomBytes _random;

  BigInt? _s; // the decimal salt as a number (`SRP.CalculatePasswordHash`)
  BigInt? _x;
  BigInt? _v;
  BigInt? _b;
  BigInt? _bigB;
  BigInt? _a;
  BigInt? _u;
  BigInt? _sharedS;
  String? _m;
  String? _m2;
  String? _k;
  bool _authenticated = false;

  /// The salt as KeePassRPC sends it: the decimal text of the 32-byte random value (`SRP.CalculatePasswordHash`).
  String get saltDecimal => _requireSet(_s, 'calculatePasswordHash').toString();

  /// x = `BigInt("0x" + SHA-256(UTF-8(s + password)))`. Never sent (`SRP.CalculatePasswordHash`).
  BigInt get x => _requireSet(_x, 'calculatePasswordHash');

  /// v = g^x mod N. Stored by the server (`SRP.CalculatePasswordHash`).
  BigInt get v => _requireSet(_v, 'calculatePasswordHash');

  /// b, the server's private value (`SRP.Setup`).
  BigInt get b => _requireSet(_b, 'setup');

  /// B = k*v + g^b. It is **not** reduced mod N, and it is sent as the uppercase hex of this value (`SRP.Setup`).
  BigInt get bigB => _requireSet(_bigB, 'setup');

  /// The `B` string sent to the client (`BigInteger.ToString(16)`, uppercase, minimal digits).
  String get bHex => kprpcBigIntToHex(bigB);

  /// The client's A after [handshake].
  BigInt get bigA => _requireSet(_a, 'handshake');

  /// u = `BigInt("0x" + SHA-256(UTF-8(Astr + Bstr)))` after [handshake] (`SRP.Calculations`).
  BigInt get u => _requireSet(_u, 'handshake');

  /// S = (A * v^u)^b mod N after [handshake] (`SRP.Calculations`).
  BigInt get sharedS => _requireSet(_sharedS, 'handshake');

  /// The server's expected M, uppercase hex (`SRP.Calculations`).
  String get m => _requireSet(_m, 'handshake');

  /// M2, uppercase hex, sent as `proofToClient` (`SRP.Calculations`).
  String get m2 => _requireSet(_m2, 'handshake');

  /// Whether [authenticate] has accepted the client's M.
  bool get authenticated => _authenticated;

  /// Whether [handshake] has produced M and M2.
  bool get handshakeComplete => _m != null;

  /// The session key K: the lowercase hex of SHA-256(UTF-8(upper(S))). Only available after [authenticate] succeeds
  /// (`SRP.Key`). The AES key is the 32 raw bytes of this value.
  String get key {
    if (!_authenticated) throw StateError('SRP key is only available after authentication');
    return _k!;
  }

  /// Step 1 (`SRP.CalculatePasswordHash`). Draws 32 bytes for the salt. Returns the decimal salt that goes in
  /// `identifyToClient`.
  String calculatePasswordHash(String password) {
    final s = bigIntFromBigEndian(_random(32));
    _s = s;
    _x = bigIntFromHashHex(_sha256Hex(s.toString() + password));
    _v = generatorG.modPow(_x!, modulusN);
    return s.toString();
  }

  /// Step 2 (`SRP.Setup`). Draws b (32 bytes) and computes B. B may be longer than N; the loop only redraws when B
  /// is a multiple of N, as KeePassRPC does. Returns the uppercase hex of B.
  String setup() {
    final v = this.v;
    var b = bigIntFromBigEndian(_random(32));
    var bigB = multiplierK * v + generatorG.modPow(b, modulusN);
    while (bigB % modulusN == BigInt.zero) {
      b = bigIntFromBigEndian(_random(32));
      bigB = multiplierK * v + generatorG.modPow(b, modulusN);
    }
    _b = b;
    _bigB = bigB;
    return bHex;
  }

  /// Step 3 (`SRP.Handshake` and `SRP.Calculations`). [clientAHex] is the client's A exactly as received. Returns
  /// [KprpcErrorCode.success] or [KprpcErrorCode.authInvalidParam] (the checks of A and u in `SRP.Calculations`).
  KprpcErrorCode handshake(String clientAHex) {
    if (_bigB == null) throw StateError('setup() must run before handshake()');
    if (clientAHex.isEmpty ||
        clientAHex.length > maxClientAHexLength ||
        !RegExp(r'^[0-9a-fA-F]+$').hasMatch(clientAHex)) {
      return KprpcErrorCode.authInvalidParam;
    }
    final a = BigInt.parse(clientAHex, radix: 16);
    if (a % modulusN == BigInt.zero) return KprpcErrorCode.authInvalidParam;

    // u = H(Astr + Bstr). The hash uses A exactly as the client sent it (`SRP.Calculations`).
    final u = bigIntFromHashHex(_sha256Hex(clientAHex + bHex));
    if (u == BigInt.zero) return KprpcErrorCode.authInvalidParam;

    // S = (A * v^u)^b mod N (`SRP.Calculations`).
    final s = (a * v.modPow(u, modulusN)).modPow(b, modulusN);

    // M = H(A + B + S), M2 = H(A + M + S), with the canonical uppercase numbers (`SRP.Calculations`).
    final aHex = kprpcBigIntToHex(a);
    final mHex = _sha256Hex(aHex + bHex + kprpcBigIntToHex(s)).toUpperCase();
    final m2Hex = _sha256Hex(aHex + mHex.toLowerCase() + kprpcBigIntToHex(s)).toUpperCase();

    _a = a;
    _u = u;
    _sharedS = s;
    _m = mHex;
    _m2 = m2Hex;
    _k = _sha256Hex(kprpcBigIntToHex(s));
    return KprpcErrorCode.success;
  }

  /// Step 4 (`SRP.Authenticate`). Compares the client's M with ours, ignoring case, in constant time. Returns whether
  /// it matched.
  bool authenticate(String clientM) {
    final expected = _m;
    if (expected == null) return false;
    final matched = constantTimeEquals(utf8.encode(clientM.toLowerCase()), utf8.encode(expected.toLowerCase()));
    if (matched) _authenticated = true;
    return matched;
  }

  T _requireSet<T>(T? value, String step) {
    if (value == null) throw StateError('$step() has not run');
    return value;
  }
}

/// `BigInteger.ToString(16)` from KeePassRPC: uppercase, minimal digits, zero is "0".
String kprpcBigIntToHex(BigInt value) => value.toRadixString(16).toUpperCase();

/// Reads bytes as an unsigned big-endian integer, as KeePassRPC's `BigInteger(byte[])` does for these inputs.
BigInt bigIntFromBigEndian(List<int> bytes) {
  var result = BigInt.zero;
  for (final byte in bytes) {
    result = (result << 8) | BigInt.from(byte);
  }
  return result;
}

BigInt bigIntFromHashHex(String digestHex) => BigInt.parse(digestHex, radix: 16);

/// Lowercase hex of SHA-256 over the UTF-8 bytes of [text] (`Utils.Hash`, `MemUtil.ByteArrayToHexString`).
String _sha256Hex(String text) => hex.encode(crypto.sha256.convert(utf8.encode(text)).bytes);
