import 'package:flutter_test/flutter_test.dart';
import 'package:man_power_app/core/platform/device_channel.dart';
import 'package:man_power_app/core/storage/installation_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/fake_device_channel.dart';

/// Almacén que puede fallar al leer o escribir (lectura indeterminada).
class _FlakyStore extends MemoryInstallationValueStore {
  bool failReads = false;
  bool failWrites = false;

  @override
  Future<String?> read(String key) async {
    if (failReads) throw StateError('lectura dudosa');
    return super.read(key);
  }

  @override
  Future<void> write(String key, String value) async {
    if (failWrites) throw StateError('escritura fallida');
    return super.write(key, value);
  }
}

void main() {
  late _FlakyStore values;
  late MemoryInstallationMarkerStore marker;
  late FakeDeviceChannel device;
  var counter = 0;

  InstallationStorage build() => InstallationStorage(
    values: values,
    marker: marker,
    channel: device,
    newId: () {
      counter++;
      return '00000000-0000-4000-8000-${counter.toString().padLeft(12, '0')}';
    },
  );

  setUp(() {
    counter = 0;
    values = _FlakyStore();
    marker = MemoryInstallationMarkerStore();
    device = FakeDeviceChannel();
  });

  Matcher failure(InstallationFailure f) => throwsA(
    isA<InstallationException>().having((e) => e.failure, 'failure', f),
  );

  Future<InstallationIdentity> crear() => build().ensureIdentity();

  group('isFromPreviousInstall', () {
    test('celular sin identidad: no', () async {
      expect(await build().isFromPreviousInstall(), isFalse);
    });

    test('misma instalación, también tras actualizar: no', () async {
      await crear();
      expect(await build().isFromPreviousInstall(), isFalse);
    });

    test('la identidad sobrevivió y la marca no: sí, sin tocar nada', () async {
      final identity = await crear();
      marker.value = null;
      expect(await build().isFromPreviousInstall(), isTrue);
      expect(values.values['kais-installation-id'], identity.installationId);
      expect(marker.value, isNull);
    });

    test('Android (sin marca): nunca', () async {
      await crear();
      final storage = InstallationStorage(values: values, channel: device);
      expect(await storage.isFromPreviousInstall(), isFalse);
    });

    test('no se pudo leer: lanza, no adivina', () async {
      await crear();
      values.failReads = true;
      await expectLater(
        build().isFromPreviousInstall(),
        throwsA(isA<InstallationException>()),
      );
    });
  });

  group('matriz R9', () {
    test('ausente + ausente → identidad inicial coherente', () async {
      final identity = await crear();
      expect(identity.installationId, endsWith('000000000001'));
      expect(device.keys[installationKeyAlias], identity.publicKey);
      expect(values.values['kais-installation-id'], identity.installationId);
      expect(marker.value, identity.installationId);
    });

    test('el id generado es un UUID v4 válido (generador real)', () async {
      final identity = await InstallationStorage(
        values: values,
        marker: marker,
        channel: device,
      ).ensureIdentity();
      expect(
        identity.installationId,
        matches(
          RegExp(
            r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
          ),
        ),
      );
    });

    test(
      'presente + operativa → se reutiliza (reinicio, logout, otro empleado)',
      () async {
        final first = await crear();
        // Nuevo InstallationStorage = nuevo arranque; la sesión no interviene.
        final again = await build().ensureIdentity();
        final third = await build().ensureIdentity();
        expect(again.installationId, first.installationId);
        expect(third.publicKey, first.publicKey);
        expect(device.created, 1);
        expect(device.deleted, 0);
      },
    );

    test('presente + llave perdida → identidad nueva coherente', () async {
      final first = await crear();
      device.keys.clear();
      final next = await build().ensureIdentity();
      expect(next.installationId, isNot(first.installationId));
      expect(next.publicKey, isNot(first.publicKey));
      expect(values.values['kais-installation-id'], next.installationId);
      expect(device.keys.values.single, next.publicKey);
    });

    test('presente + llave invalidada → se borra y se crea otra', () async {
      final first = await crear();
      device.forcedStatus[installationKeyAlias] =
          KeyStatus.permanentlyInvalidated;
      final next = await build().ensureIdentity();
      expect(next.installationId, isNot(first.installationId));
      expect(device.deleted, 1);
      expect(device.keys.values.single, next.publicKey);
    });

    test('id ausente confirmado + llave existente → identidad nueva', () async {
      final first = await crear();
      values.values.clear();
      final next = await build().ensureIdentity();
      expect(next.installationId, isNot(first.installationId));
      expect(next.publicKey, isNot(first.publicKey));
      expect(device.keys.length, 1);
    });

    test('id con formato inválido se trata como ausente', () async {
      final first = await crear();
      values.values['kais-installation-id'] = 'basura';
      final next = await build().ensureIdentity();
      expect(next.installationId, isNot(first.installationId));
    });

    test('llave temporalmente inaccesible → se conserva todo', () async {
      final first = await crear();
      device.forcedStatus[installationKeyAlias] =
          KeyStatus.temporarilyUnavailable;
      await expectLater(
        build().ensureIdentity(),
        failure(InstallationFailure.temporarilyUnavailable),
      );
      expect(values.values['kais-installation-id'], first.installationId);
      expect(device.keys[installationKeyAlias], first.publicKey);
      expect(device.deleted, 0);
      // Al recuperarse el almacén, la misma identidad sigue siendo la vigente.
      device.forcedStatus.clear();
      final back = await build().ensureIdentity();
      expect(back.installationId, first.installationId);
      expect(back.publicKey, first.publicKey);
    });

    test('indisponibilidad temporal sin id tampoco crea nada', () async {
      device.statusError = DeviceErrorCode.keyUnavailableTemporarily;
      await expectLater(
        build().ensureIdentity(),
        failure(InstallationFailure.temporarilyUnavailable),
      );
      expect(device.created, 0);
      expect(values.values, isEmpty);
    });

    test('lectura del id indeterminada → no regenera', () async {
      final first = await crear();
      values.failReads = true;
      await expectLater(
        build().ensureIdentity(),
        failure(InstallationFailure.indeterminate),
      );
      values.failReads = false;
      expect(device.deleted, 0);
      expect(
        (await build().ensureIdentity()).installationId,
        first.installationId,
      );
    });

    test(
      'error interno al consultar la llave → indeterminado, sin regenerar',
      () async {
        final first = await crear();
        device.statusError = DeviceErrorCode.internal;
        await expectLater(
          build().ensureIdentity(),
          failure(InstallationFailure.indeterminate),
        );
        expect(device.deleted, 0);
        expect(values.values['kais-installation-id'], first.installationId);
      },
    );

    test('plataforma incompatible → unsupported', () async {
      device.statusError = DeviceErrorCode.unsupported;
      await expectLater(
        build().ensureIdentity(),
        failure(InstallationFailure.unsupported),
      );
    });
  });

  group('recuperación de interrupciones', () {
    test('se interrumpe tras crear la llave y antes del id', () async {
      values.failWrites = true;
      await expectLater(
        build().ensureIdentity(),
        failure(InstallationFailure.indeterminate),
      );
      expect(device.keys, isNotEmpty);
      expect(values.values, isEmpty);
      values.failWrites = false;
      final identity = await build().ensureIdentity();
      expect(device.keys.length, 1);
      expect(device.keys.values.single, identity.publicKey);
      expect(values.values['kais-installation-id'], identity.installationId);
    });

    test(
      'se interrumpe al regenerar: nunca queda un id con otra llave',
      () async {
        final first = await crear();
        device.keys.clear(); // pérdida definitiva
        values.failWrites = true; // falla al escribir el id nuevo
        await expectLater(
          build().ensureIdentity(),
          failure(InstallationFailure.indeterminate),
        );
        // El id viejo ya se había borrado antes de crear la llave nueva.
        expect(values.values['kais-installation-id'], isNull);
        values.failWrites = false;
        final next = await build().ensureIdentity();
        expect(next.installationId, isNot(first.installationId));
        expect(device.keys.values.single, next.publicKey);
      },
    );
  });

  group('reinstalación (el Keychain de iOS sobrevive)', () {
    test('id y llave sin marca local → identidad nueva', () async {
      final first = await crear();
      marker.value = null; // la desinstalación borró las preferencias
      final next = await build().ensureIdentity();
      expect(next.installationId, isNot(first.installationId));
      expect(marker.value, next.installationId);
    });

    test('Android (sin marca): perder preferencias no regenera', () async {
      InstallationStorage android() =>
          InstallationStorage(values: values, channel: device);
      final first = await android().ensureIdentity();
      expect(
        (await android().ensureIdentity()).installationId,
        first.installationId,
      );
      expect(device.created, 1);
    });

    test('preferencias vacías en caché se releen antes de decidir', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final store = PreferencesInstallationMarkerStore(prefs);
      expect(await store.read(), isNull);
      // Otro acceso (tras el primer desbloqueo) sí ve el valor en disco.
      SharedPreferences.setMockInitialValues({
        'kais-installation-marker': 'id-1',
      });
      expect(await store.read(), 'id-1');
    });

    test('una marca ilegible no provoca regeneración', () async {
      final first = await crear();
      final broken = _BrokenMarker();
      final storage = InstallationStorage(
        values: values,
        marker: broken,
        channel: device,
      );
      expect(
        (await storage.ensureIdentity()).installationId,
        first.installationId,
      );
    });
  });

  group('concurrencia y App Attest', () {
    test('llamadas simultáneas comparten una sola operación', () async {
      final storage = build();
      final results = await Future.wait([
        storage.ensureIdentity(),
        storage.ensureIdentity(),
        storage.ensureIdentity(),
      ]);
      expect(results.map((i) => i.installationId).toSet(), hasLength(1));
      expect(device.created, 1);
    });

    test(
      'los datos de App Attest se guardan y se borran con la identidad',
      () async {
        final storage = build();
        await storage.ensureIdentity();
        expect(await storage.readAppAttest(), isNull);
        await storage.writeAppAttest(const AppAttestRecord(keyId: 'k'));
        await storage.writeAppAttest(
          const AppAttestRecord(keyId: 'k', attestation: 'a'),
        );
        final record = await storage.readAppAttest();
        expect(record?.keyId, 'k');
        expect(record?.attestation, 'a');
        // Cambiar de llave no arrastra la atestación anterior.
        await storage.writeAppAttest(const AppAttestRecord(keyId: 'k2'));
        expect((await storage.readAppAttest())?.attestation, isNull);
        device.keys.clear();
        await build().ensureIdentity();
        expect(await storage.readAppAttest(), isNull);
      },
    );
  });
}

class _BrokenMarker implements InstallationMarkerStore {
  @override
  Future<String?> read() async => throw StateError('ilegible');

  @override
  Future<void> write(String installationId) async {}

  @override
  Future<void> clear() async {}
}
