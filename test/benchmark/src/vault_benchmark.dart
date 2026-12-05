// Uses kdbx.dart's own internals for the stage measurements so that they time exactly what a save or open runs.
// ignore_for_file: implementation_imports

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:argon2_ffi_base/argon2_ffi_base.dart';
import 'package:crypto/crypto.dart' as crypto;
import 'package:kdbx/kdbx.dart';
import 'package:kdbx/src/crypto/protected_salt_generator.dart';
import 'package:kdbx/src/internal/crypto_utils.dart';
import 'package:kdbx/src/utils/gzip.dart';
import 'package:kdbx/src/utils/xml_writer.dart';
import 'package:keevault/password_strength.dart';
import 'package:keevault/vault_work/event_loop_yield.dart';
import 'package:pointycastle/export.dart';

import 'stall_monitor.dart';
import 'vault_generator.dart';
import 'vault_shape.dart';

/// Where the `store` and `reconcile` scenarios write: the app's own storage for the platform when the entry point can
/// reach it, or a copy of it.
abstract class BenchStore {
  /// What the results call it, such as `IndexedDB` or `files`
  String get description;
  Future<void> write(String key, Uint8List bytes);
}

/// One scenario: [description] is shown by `--help` and in the README.
class Scenario {
  const Scenario(this.name, this.description, {this.isStage = false});
  final String name;
  final String description;

  /// A stage of a save or open measured on its own, rather than something the app does
  final bool isStage;
}

const scenarios = <Scenario>[
  Scenario('open', 'Unlock: decrypt and read the vault (LocalVaultFile.unlock); the copy for merging is read later'),
  Scenario('open-copy', 'Decrypt and read a second copy: a server copy, or the merge target before the first merge'),
  Scenario('save', 'Change one entry and serialise the whole vault (LocalVaultRepository.save without storage)'),
  Scenario(
    'open-sliced',
    'open as the app does it: in slices of 12 ms with a pause for the event loop after each (VaultWork); the longest '
        'stall shows how responsive the UI stays',
  ),
  Scenario('save-sliced', 'save as the app does it: in slices of 12 ms with a pause for the event loop after each'),
  Scenario(
    'import',
    'Import a vault of the same shape from a KDBX file into an empty vault: open it and add all of its groups and '
        'entries (VaultCubit.importKdbx)',
  ),
  Scenario('store', 'Write the saved bytes to the platform\'s vault storage'),
  Scenario(
    'reconcile',
    'An upload or refresh that finds a newer version on the server: open the server copy and the merge target, merge, '
        'serialise and store (RemoteVaultFile.unlock + LocalVaultRepository.merge)',
  ),
  Scenario('xml', 'Save stage: build the XML document and its text, protecting the protected values', isStage: true),
  Scenario(
    'protect',
    'Save stage (part of xml): encrypt every protected value with the inner stream cipher (ChaCha20) into base64',
    isStage: true,
  ),
  Scenario('unprotect', 'Open stage: decrypt every protected value from base64', isStage: true),
  Scenario('gzip-encode', 'Save stage: compress the XML (in a browser, with its CompressionStream)', isStage: true),
  Scenario('gzip-decode', 'Open stage: decompress the XML (in a browser, with its DecompressionStream)', isStage: true),
  Scenario('aes-encrypt', 'Save stage: AES-256-CBC encrypt the compressed XML', isStage: true),
  Scenario('aes-decrypt', 'Open stage: AES-256-CBC decrypt', isStage: true),
  Scenario('hmac', 'Save stage: HMAC-SHA256 block transform of the encrypted data (open checks the same)', isStage: true),
];

class BenchConfig {
  const BenchConfig({
    this.shapes = const ['typical', 'large'],
    this.iterations = 5,
    this.warmup = 1,
    this.only,
    this.changes = 10,
    this.label = '',
  });

  /// Preset names or custom specs (see [VaultShape.parse])
  final List<String> shapes;
  final int iterations;
  final int warmup;

  /// Scenario names to run, or null for all
  final Set<String>? only;

  /// Entries that the other device changed, for `reconcile`
  final int changes;

  /// A free-form name for this run, such as a branch or an experiment, recorded with every result
  final String label;

