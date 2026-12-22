import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:man_power_app/core/platform/device_channel.dart';
import 'package:man_power_app/core/platform/device_integrity.dart';
import 'package:man_power_app/core/storage/installation_storage.dart';

import '../../support/fake_device_channel.dart';

void main() {
  group('IntegrityConfig (simulación contractual aislada)', () {
    test('por defecto usa la integración real', () {
      expect(IntegrityConfig.resolve().isSimulated, isFalse);
      expect(
        IntegrityConfig.resolve(
          environment: 'produccion',
          apiBaseUrl: 'https://x/api',
        ).mode,
        IntegrityMode.real,
      );
      // Sin --dart-define el entorno de pruebas tampoco simula.
      expect(IntegrityConfig.fromEnvironment().isSimulated, isFalse);
    });

    test('simulación + entorno autorizado + depuración → simulada', () {
      final config = IntegrityConfig.resolve(
        simulated: true,
        environment: 'pruebas',
        apiBaseUrl: 'https://pruebas.ejemplo.com/api',
        simulatedHost: 'Pruebas.ejemplo.com',
      );
      expect(config.isSimulated, isTrue);
    });

    test('combinaciones incompatibles son error de configuración', () {
      void rechaza({
        String environment = 'pruebas',
        bool isProductionBuild = false,
        String apiBaseUrl = 'https://pruebas.ejemplo.com/api',
        String simulatedHost = 'pruebas.ejemplo.com',
      }) => expect(
        () => IntegrityConfig.resolve(
          simulated: true,
          environment: environment,
          isProductionBuild: isProductionBuild,
          apiBaseUrl: apiBaseUrl,
          simulatedHost: simulatedHost,
        ),
        throwsA(isA<IntegrityConfigException>()),
      );

      rechaza(environment: 'produccion');
      rechaza(environment: '');
      rechaza(environment: 'otro');
      rechaza(isProductionBuild: true);
      rechaza(apiBaseUrl: '');
      rechaza(apiBaseUrl: 'no es url');
      // Sin nombrar el servidor, o con el `.env` operativo olvidado.
      rechaza(simulatedHost: '');
      rechaza(apiBaseUrl: 'https://manpower.ejemplo.com/api');
    });
  });

  group('DeviceIntegrity', () {
    late FakeDeviceChannel device;
    late InstallationStorage storage;

    // Cadena de ejemplo del contrato y su SHA-256, calculado con `sha256sum`.
    const signed =
        'kq9Zt0x2T1ubmJ8vQxj3VA|-17.783412|-63.182255|2026-12-11T11:58:01Z';
    const signedHash =
        '31de49026460d56b62ee31e677bc8e23b4872396f4bfff5e8152c37e3a01d70b';

    DeviceIntegrity build({
      TargetPlatform platform = TargetPlatform.android,
      IntegrityConfig config = IntegrityConfig.real,
    }) => DeviceIntegrity(
      channel: device,
      storage: storage,
      config: config,
      platform: platform,
    );

    setUp(() {
      device = FakeDeviceChannel();
      storage = InstallationStorage(
        values: MemoryInstallationValueStore(),
        marker: MemoryInstallationMarkerStore(),
        channel: device,
      );
    });

    test('Android: requestHash es SHA-256 hexadecimal en minúsculas', () async {
      final token = await build().tokenFor(signed);
      expect(token, device.integrityToken);
      expect(device.calls.single, 'token:$signedHash');
    });

    test(
      'integridad no disponible → null (la marca queda pendiente)',
      () async {
        device.integrityError = DeviceErrorCode.integrityUnavailable;
        expect(await build().tokenFor(signed), isNull);
        device.integrityError = DeviceErrorCode.integrityFailed;
        expect(await build().tokenFor(signed), isNull);
        device.integrityError = DeviceErrorCode.internal;
        await expectLater(
          build().tokenFor(signed),
          throwsA(isA<DeviceException>()),
        );
      },
    );

    test('simulada: envía simulado-ok sin consultar al sistema', () async {
      final config = IntegrityConfig.resolve(
        simulated: true,
        environment: 'pruebas',
        apiBaseUrl: 'https://pruebas.ejemplo.com/api',
        simulatedHost: 'pruebas.ejemplo.com',
      );
      await build(config: config).prepare();
      expect(device.prepareCalls, 0);
      expect(await build(config: config).tokenFor(signed), 'simulado-ok');
      expect(
        await build(
          config: config,
          platform: TargetPlatform.iOS,
        ).tokenFor(signed),
        'simulado-ok',
      );
      expect(device.calls, isEmpty);
    });

    test('iOS: sin atestación previa no hay aserción', () async {
      expect(
        await build(platform: TargetPlatform.iOS).tokenFor(signed),
        isNull,
      );
    });

    test('iOS: atestación única y aserción en base64', () async {
      final identity = await storage.ensureIdentity();
      final ios = build(platform: TargetPlatform.iOS);

      final first = await ios.loginAttestation(identity);
      expect(first?.keyId, 'key-id-1');
      expect(utf8.decode(base64Decode(first!.attestation)), 'attestation-1');
      // clientDataHash = SHA-256 (32 bytes) de "installationId|clavePublica".
      expect(
        device.attestedHash,
        sha256
            .convert(
              utf8.encode('${identity.installationId}|${identity.publicKey}'),
            )
            .toString(),
      );

      // Siguiente login: se reenvía la misma, Apple no la vuelve a atestiguar.
      final second = await ios.loginAttestation(identity);
      expect(second?.attestation, first.attestation);
      expect(device.attestCalls, 1);

      final assertion = await ios.tokenFor(signed);
      expect(utf8.decode(base64Decode(assertion!)), 'assertion');
      expect(device.assertedHash, signedHash);
    });

    test('iOS: llave atestiguada pero no guardada → se crea otra', () async {
      final identity = await storage.ensureIdentity();
      await storage.writeAppAttest(const AppAttestRecord(keyId: 'perdida'));
      device.invalidAttestKeys.add('perdida');
      final result = await build(platform: TargetPlatform.iOS)
          .loginAttestation(identity);
      expect(result?.keyId, 'key-id-1');
      expect((await storage.readAppAttest())?.keyId, 'key-id-1');
      // La identidad del celular no cambia.
      expect(
        (await storage.ensureIdentity()).installationId,
        identity.installationId,
      );
    });

    test('iOS: rechazo repetido no entra en bucle', () async {
      final identity = await storage.ensureIdentity();
      device.invalidAttestKeys.addAll(['key-id-1', 'key-id-2']);
      expect(
        await build(platform: TargetPlatform.iOS).loginAttestation(identity),
        isNull,
      );
      expect(device.attestKeys, 2);
    });

    test('iOS: una llave ya registrada en el servidor no se cambia', () async {
      final identity = await storage.ensureIdentity();
      final ios = build(platform: TargetPlatform.iOS);
      final first = await ios.loginAttestation(identity);
      device.invalidAttestKeys.add(first!.keyId);
      // Sin token: PENDIENTE, en lugar de una aserción que se rechazaría.
      expect(await ios.tokenFor(signed), isNull);
      expect((await ios.loginAttestation(identity))?.keyId, first.keyId);
      expect(device.attestKeys, 1);
    });

    test('iOS: sin atestación guardada no se pide aserción', () async {
      await storage.writeAppAttest(const AppAttestRecord(keyId: 'k'));
      expect(
        await build(platform: TargetPlatform.iOS).tokenFor(signed),
        isNull,
      );
      expect(device.calls.where((c) => c.startsWith('assert')), isEmpty);
    });

    test('preparar solo aplica a Android y no rompe la pantalla', () async {
      await build(platform: TargetPlatform.iOS).prepare();
      expect(device.prepareCalls, 0);
      device.integrityError = DeviceErrorCode.integrityUnavailable;
      await build().prepare();
      expect(device.prepareCalls, 1);
    });

    test(
      'iOS: App Attest no disponible → sin atestación, sin romper',
      () async {
        final identity = await storage.ensureIdentity();
        device.integrityError = DeviceErrorCode.integrityUnavailable;
        expect(
          await build(platform: TargetPlatform.iOS).loginAttestation(identity),
          isNull,
        );
      },
    );

    test('Android no envía atestación de login', () async {
      final identity = await storage.ensureIdentity();
      expect(await build().loginAttestation(identity), isNull);
    });
  });
}
