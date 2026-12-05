import 'package:kdbx/kdbx.dart';

import 'vault_body_transformer_io.dart' if (dart.library.js_interop) 'vault_body_transformer_web.dart' as impl;

/// The [KdbxBodyTransformer] for this platform: the compression, encryption and HMAC of a vault, away from the UI
/// (a Web Worker on the web, another isolate elsewhere)
KdbxBodyTransformer createVaultBodyTransformer() => impl.createVaultBodyTransformer();