  /// Reads `shapes`, `iterations`, `warmup`, `scenarios` (comma separated), `changes` and `label` from [values], such
  /// as a URL's query or the `BENCH_*` defines
  factory BenchConfig.fromMap(Map<String, String> values) {
    List<String>? list(String key) {
      final value = values[key]?.trim();
      if (value == null || value.isEmpty) return null;
      return value.split(';').expand((v) => _splitShapes(v)).toList();
    }

    int number(String key, int fallback) => int.tryParse(values[key] ?? '') ?? fallback;
    final only = values['scenarios']?.trim();
    return BenchConfig(
      shapes: list('shapes') ?? const ['typical', 'large'],
      iterations: max(1, number('iterations', 5)),
      warmup: max(0, number('warmup', 1)),
      only: only == null || only.isEmpty ? null : only.split(',').map((s) => s.trim()).toSet(),
      changes: number('changes', 10),
      label: values['label'] ?? '',
    );
  }

  /// Presets are separated by commas, but custom shapes contain commas too, so a custom one must be the only one or
  /// be separated from the others by semicolons
  static List<String> _splitShapes(String value) =>
      value.contains('=') ? [value] : value.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
}

class BenchResult {
  BenchResult({
    required this.scenario,
    required this.shape,
    required this.platform,
    required this.mode,
    required this.label,
    required this.timesMs,
    required this.stallsMs,
    required this.bytes,
    this.note,
  });

  final String scenario;
  final VaultShape shape;

  /// `vm`, `js` or `wasm`
  final String platform;

  /// How the code was compiled: `release` (as shipped) or `test` (by `flutter test`, which is slower)
  final String mode;
  final String label;
  final List<double> timesMs;
  final List<int> stallsMs;

  /// Size of the data the scenario works on
  final int bytes;
  final String? note;

  double get medianMs => _median(timesMs);
  double get minMs => timesMs.reduce(min);
  double get maxMs => timesMs.reduce(max);
  int get maxStallMs => stallsMs.reduce(max);

  Map<String, Object?> toJson() => {
    'scenario': scenario,
    'shape': shape.name,
    'shapeSpec': shape.toJson(),
    'platform': platform,
    'mode': mode,
    'label': label,
    'medianMs': _round(medianMs),
    'minMs': _round(minMs),
    'maxMs': _round(maxMs),
    'maxStallMs': maxStallMs,
    'timesMs': timesMs.map(_round).toList(),
    'bytes': bytes,
    'note': ?note,
    'at': DateTime.now().toUtc().toIso8601String(),
  };

  /// The line that the runners collect: `BENCH ` and one JSON object
  String toLine() => 'BENCH ${jsonEncode(toJson())}';

  static double _round(double v) => (v * 10).roundToDouble() / 10;
}

double _median(List<double> values) {
  final sorted = [...values]..sort();
  final middle = sorted.length ~/ 2;
  return sorted.length.isOdd ? sorted[middle] : (sorted[middle - 1] + sorted[middle]) / 2;
}

/// Runs the scenarios for every shape and reports each result through [onResult] as soon as it is known.
///
/// Argon2 is replaced by a fast stand-in: the app caches the derived key, so a save never derives it and an open only
/// once, and its cost depends on the user's settings rather than on the vault. Measure it with the Argon2 tests instead.
class VaultBenchmark {
  VaultBenchmark({
    required this.config,
    required this.platform,
    required this.mode,
    required this.onResult,
    this.store,
    this.log = _noLog,
  });

  final BenchConfig config;
  final String platform;
  final String mode;
  final void Function(BenchResult result) onResult;
  final BenchStore? store;
  final void Function(String message) log;

  static void _noLog(String _) {}

  final _format = benchmarkKdbxFormat();
  final _credentials = Credentials(ProtectedValue.fromString('benchmark password'));

  bool _wanted(String name) => config.only == null || config.only!.contains(name);

