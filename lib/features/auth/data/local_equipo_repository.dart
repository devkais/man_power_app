import 'package:flutter/foundation.dart';

import '../../../core/platform/device_channel.dart';
import '../../../core/platform/device_integrity.dart';
import '../../../core/storage/installation_storage.dart';
import '../domain/registro_equipo.dart';

/// [EquipoRepository] sobre la identidad de la instalación y el canal nativo.
class LocalEquipoRepository implements EquipoRepository {
  const LocalEquipoRepository({
    required this._storage,
    required this._channel,
    required this._integrity,
    required this._platform,
    required this._appVersion,
  });

  final InstallationStorage _storage;
  final DeviceChannel _channel;
  final DeviceIntegrity _integrity;
  final TargetPlatform _platform;
  final String _appVersion;

  @override
  Future<RegistroEquipo> obtenerRegistro() async {
    final plataforma = switch (_platform) {
      TargetPlatform.android => PlataformaMovil.android,
      TargetPlatform.iOS => PlataformaMovil.ios,
      _ => throw ErrorRegistroEquipo(FalloEquipo.noCompatible),
    };

    final InstallationIdentity identidad;
    try {
      identidad = await _storage.ensureIdentity();
    } on InstallationException catch (e) {
      throw ErrorRegistroEquipo(switch (e.failure) {
        InstallationFailure.temporarilyUnavailable => FalloEquipo.temporal,
        InstallationFailure.indeterminate => FalloEquipo.ilegible,
        InstallationFailure.unsupported => FalloEquipo.noCompatible,
      });
    }

    // Los datos descriptivos son opcionales: sin ellos se entra igual.
    DeviceInfo? info;
    try {
      info = await _channel.deviceInfo();
    } on DeviceException {
      info = null;
    }

    // `null` en Android o si App Attest no está disponible. En iOS el login se
    // intenta sin ella y decide el servidor (README → 9): si lo admite, las
    // marcas quedan PENDIENTE hasta que haya una atestación.
    AppAttestAttestation? atestacion;
    try {
      atestacion = await _integrity.loginAttestation(identidad);
    } on DeviceException {
      atestacion = null;
    }

    return RegistroEquipo(
      installationId: identidad.installationId,
      plataforma: plataforma,
      appVersion: _appVersion,
      clavePublica: identidad.publicKey,
      nombre: info?.name,
      fabricante: info?.manufacturer,
      modelo: info?.model,
      sistemaVersion: info?.systemVersion,
      atestacion: atestacion == null
          ? null
          : AtestacionEquipo(
              keyId: atestacion.keyId,
              attestation: atestacion.attestation,
            ),
    );
  }
}
