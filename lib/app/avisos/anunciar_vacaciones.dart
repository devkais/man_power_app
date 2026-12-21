import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/notifications/ids_notificaciones.dart';
import '../../core/notifications/local_notifications.dart';
import '../../core/utils/formatters.dart';
import '../../features/avisos/presentation/avisos_providers.dart';
import '../../features/perfil/presentation/recordatorios_view_model.dart';
import '../../features/vacaciones/public/domain.dart';
import '../../features/vacaciones/public/providers.dart';

/// `true` si la app está en pantalla (la mascota puede hablar). Se puede
/// reemplazar en pruebas.
final appEnPantallaProvider = Provider<bool Function()>(
  (ref) => () {
    try {
      return WidgetsBinding.instance.lifecycleState ==
          AppLifecycleState.resumed;
    } on Object {
      return false;
    }
  },
);

/// Decide por dónde se anuncia cada cambio de solicitud, una sola vez:
/// - Aprobada / no aprobada con la app en pantalla y la mascota activa: lo
///   dice la mascota (queda también en la bandeja).
/// - Si no, queda en la bandeja y, con "Estado de vacaciones" encendido,
///   llega una notificación al teléfono.
/// - Otros cambios (anulada, reprogramada): solo la notificación.
/// La notificación es privada (en la pantalla bloqueada el sistema puede
/// ocultar el detalle) y no dice quién resolvió.
final anunciarVacacionesProvider = Provider.autoDispose<void>((ref) {
  final eventos = ref.watch(cambiosVacacionesProvider);
  final preferencias = ref.watch(recordatoriosViewModelProvider).value;
  // Hasta saber si el usuario quiere notificaciones no se decide nada.
  if (preferencias == null) return;
  final pendientes = eventos.where((e) => !e.notificado).toList();
  if (pendientes.isEmpty) return;

  final controller = ref.read(cambiosVacacionesProvider.notifier);
  final notificaciones = ref.read(localNotificationsProvider);
  final enPantalla = ref.read(appEnPantallaProvider)();
  final mascota = ref.read(mostrarMascotaProvider);

  // Se marcan antes de mostrar: aunque se reconstruya, no se repiten.
  Future.microtask(() {
    for (final e in pendientes.reversed) {
      controller.marcarNotificado(e);
      final hablaMascota = esAvisoDeVacaciones(e) && enPantalla && mascota;
      if (hablaMascota || !preferencias.estadoVacaciones) continue;
      unawaited(
        notificaciones.mostrar(
          id: IdsNotificaciones.solicitud(e.solicitudId),
          titulo: _titulo(e),
          cuerpo:
              '${Fmt.dateRange(e.fechaDesde, e.fechaHasta)} · '
              '${Fmt.dias(e.cantidadDias)}',
          privada: true,
        ),
      );
    }
  });
});

String _titulo(EventoSolicitud e) => switch (e.estado) {
  EstadoSolicitud.rechazada => 'Solicitud ${e.folioVisible} no fue aprobada',
  _ => 'Solicitud ${e.folioVisible} ${e.estado.etiqueta.toLowerCase()}',
};