  Future<List<BenchResult>> run() async {
    // As the app's main() does: the web needs kdbx.dart's alternative byte readers and writers
    KdbxFormat.dartWebWorkaround = platform != 'vm';
    final results = <BenchResult>[];
    void report(BenchResult r) {
      results.add(r);
      onResult(r);
    }

    for (final spec in config.shapes) {
      final shape = VaultShape.parse(spec);
      log('Generating the ${shape.name} vault (${shape.entries} entries)');
      final generated = Stopwatch()..start();
      final header = StrengthAssessedCredentials(ProtectedValue.fromString('benchmark password'), []).createNewKdbxHeader();
      final file = _format.create(_credentials, 'Benchmark ${shape.name}', generator: 'Kee Vault 2', header: header);
      fillVault(file, shape);
      final bytes = await _format.save(file);
      log('Generated ${bytes.length} bytes in ${generated.elapsedMilliseconds} ms');

      Future<void> measure(String name, int size, Future<void> Function() body, {String? note}) async {
        if (!_wanted(name)) return;
        log('${shape.name}: $name');
        for (var i = 0; i < config.warmup; i++) {
          await body();
        }
        final times = <double>[];
        final stalls = <int>[];
        for (var i = 0; i < config.iterations; i++) {
          final monitor = StallMonitor()..start();
          final stopwatch = Stopwatch()..start();
          await body();
          stopwatch.stop();
          stalls.add(monitor.stop());
          times.add(stopwatch.elapsedMicroseconds / 1000);
        }
        report(
          BenchResult(
            scenario: name,
            shape: shape,
            platform: platform,
            mode: mode,
            label: config.label,
            timesMs: times,
            stallsMs: stalls,
            bytes: size,
            note: note,
          ),
        );
      }

      // As LocalVaultFile.unlock does (before December 2026 it read two copies, with readTwice)
      await measure('open', bytes.length, () => _format.read(bytes, _credentials));
      await measure('open-copy', bytes.length, () => _format.read(bytes, _credentials));

      var edit = 0;
      await measure('save', bytes.length, () async {
        final entry = file.body.rootGroup.getAllEntries().values.first;
        entry.setString(KdbxKeyCommon.TITLE, PlainValue('Edited ${edit++}'));
        await _format.save(file);
      });

      // As the app's VaultWork does (with the same pause: a message to itself on the web, a timer elsewhere), but
      // without its body transformer, which needs the app's worker script
      KdbxProgress sliced() => KdbxProgress(slice: const Duration(milliseconds: 12), yieldToEventLoop: yieldToEventLoop);
      await measure('open-sliced', bytes.length, () => _format.read(bytes, _credentials, progress: sliced()));
      await measure('save-sliced', bytes.length, () async {
        final entry = file.body.rootGroup.getAllEntries().values.first;
        entry.setString(KdbxKeyCommon.TITLE, PlainValue('Edited ${edit++}'));
        await _format.save(file, progress: sliced());
      });

      await measure('import', bytes.length, () async {
        final destination = _format.create(
          _credentials,
          'Import destination',
          header: StrengthAssessedCredentials(ProtectedValue.fromString('benchmark password'), []).createNewKdbxHeader(),
        );
        final source = await _format.read(bytes, _credentials);
        destination.import(source, groupName: 'Imported');
      });

      final store = this.store;
      if (store != null) {
        await measure('store', bytes.length, () => store.write('benchmark/current.kdbx', bytes), note: store.description);
      }

      if (_wanted('reconcile')) {
        // The other device's version: the same vault with some entries changed
        final other = await _format.read(bytes, _credentials);
        changeEntries(other, config.changes, seed: 7);
        final serverBytes = await _format.save(other);
        await measure('reconcile', serverBytes.length, () async {
          final remote = await _format.read(serverBytes, _credentials);
          final target = await _format.read(bytes, _credentials);
          target.merge(remote);
          final merged = await _format.save(target);
          await store?.write('benchmark/current.kdbx', merged);
        }, note: '${config.changes} entries changed elsewhere${store == null ? '; not stored' : '; stored'}');
      }

      await _measureStages(file, measure);
    }
    return results;
  }

