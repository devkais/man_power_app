import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../data/canal_actualizacion.dart';
import '../data/github_releases_repository.dart';
import '../domain/plataforma_actualizacion.dart';
import '../domain/releases_repository.dart';

/// Si la consulta falla (sin red, GitHub lento) se reintenta sola tras
/// estas esperas.
final reintentosActualizacionProvider = Provider<List<Duration>>(
  (ref) => const [
    Duration(seconds: 30),
    Duration(minutes: 2),
    Duration(minutes: 10),
  ],
);

final plataformaActualizacionProvider = Provider<PlataformaActualizacion>(
  (ref) => CanalActualizacion(
    disponible: !kIsWeb && defaultTargetPlatform == TargetPlatform.android,
  ),
);

final releasesRepositoryProvider = Provider<ReleasesRepository>((ref) {
  final cliente = http.Client();
  ref.onDispose(cliente.close);
  return GithubReleasesRepository(cliente);
});
