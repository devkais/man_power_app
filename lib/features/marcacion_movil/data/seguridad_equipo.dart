import 'dart:convert';

import '../../../core/platform/device_channel.dart';
import '../../../core/storage/installation_storage.dart';
import '../domain/resultado_marcacion.dart';
import '../domain/servicios_marcacion.dart';

/// Firma con la identidad del equipo que se registró en el login.
///
/// Aquí **nunca** se crea ni se regenera la identidad: una llave nueva sería
/// un celular sin aprobar y la sesión vigente no podría marcar con ella. Si se
/// perdió se lanza [IdentidadPerdida]: el siguiente login crea otra, que RRHH
/// debe aprobar.
class SeguridadEquipo implements ServicioFirma {
  SeguridadEquipo({required this._storage, required this._channel});

  final InstallationStorage _storage;
  final DeviceChannel _channel;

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
}