  Future<void> _measureStages(
    KdbxFile file,
    Future<void> Function(String name, int size, Future<void> Function() body, {String? note}) measure,
  ) async {
    final random = Random(3);
    Uint8List randomBytes(int n) => Uint8List.fromList(List.generate(n, (_) => random.nextInt(256)));

    // Each stage works on what the one before it produces, as a save does
    // Written as KdbxFormat writes it when saving
    Uint8List xml() => utf8.encode(writeXml(file.body.generateXml(ProtectedSaltGenerator.chacha20(randomBytes(64)))));
    final xmlBytes = xml();
    await measure('xml', xmlBytes.length, () async => xml());

    // The protected values (passwords and protected fields, history included), in the order a save writes them
    final protectedValues = [
      for (final entry in file.body.rootGroup.getAllEntries().values)
        for (final version in [entry, ...entry.history])
          for (final value in version.stringEntries.map((e) => e.value).whereType<ProtectedValue>()) value.getText(),
    ];
    final protectedBytes = protectedValues.fold<int>(0, (sum, v) => sum + v.length);
    final protectNote = '${protectedValues.length} values';
    await measure('protect', protectedBytes, () async {
      final salt = ProtectedSaltGenerator.chacha20(randomBytes(64));
      for (final value in protectedValues) {
        salt.encryptToBase64(value);
      }
    }, note: protectNote);
    final protectedBase64 = () {
      final salt = ProtectedSaltGenerator.chacha20(Uint8List(64));
      return [for (final value in protectedValues) salt.encryptToBase64(value)];
    }();
    await measure('unprotect', protectedBytes, () async {
      final salt = ProtectedSaltGenerator.chacha20(Uint8List(64));
      for (final value in protectedBase64) {
        salt.decryptBase64(value);
      }
    }, note: protectNote);

    // As saving and opening do (since December 2026; before, the synchronous gzipEncode and gzipDecode)
    final compressed = await gzipEncodeAsync(xmlBytes);
    await measure('gzip-encode', xmlBytes.length, () => gzipEncodeAsync(xmlBytes));
    await measure('gzip-decode', compressed.length, () => gzipDecodeAsync(compressed));

    final key = randomBytes(32);
    final iv = randomBytes(16);
    final padded = AesHelper.pad(compressed, 16);
    Uint8List aes(bool encrypt, Uint8List data) {
      final cipher = CBCBlockCipher(AESEngine())..init(encrypt, ParametersWithIV(KeyParameter(key), iv));
      return AesHelper.processBlocks(cipher, data);
    }

    final encrypted = aes(true, padded);
    await measure('aes-encrypt', padded.length, () async => aes(true, padded));
    await measure('aes-decrypt', encrypted.length, () async => aes(false, encrypted));

    final hmacKey = Uint8List.fromList(crypto.sha512.convert(randomBytes(65)).bytes);
    await measure('hmac', encrypted.length, () async => _format.hmacBlockTransformerEncrypt(hmacKey, encrypted));
  }
}

/// Stands in for Argon2 (see [VaultBenchmark])
/// The KdbxFormat that the benchmark uses: a fast stand-in for Argon2 and an in-memory key cache (see [VaultBenchmark]),
/// for other measurements of vault operations
KdbxFormat benchmarkKdbxFormat() => KdbxFormat(_MemoryKdfCache(), const _FastArgon2());

class _FastArgon2 extends Argon2 {
  const _FastArgon2();

  @override
  bool get isFfi => false;
  @override
  bool get isImplemented => true;

  @override
  Uint8List argon2(Argon2Arguments args) =>
      Uint8List.fromList(crypto.sha256.convert([...args.key, ...args.salt]).bytes.sublist(0, args.length));

  @override
  Future<Uint8List> argon2Async(Argon2Arguments args) async => argon2(args);
}

/// The app's KeeVaultKdfCache, which keeps derived keys in memory for as long as the vault is open
class _MemoryKdfCache extends KdfCache {
  final _results = <String, Uint8List>{};

  @override
  Future<String> argon2ArgumentsKey(Argon2Arguments a) async => base64.encode(
    crypto.sha256.convert([...a.key, ...a.salt, a.memory, a.iterations, a.length, a.parallelism, a.type, a.version]).bytes,
  );

  @override
  Future<Uint8List?> getResult(Argon2Arguments a) async => _results[await argon2ArgumentsKey(a)];

  @override
  Future<void> putItem(Argon2Arguments a, Uint8List result) async => _results[await argon2ArgumentsKey(a)] = result;
}
