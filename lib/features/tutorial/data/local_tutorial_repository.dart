import 'package:shared_preferences/shared_preferences.dart';

import '../domain/tutorial_repository.dart';

/// Es una preferencia del dispositivo: la API no la conoce. Cerrar sesión no
/// la borra, para no repetir el tutorial al volver a entrar.
class LocalTutorialRepository implements TutorialRepository {
  const LocalTutorialRepository(this._prefs);

  final SharedPreferences _prefs;

  static String clave(int cuentaId) => 'tutorial-visto-$cuentaId';

  @override
  int versionVista(int cuentaId) {
    // `get` y no `getInt`, que lanza si lo guardado es de otro tipo.
    final guardada = _prefs.get(clave(cuentaId));
    return guardada is int && guardada > 0 ? guardada : 0;
  }

  @override
  Future<void> guardarVista(int cuentaId, int version) async {
    // `SharedPreferences` avisa algunos fallos con `false` en vez de lanzar.
    if (!await _prefs.setInt(clave(cuentaId), version)) {
      throw StateError('No se pudo guardar el tutorial visto');
    }
  }
}
