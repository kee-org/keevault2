// Writes the marketing demo vault (the content of kee-marketing's demo_data.json) to a KDBX 4.1 file.
//
//   dart run tool/marketing/make_demo_vault.dart [input.json] [output.kdbx]
//
// Defaults: input ../../kee-marketing/demo_data.json (relative to the repository root, i.e. next to the repository's
// parent folder "dev"), output build/marketing/demo_vault.kdbx. The master password is "marketing" (see
// demo_vault_builder.dart), a public value for a vault of fictional data. Run from any directory.
import 'dart:convert';
import 'dart:io';

import 'demo_vault_builder.dart';

Future<void> main(List<String> args) async {
  if (args.contains('--help') || args.length > 2) {
    stderr.writeln('Usage: dart run tool/marketing/make_demo_vault.dart [input.json] [output.kdbx]');
    exitCode = 2;
    return;
  }
  // tool/marketing/make_demo_vault.dart -> repository root is two levels up
  final repoRoot = File.fromUri(Platform.script).parent.parent.parent;
  final input = File(args.isNotEmpty ? args[0] : '${repoRoot.parent.parent.path}/kee-marketing/demo_data.json');
  final output = File(args.length > 1 ? args[1] : '${repoRoot.path}/build/marketing/demo_vault.kdbx');

  final json = jsonDecode(await input.readAsString()) as Map<String, dynamic>;
  final bytes = await buildDemoVault(json);
  await output.parent.create(recursive: true);
  await output.writeAsBytes(bytes, flush: true);
  stdout.writeln('Wrote ${bytes.length} bytes to ${output.path} from ${input.path} (password: $demoVaultPassword)');
}
