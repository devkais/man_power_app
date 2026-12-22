import 'package:flutter_test/flutter_test.dart';
import 'package:man_power_app/core/config/app_config.dart';

void main() {
  test('release exige https; en depuración se admite un servidor local', () {
    const local = AppConfig(apiBaseUrl: 'http://192.168.0.10/api');
    expect(() => local.exigirCifrado(release: true), throwsStateError);
    expect(() => local.exigirCifrado(release: false), returnsNormally);
    const segura = AppConfig(apiBaseUrl: 'https://test.local/api');
    expect(() => segura.exigirCifrado(release: true), returnsNormally);
  });
}
