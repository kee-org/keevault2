// Writes a generated vault to a real KDBX file that Kee Vault (or any KeePass app) can open: for importing a large vault
// into the app by hand, and for tool/e2e_web's performance check. Same shapes as the benchmark (see ../README.md).
//
//   dart run tool/benchmark/bin/make_vault.dart out=large.kdbx [shape=large] [password=...] [seed=1]
//
// The key derivation is the app's own for the password (StrengthAssessedCredentials.createNewKdbxHeader), computed with
// kdbx.dart's pure Dart Argon2, so a strong password (the default) keeps it fast.
import 'dart:io';

import 'package:kdbx/kdbx.dart';
import 'package:keevault/password_strength.dart';

import '../../../test/benchmark/src/vault_generator.dart';
import '../../../test/benchmark/src/vault_shape.dart';

const defaultPassword = 'Benchmark vault: correct horse battery staple 2026!';

Future<void> main(List<String> args) async {
  final values = <String, String>{
    for (final arg in args)
      if (arg.contains('=')) arg.substring(0, arg.indexOf('=')): arg.substring(arg.indexOf('=') + 1),
  };
  final out = values['out'];
  if (out == null || args.contains('--help')) {
    stderr.writeln('Usage: make_vault.dart out=<file.kdbx> [shape=${VaultShape.presets.keys.join('|')}|<custom>] '
        '[password=...] [seed=1]');
    exitCode = 2;
    return;
  }
  final shape = VaultShape.parse(values['shape'] ?? 'large');
  final password = values['password'] ?? defaultPassword;
  final stopwatch = Stopwatch()..start();
  final credentialsWithStrength = StrengthAssessedCredentials(ProtectedValue.fromString(password), []);
  // No Argon2 given, so kdbx.dart uses its own (pure Dart) one
  final format = KdbxFormat();
  final file = format.create(
    credentialsWithStrength.credentials,
    'Generated ${shape.name} vault',
    generator: 'Kee Vault 2 benchmark',
    header: credentialsWithStrength.createNewKdbxHeader(),
  );
  fillVault(file, shape, seed: int.tryParse(values['seed'] ?? '') ?? 1);
  final bytes = await format.save(file);
  await File(out).writeAsBytes(bytes, flush: true);
  stderr.writeln(
    'Wrote ${shape.name} (${shape.entries} entries, ${(bytes.length / 1024).round()} KB) to $out in '
    '${stopwatch.elapsedMilliseconds} ms; KDF strength ${credentialsWithStrength.strength.name}',
  );
}
