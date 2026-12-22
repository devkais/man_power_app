import 'dart:convert';

import '../../../core/platform/device_channel.dart';
import '../../../core/platform/device_integrity.dart';
import '../../../core/storage/installation_storage.dart';
import '../domain/resultado_marcacion.dart';
import '../domain/servicios_marcacion.dart';

/// Firma e integridad con la identidad del equipo que se registró en el login.
///
/// Aquí **nunca** se crea ni se regenera la identidad: una llave nueva sería
/// un celular sin aprobar y la sesión vigente no podría marcar con ella. Si se
/// perdió se lanza [IdentidadPerdida]: el siguiente login crea otra, que RRHH
/// debe aprobar.
class SeguridadEquipo implements ServicioFirma, ServicioIntegridad {
  SeguridadEquipo({
    required this._storage,
    required this._channel,
    required this._integrity,
  });

  final InstallationStorage _storage;
  final DeviceChannel _channel;
  final DeviceIntegrity _integrity;

  @override
  Future<String> installationId() async {
    final String? id;
    try {
      final estado = await _channel.keyStatus(installationKeyAlias);
      if (estado == KeyStatus.temporarilyUnavailable) {
        throw const FalloPreparacion(
          DeviceException(DeviceErrorCode.keyUnavailableTemporarily),
        );
      }
      if (estado != KeyStatus.available) throw const IdentidadPerdida();
      id = await _storage.currentInstallationId();
    } on ErrorMarcacion {
      rethrow;
    } on Object catch (e) {
      throw FalloPreparacion(e);
    }
    if (id == null) throw const IdentidadPerdida();
    return id;
  }

  @override
  Future<String> firmar(String cadena) async {
    try {
      final firma = await _channel.sign(
        installationKeyAlias,
        utf8.encode(cadena),
      );
      return base64Encode(firma);
    } on DeviceException catch (e) {
      if (e.code == DeviceErrorCode.keyNotFound ||
          e.code == DeviceErrorCode.keyPermanentlyInvalidated) {
        throw const IdentidadPerdida();
      }
      throw FalloPreparacion(e);
    }
  }

  @override
  Future<void> preparar() async {
    try {
      await _integrity.prepare();
    } on Object {
      // Sin integridad se marca igual (queda en revisión).
    }
  }

  @override
  Future<String?> token(String cadenaFirmada) async {
    try {
      return await _integrity.tokenFor(cadenaFirmada);
    } on Object {
      return null;
    }
  }
}
