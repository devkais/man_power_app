import 'version_publicada.dart';

/// De dónde se obtienen las versiones publicadas de la app.
abstract interface class ReleasesRepository {
  /// Página de descargas, para instalar a mano.
  String get paginaDescargas;

  /// Última versión publicada.
  Future<VersionPublicada> ultima();

  /// Descarga [apk] en la ruta [destino] informando el avance (0→1). El
  /// archivo solo aparece en [destino] cuando la descarga terminó completa.
  Future<void> descargar(
    ApkPublicado apk,
    String destino, {
    required void Function(double) onProgreso,
  });
}
