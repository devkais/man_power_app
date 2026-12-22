import 'package:shared_preferences/shared_preferences.dart';

/// Señal persistente «restauración bloqueada»: la última sesión terminó y no
/// consta que su token se haya borrado. Vive fuera del almacenamiento seguro
/// para sobrevivir a un fallo suyo, y no guarda token, nombre ni
/// identificadores.
abstract interface class SessionRestoreLock {
  bool get active;
  Future<void> activate();
  Future<void> release();
}

class PreferencesRestoreLock implements SessionRestoreLock {
  const PreferencesRestoreLock(this._prefs);

  static const key = 'kais-restauracion-bloqueada';
  final SharedPreferences _prefs;

  @override
  bool get active => _prefs.getBool(key) ?? false;

  @override
  Future<void> activate() async => _exigir(await _prefs.setBool(key, true));

  @override
  Future<void> release() async => _exigir(await _prefs.remove(key));

  /// `SharedPreferences` avisa algunos fallos con `false` en vez de lanzar.
  static void _exigir(bool guardado) {
    if (!guardado) throw StateError('No se pudo guardar la preferencia');
  }
}

/// Señal en memoria (pruebas).
class MemoryRestoreLock implements SessionRestoreLock {
  @override
  bool active = false;

  @override
  Future<void> activate() async => active = true;

  @override
  Future<void> release() async => active = false;
}
