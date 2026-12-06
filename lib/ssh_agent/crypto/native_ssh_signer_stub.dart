// Web (and any platform without dart:io): there is no native library. Used through the conditional import in
// native_ssh_signer.dart. createSshSigner returns DartSshSigner on these platforms.

import 'native_ssh_signer_backend.dart';

/// False: the native signer does not exist on this platform.
const bool nativeSshSignerSupported = false;

NativeSshBackend openNativeSshBackend({String? libraryPath}) =>
    throw const NativeSshLoadException('the native signer is not available on this platform');
