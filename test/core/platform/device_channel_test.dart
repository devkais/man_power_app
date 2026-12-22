import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:man_power_app/core/platform/device_channel.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('kais/device');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final device = PlatformDeviceChannel();
  final calls = <MethodCall>[];

  void mock(Future<Object?> Function(MethodCall call) handler) {
    messenger.setMockMethodCallHandler(channel, (call) {
      calls.add(call);
      return handler(call);
    });
  }

  // Vector generado con `SHA256withECDSA` (la misma API JCA que usa Android)
  // sobre la cadena de ejemplo del contrato y verificado aparte con
  // `openssl dgst -sha256 -verify` (Verified OK).
  const spkiKey =
      'MFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAEe+nLie9fbrMwHBBgBFd+WeKjJq/t3aSN'
      'DBrQGqtxGRIc7qZylE8C0TAIdRol9iypNJg2r6XDToRU3TPuWnYcIw==';
  final derSignature = base64Decode(
    'MEUCIEDysu5koLdugkwT4pr5tC73wQDo+NlfeSp32XFrKrczAiEA/QdhkJri9+/dzKLf'
    'MfXJrY2UfCtBJJXoul3BUKCfdy4=',
  );
  String spki() => spkiKey;
  String raw() => base64Encode(base64Decode(spkiKey).sublist(26));

  setUp(calls.clear);
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  group('claves', () {
    test('acepta los dos formatos de clave pública del contrato', () async {
      for (final key in [spki(), raw()]) {
        mock((_) async => key);
        expect(await device.getOrCreateSigningKey('a'), key);
      }
      expect(calls.first.method, 'getOrCreateSigningKey');
      expect(calls.first.arguments, {'alias': 'a'});
    });

    test('rechaza una clave con formato inesperado', () async {
      for (final bad in [
        'no es base64!',
        base64Encode([1, 2, 3]),
        // Longitud correcta, pero no es SPKI de P-256.
        base64Encode(Uint8List(91)..[0] = 0x30),
        base64Encode(Uint8List(65)),
      ]) {
        mock((_) async => bad);
        await expectLater(
          device.getOrCreateSigningKey('a'),
          throwsA(
            isA<DeviceException>().having(
              (e) => e.code,
              'code',
              DeviceErrorCode.internal,
            ),
          ),
        );
      }
    });

    test('sign envía los bytes y devuelve la firma', () async {
      mock((_) async => derSignature);
      final sig = await device.sign('a', Uint8List.fromList([9, 9]));
      expect(sig, derSignature);
      expect(calls.single.arguments['data'], [9, 9]);
    });

    test('la firma debe ser DER o r‖s de 64 bytes', () async {
      expect(isEcdsaSignatureFormat(derSignature), isTrue);
      expect(isEcdsaSignatureFormat(Uint8List(64)), isTrue);
      expect(isEcdsaSignatureFormat(derSignature.sublist(0, 60)), isFalse);
      mock((_) async => Uint8List.fromList([0x30, 1, 2]));
      await expectLater(
        device.sign('a', Uint8List(1)),
        throwsA(isA<DeviceException>()),
      );
    });

    test('keyStatus y keySecurityLevel se interpretan', () async {
      mock(
        (c) async =>
            c.method == 'keyStatus' ? 'permanentlyInvalidated' : 'strongBox',
      );
      expect(await device.keyStatus('a'), KeyStatus.permanentlyInvalidated);
      expect(await device.keySecurityLevel('a'), KeySecurityLevel.strongBox);
      expect(KeySecurityLevel.strongBox.isHardwareBacked, isTrue);
      expect(KeySecurityLevel.software.isHardwareBacked, isFalse);
      mock((_) async => 'raro');
      await expectLater(device.keyStatus('a'), throwsA(isA<DeviceException>()));
      expect(await device.keySecurityLevel('a'), KeySecurityLevel.unknown);
    });

    test('deleteKey acepta respuesta vacía', () async {
      mock((_) async => null);
      await device.deleteKey('a');
      expect(calls.single.method, 'deleteKey');
    });
  });

  group('errores nativos tipados', () {
    test('cada código llega como DeviceException con su enum', () async {
      for (final code in DeviceErrorCode.values) {
        mock(
          (_) async => throw PlatformException(code: code.name, message: 'm'),
        );
        await expectLater(
          device.keyStatus('a'),
          throwsA(
            isA<DeviceException>()
                .having((e) => e.code, 'code', code)
                .having((e) => e.message, 'message', 'm'),
          ),
        );
      }
    });

    test('un código desconocido es internal', () async {
      mock((_) async => throw PlatformException(code: 'xyz'));
      await expectLater(
        device.deviceInfo(),
        throwsA(
          isA<DeviceException>().having(
            (e) => e.code,
            'code',
            DeviceErrorCode.internal,
          ),
        ),
      );
    });

    test('sin canal nativo es unsupported', () async {
      // Sin handler: MissingPluginException.
      for (final op in [
        () => device.keyStatus('a'),
        () => device.deleteKey('a'),
        () => device.prepareIntegrity(),
      ]) {
        await expectLater(
          op(),
          throwsA(
            isA<DeviceException>().having(
              (e) => e.code,
              'code',
              DeviceErrorCode.unsupported,
            ),
          ),
        );
      }
    });
  });

  group('equipo e integridad', () {
    test('deviceInfo respeta los límites del contrato', () async {
      mock(
        (_) async => {
          'name': 'N' * 150,
          'manufacturer': ' Samsung ',
          'model': 'A54',
          'systemVersion': '9' * 80,
        },
      );
      final info = await device.deviceInfo();
      expect(info.name.length, 100);
      expect(info.manufacturer, 'Samsung');
      expect(info.systemVersion.length, 50);
    });

    test('requestIntegrityToken envía requestHash', () async {
      mock((_) async => 'tok');
      expect(await device.requestIntegrityToken('ab12'), 'tok');
      expect(calls.single.arguments, {'requestHash': 'ab12'});
    });

    test('App Attest envía keyId y clientDataHash', () async {
      mock((c) async {
        if (c.method == 'appAttestGenerateKey') return 'kid';
        return Uint8List.fromList([1, 2]);
      });
      final hash = Uint8List(32);
      expect(await device.appAttestGenerateKey(), 'kid');
      expect(await device.appAttestAttest('kid', hash), [1, 2]);
      expect(await device.appAttestAssert('kid', hash), [1, 2]);
      expect(calls[1].arguments, {'keyId': 'kid', 'clientDataHash': hash});
      expect(calls[2].method, 'appAttestAssert');
    });
  });
}
