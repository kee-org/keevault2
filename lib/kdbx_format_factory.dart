import 'package:kdbx/kdbx.dart';

import 'kdf/argon2_factory.dart';
import 'kdf_cache.dart';
import 'vault_body/vault_body_transformer.dart';
import 'vault_work/vault_work.dart';

/// One for the whole app: on the web it owns the Web Worker
final KdbxBodyTransformer _bodyTransformer = createVaultBodyTransformer();

/// The KdbxFormat for every vault operation of the app: Argon2 and the byte work away from the UI, and the model work in
/// slices that report their progress ([VaultWork])
KdbxFormat createKdbxFormat() =>
    VaultWork.configureKdbxFormat(KdbxFormat(KeeVaultKdfCache(), createArgon2()), _bodyTransformer);
