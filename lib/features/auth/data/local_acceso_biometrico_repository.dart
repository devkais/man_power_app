import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/storage/installation_storage.dart';
import '../domain/acceso_biometrico.dart';

/// La preferencia en el dispositivo: la API no la conoce.
class LocalAccesoBiometricoRepository implements AccesoBiometricoRepository {
  const LocalAccesoBiometricoRepository(this._prefs, this._instalacion);

  static const clave = 'kais-acceso-biometrico';
  static const claveRechazo = 'kais-acceso-biometrico-rechazado';

  final SharedPreferences _prefs;
  final InstallationStorage _instalacion;

  /// `usuarioId|installationId`.
  @override
  AsociacionAcceso? get asociacion {
    final partes = _prefs.getString(clave)?.split('|');
    final usuarioId = int.tryParse(partes?.first ?? '');
    if (partes == null || partes.length != 2 || usuarioId == null) return null;
    if (partes.last.isEmpty) return null;
    return AsociacionAcceso(usuarioId: usuarioId, installationId: partes.last);
  }

  @override
  Future<void> activar(int usuarioId) async {
    final id = await _instalacion.currentInstallationId();
    if (id == null) throw StateError('Celular sin identidad');
    _exigir(await _prefs.setString(clave, '$usuarioId|$id'));
    await _prefs.remove(claveRechazo);
  }

  @override
  Future<void> desactivar() async => _exigir(await _prefs.remove(clave));

  @override
  Future<bool> esDeOtraInstalacion() async {
    final guardada = asociacion?.installationId;
    if (guardada == null) {
      return _prefs.containsKey(clave) ||
          await _instalacion.isFromPreviousInstall();
    }
    // Con la preferencia presente no hubo reinstalación, que la borra.
    try {
      return await _instalacion.currentInstallationId() != guardada;
    } on InstallationException {
      return false;
    }
  }

  @override
  bool ofertaRechazada(int usuarioId) =>
      _prefs.getInt(claveRechazo) == usuarioId;

  @override
  Future<void> rechazarOferta(int usuarioId) =>
      _prefs.setInt(claveRechazo, usuarioId);

  /// `SharedPreferences` avisa algunos fallos con `false` en vez de lanzar.
  static void _exigir(bool guardado) {
    if (!guardado) throw StateError('No se pudo guardar la preferencia');
  }
}
