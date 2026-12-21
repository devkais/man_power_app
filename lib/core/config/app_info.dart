import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Metadatos de la app visibles para el usuario. La versión se lee del
/// `pubspec.yaml` (`version`), que se empaqueta como asset.
class AppInfo {
  const AppInfo({required this.version});

  /// `version: 1.0.1+2` → `1.0.1`.
  factory AppInfo.fromPubspec(String pubspec) {
    String? valor(String clave) {
      final m = RegExp(
        '^$clave:'
        r'''\s*['"]?([^'"\s#]+)''',
        multiLine: true,
      ).firstMatch(pubspec);
      return m?.group(1);
    }

    return AppInfo(version: (valor('version') ?? '').split('+').first);
  }

  /// Lee el `pubspec.yaml` empaquetado.
  static Future<AppInfo> load() async =>
      AppInfo.fromPubspec(await rootBundle.loadString('pubspec.yaml'));

  static const String name = 'KAIS Bienestar Laboral';

  /// Quién publica la app (se muestra en Perfil). No se lee de `publish_to`
  /// del `pubspec.yaml`: ese campo es de pub y debe valer `none` porque la
  /// app usa un paquete local (`path:`).
  static const String publisher = 'jairo.fpl';

  /// Versión sin número de compilación (p. ej. `1.0.1`).
  final String version;

  /// Versión para mostrar: `v1.0.1`.
  String get versionVisible => version.isEmpty ? '—' : 'v$version';
}

/// Se sobreescribe al arrancar con [AppInfo.load] (ver `app/bootstrap.dart`).
final appInfoProvider = Provider<AppInfo>((ref) => const AppInfo(version: ''));
