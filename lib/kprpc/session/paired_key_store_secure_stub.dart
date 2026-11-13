// Used where dart:io is not available (the web). There is no OS secret store, so the paired keys stay in memory.
import 'paired_key_store_secure.dart';

Future<KprpcSecretFile?> openPlatformKprpcSecretFile() async => null;
