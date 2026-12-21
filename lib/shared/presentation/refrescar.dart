import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Recarga los datos privados en uso: deslizar en Inicio y volver del
/// segundo plano usan el mismo camino. Solo se piden de nuevo las consultas
/// que alguna pantalla está mostrando. Lo conecta `app/` (ver
/// `refrescoOverrides`): `shared/` no conoce a cada módulo.
final refrescarDatosProvider = Provider<void Function()>(
  (ref) => throw UnimplementedError(
    'refrescarDatosProvider se conecta en app/ (appOverrides).',
  ),
);
