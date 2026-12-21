import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/vacaciones/public/providers.dart';
import '../../shared/domain/avisos/aviso.dart';

/// Avisos simulados del prototipo. Solo existen compilando con
/// `--dart-define=AVISOS_DEMO=true`: una versión normal nunca los muestra.
const bool avisosDemoActivos = bool.fromEnvironment('AVISOS_DEMO');

final avisosDemoProvider = Provider.autoDispose<List<Aviso>>((ref) {
  final solicitudes = ref.watch(vacacionesViewModelProvider).value?.solicitudes;
  final creado = DateTime(2026, 12, 10);
  return [
    Aviso(
      fuente: 'demo',
      evento: 'actualizacion-1.0.6',
      nivel: NivelAviso.normal,
      tono: TonoAviso.informacion,
      frase: '¡Hay una nueva versión de KAIS! ¿La vemos?',
      titulo: 'Versión 1.0.6 disponible',
      resumen: 'Mascota asistente y avisos de vacaciones',
      creado: creado,
      accion: const VerActualizacion(2007),
    ),
    Aviso(
      fuente: 'demo',
      evento: 'solicitud-aprobada',
      nivel: NivelAviso.importante,
      tono: TonoAviso.exito,
      frase: '¡Aprobaron tu solicitud de vacaciones!',
      titulo: 'Solicitud de vacaciones aprobada',
      resumen: 'Toca para ver el detalle',
      creado: creado,
      accion: solicitudes == null || solicitudes.isEmpty
          ? null
          : AbrirSolicitud(solicitudes.first.id),
    ),
  ];
});
