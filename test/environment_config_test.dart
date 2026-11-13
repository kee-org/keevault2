import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/config/environment_config.dart';

void main() {
  test('the dev stage web app lives at the origin the dev backend allows and dev emails link to', () {
    // Tests run with the default stage, which is dev
    expect(EnvironmentConfig.stage, 'dev');
    expect(EnvironmentConfig.webUrl, 'https://app-dev.kee.pm:8087');
  });

  test('the window title has the name suffix, which is empty unless a build sets it', () {
    expect(EnvironmentConfig.windowTitle, 'Kee Vault${EnvironmentConfig.nameSuffix}');
  });
}
