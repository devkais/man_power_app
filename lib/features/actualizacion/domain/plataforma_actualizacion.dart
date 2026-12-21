/// Lo que el actualizador necesita del sistema (Android). Se reemplaza en
/// pruebas.
abstract interface class PlataformaActualizacion {
  /// `false` fuera de Android: no hay actualizador.
  bool get disponible;
  Future<int> versionCode();
  Future<List<String>> abis();
  Future<String> carpeta();
  Future<String> sha256(String path);
  Future<bool> puedeInstalar();
  Future<void> pedirPermiso();
  Future<void> instalar(String path);
  Future<void> abrirUrl(String url);
}
