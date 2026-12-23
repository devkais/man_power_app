/// Qué versión del tutorial vio cada cuenta en este celular.
abstract interface class TutorialRepository {
  /// 0: nunca lo vio, o lo guardado está dañado.
  int versionVista(int cuentaId);

  /// Lanza si no se guardó.
  Future<void> guardarVista(int cuentaId, int version);
}
