import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../domain/releases_repository.dart';
import '../domain/version_publicada.dart';

/// Lee los releases públicos de GitHub (no la API de KAIS ni la API de
/// GitHub: la descarga directa no tiene límite de consultas).
class GithubReleasesRepository implements ReleasesRepository {
  GithubReleasesRepository(this._http);

  final http.Client _http;

  static const repo = 'devkais/man_power_app';
  static const versionJson =
      'https://github.com/$repo/releases/latest/download/version.json';

  /// Respaldo: la página de descargas, para instalar a mano.
  static const pagina = 'https://github.com/$repo/releases/latest';

  @override
  String get paginaDescargas => pagina;

  @override
  Future<VersionPublicada> ultima() async {
    final r = await _http
        .get(Uri.parse(versionJson))
        .timeout(const Duration(seconds: 15));
    if (r.statusCode != 200) {
      throw HttpException('version.json: HTTP ${r.statusCode}');
    }
    return VersionPublicada.fromJson(
      jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>,
    );
  }

  /// Escribe en un archivo temporal y solo lo renombra al terminar completo.
  @override
  Future<void> descargar(
    ApkPublicado apk,
    String ruta, {
    required void Function(double) onProgreso,
  }) async {
    final destino = File(ruta);
    final temporal = File('$ruta.parcial');
    final respuesta = await _http
        .send(http.Request('GET', Uri.parse(apk.url)))
        .timeout(const Duration(seconds: 30));
    if (respuesta.statusCode != 200) {
      throw HttpException('APK: HTTP ${respuesta.statusCode}');
    }
    final total = respuesta.contentLength ?? apk.bytes;
    final salida = temporal.openWrite();
    var recibidos = 0;
    try {
      await for (final parte in respuesta.stream.timeout(
        const Duration(seconds: 30),
      )) {
        salida.add(parte);
        recibidos += parte.length;
        if (total > 0) onProgreso((recibidos / total).clamp(0, 1));
      }
      await salida.flush();
    } finally {
      await salida.close();
    }
    if (await destino.exists()) await destino.delete();
    await temporal.rename(destino.path);
  }
}
