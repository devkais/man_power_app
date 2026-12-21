import 'package:flutter_test/flutter_test.dart';
import 'package:man_power_app/core/config/app_info.dart';

void main() {
  test('lee la versión del pubspec', () {
    final info = AppInfo.fromPubspec('''
name: man_power_app
publish_to: 'none'
version: 1.0.1+2
''');
    expect(info.version, '1.0.1');
    expect(info.versionVisible, 'v1.0.1');
  });

  test('el publicador no depende de publish_to', () {
    expect(AppInfo.publisher, 'jairo.fpl');
  });
}
