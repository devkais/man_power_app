import 'package:flutter/foundation.dart';

import 'vacaciones.dart';

/// Cambio de estado observado en una solicitud (p. ej. PENDIENTE →
/// APROBADA). Guarda lo necesario para reconstruir su aviso o notificación
/// aunque la app se cierre antes de mostrarlo.
@immutable
class EventoSolicitud {
  const EventoSolicitud({
    required this.solicitudId,
    required this.estado,
    required this.fechaDesde,
    required this.fechaHasta,
    required this.cantidadDias,
    required this.detectado,
    this.revision = 0,
    this.notificado = false,
  });

  factory EventoSolicitud.fromJson(Map<String, dynamic> j) => EventoSolicitud(
    solicitudId: (j['id'] as num).toInt(),
    estado: EstadoSolicitud.fromCodigo(j['estado'] as String),
    fechaDesde: DateTime.parse(j['desde'] as String),
    fechaHasta: DateTime.parse(j['hasta'] as String),
    cantidadDias: (j['dias'] as num).toDouble(),
    detectado: DateTime.fromMillisecondsSinceEpoch((j['t'] as num).toInt()),
    revision: (j['rev'] as num?)?.toInt() ?? 0,
    notificado: j['notificado'] == true,
  );

  final int solicitudId;
  final EstadoSolicitud estado;
  final DateTime fechaDesde;
  final DateTime fechaHasta;
  final double cantidadDias;
  final DateTime detectado;

  /// Sube si la misma solicitud vuelve al mismo estado más adelante.
  final int revision;

  /// Ya se decidió su canal (mascota o teléfono): no se vuelve a anunciar.
  final bool notificado;

  /// Identidad estable del hecho, p. ej. `solicitud-529-APROBADA`.
  String get evento => 'solicitud-$solicitudId-${estado.codigo}';

  String get folioVisible => '#$solicitudId';

  EventoSolicitud conNotificado() => EventoSolicitud(
    solicitudId: solicitudId,
    estado: estado,
    fechaDesde: fechaDesde,
    fechaHasta: fechaHasta,
    cantidadDias: cantidadDias,
    detectado: detectado,
    revision: revision,
    notificado: true,
  );

  Map<String, Object> toJson() => {
    'id': solicitudId,
    'estado': estado.codigo,
    'desde': _fecha(fechaDesde),
    'hasta': _fecha(fechaHasta),
    'dias': cantidadDias,
    't': detectado.millisecondsSinceEpoch,
    'rev': revision,
    'notificado': notificado,
  };

  /// `2026-12-14`.
  static String fechaClave(DateTime d) => _fecha(d);

  static String _fecha(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';
}

/// Estados actuales por id de solicitud (`{"529": "APROBADA"}`). Uno
/// desconocido no se anota: se conserva el último que sí se entendió.
Map<String, String> estadosDe(List<SolicitudVacaciones> solicitudes) => {
  for (final s in solicitudes)
    if (s.estado != EstadoSolicitud.desconocido) '${s.id}': s.estado.codigo,
};

/// Compara las solicitudes con los últimos estados conocidos y devuelve los
/// cambios. Sin estados conocidos (primera carga) no hay cambios: solo se
/// toma el punto de partida. Una solicitud nueva tampoco es un cambio.
///
/// [previos] son los eventos ya registrados: si la misma solicitud vuelve a
/// un estado que ya tuvo, el evento nuevo sube de [EventoSolicitud.revision].
List<EventoSolicitud> detectarCambios({
  required Map<String, String>? conocidos,
  required List<SolicitudVacaciones> solicitudes,
  required List<EventoSolicitud> previos,
  required DateTime ahora,
}) {
  if (conocidos == null) return const [];
  final cambios = <EventoSolicitud>[];
  for (final s in solicitudes) {
    if (s.estado == EstadoSolicitud.desconocido) continue;
    final antes = conocidos['${s.id}'];
    if (antes == null || antes == s.estado.codigo) continue;
    final repetidos = previos
        .where((e) => e.solicitudId == s.id && e.estado == s.estado)
        .length;
    cambios.add(
      EventoSolicitud(
        solicitudId: s.id,
        estado: s.estado,
        fechaDesde: s.fechaDesde,
        fechaHasta: s.fechaHasta,
        cantidadDias: s.cantidadDias,
        detectado: ahora,
        revision: repetidos,
      ),
    );
  }
  return cambios;
}
