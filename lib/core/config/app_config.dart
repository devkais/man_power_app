import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Configuración de entorno, leída al compilar desde el `.env` de la raíz:
/// ```
/// flutter run --dart-define-from-file=.env
/// ```
/// Variables:
/// - `API_BASE_URL`: URL base con el prefijo `/api`
///   (p. ej. `https://servidor/api`).
class AppConfig {
  const AppConfig({required this.apiBaseUrl});

  factory AppConfig.fromEnvironment() =>
      const AppConfig(apiBaseUrl: String.fromEnvironment('API_BASE_URL'));

  /// URL base de la API, incluido `/api`.
  final String apiBaseUrl;

  /// Por la API viajan la contraseña, el token y la ubicación, y Dart no
  /// aplica el bloqueo de tráfico sin cifrar de Android: una compilación
  /// `release` no se abre con una URL `http`. En depuración se permite, para
  /// un servidor local.
  void exigirCifrado({bool release = kReleaseMode}) {
    if (release && Uri.tryParse(apiBaseUrl.trim())?.scheme == 'http') {
      throw StateError('API_BASE_URL debe usar https en release.');
    }
  }
}

final appConfigProvider = Provider<AppConfig>(
  (ref) => AppConfig.fromEnvironment(),
);
