// The io implementation of the polkit policy setup: delegates to PolkitPolicyInstaller (polkit_platform_io.dart).

import 'polkit_platform_io.dart';

Future<bool> canInstallPolkitPolicy() => PolkitPolicyInstaller().canInstall();

Future<bool> installPolkitPolicy() => PolkitPolicyInstaller().install();

String get polkitPolicyDestination => PolkitPolicyInstaller.destination;

String get polkitPolicyXml => PolkitPolicyInstaller.policyXml;
