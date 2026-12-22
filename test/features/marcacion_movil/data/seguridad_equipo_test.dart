import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:man_power_app/core/platform/device_channel.dart';
import 'package:man_power_app/core/platform/device_integrity.dart';
import 'package:man_power_app/core/storage/installation_storage.dart';
import 'package:man_power_app/features/marcacion_movil/data/seguridad_equipo.dart';
import 'package:man_power_app/features/marcacion_movil/domain/resultado_marcacion.dart';

import '../../../support/fake_device_channel.dart';

void main() {
  late FakeDeviceChannel canal;
  late MemoryInstallationValueStore almacen;
  late InstallationStorage storage;
  late SeguridadEquipo seguridad;
  late String id;

  setUp(() async {
    canal = FakeDeviceChannel();
    almacen = MemoryInstallationValueStore();
    storage = InstallationStorage(values: almacen, channel: canal);
    id = (await storage.ensureIdentity()).installationId;
    seguridad = SeguridadEquipo(
      storage: storage,
      channel: canal,
      integrity: DeviceIntegrity(
        channel: canal,
        storage: storage,
        config: IntegrityConfig.real,
        platform: TargetPlatform.android,
      ),
    );
    canal.calls.clear();
  });

  test('usa la identidad registrada y firma en base64', () async {
    expect(await seguridad.installationId(), id);
    final firma = base64Decode(await seguridad.firmar('cadena'));
    expect(firma, [0x30, ...utf8.encode('cadena')]);
    expect(canal.calls, isNot(contains('create')));
  });

  for (final estado in [KeyStatus.missing, KeyStatus.permanentlyInvalidated]) {
    test('llave ${estado.name}: error tipado y no se regenera', () async {
      canal.forcedStatus[installationKeyAlias] = estado;
      await expectLater(
        seguridad.installationId(),
        throwsA(isA<IdentidadPerdida>()),
      );
      expect(canal.calls, isEmpty);
      expect(await storage.currentInstallationId(), id);
    });
  }

  test('el siguiente login crea otra identidad: es un celular nuevo', () async {
    canal.forcedStatus[installationKeyAlias] = KeyStatus.missing;
    await expectLater(
      seguridad.installationId(),
      throwsA(
        isA<IdentidadPerdida>().having(
          (e) => e.message,
          'mensaje',
          allOf(contains('Cierra sesión'), contains('RRHH')),
        ),
      ),
    );
    expect((await storage.ensureIdentity()).installationId, isNot(id));
  });

  test('un fallo pasajero del almacén no es una firma inválida', () async {
    canal.statusError = DeviceErrorCode.keyUnavailableTemporarily;
    await expectLater(
      seguridad.installationId(),
      throwsA(isA<FalloPreparacion>()),
    );
  });

  test('sin id guardado no se crea otro', () async {
    almacen.values.clear();
    await expectLater(
      seguridad.installationId(),
      throwsA(isA<IdentidadPerdida>()),
    );
    expect(almacen.values, isEmpty);
  });

  test('integridad disponible: token de Play Integrity', () async {
    await seguridad.preparar();
    expect(canal.prepareCalls, 1);
    expect(await seguridad.token('cadena'), 'token-play-integrity');
  });

  test('un fallo de integridad no impide marcar', () async {
    for (final codigo in [
      DeviceErrorCode.integrityUnavailable,
      DeviceErrorCode.internal,
    ]) {
      canal.integrityError = codigo;
      await seguridad.preparar();
      expect(await seguridad.token('cadena'), isNull);
    }
  });
}
