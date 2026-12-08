// Stub for platforms without dart:io: there is no polkit here, so nothing can be installed.

Future<bool> canInstallPolkitPolicy() async => false;

Future<bool> installPolkitPolicy() async => false;

String get polkitPolicyDestination => '';

String get polkitPolicyXml => '';
