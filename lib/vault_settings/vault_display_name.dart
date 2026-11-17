import 'package:kdbx/kdbx.dart';

/// The name shown for a vault whose file has neither a database name nor a root group name
const defaultVaultName = 'My Kee Vault';

/// The name to show for [file]: the database name if it is not blank, else the root group's name, else
/// [defaultVaultName]. Plain Dart so the vault settings model can use it without Flutter; the app uses the
/// `KdbxFile.displayName` extension in `extension_methods.dart`.
String vaultDisplayName(KdbxFile file) {
  final databaseName = file.body.meta.databaseName.get();
  if (databaseName != null && databaseName.trim().isNotEmpty) return databaseName;
  final groupName = file.body.rootGroup.name.get();
  if (groupName != null && groupName.trim().isNotEmpty) return groupName;
  return defaultVaultName;
}
