import 'package:flutter/foundation.dart';

import '../../../core/utils/business_clock.dart';
import '../../../core/utils/clock_time.dart';
import '../../../core/utils/json_reader.dart';
import '../../asistencias/public/domain.dart' show Marcacion;
import 'geocerca.dart';

/// Tramo del horario de hoy (`horarioHoy[]`), en hora de Bolivia. Solo
/// informativo: no restringe la marcación.
@immutable
class TramoHorario {
  const TramoHorario(this.inicio, this.fin);

  final ClockTime inicio;
  final ClockTime fin;

  @override
  bool operator ==(Object other) =>
      other is TramoHorario && other.inicio == inicio && other.fin == fin;

  @override
  int get hashCode => Object.hash(inicio, fin);
}

/// `GET /movil/marcacion/contexto`. No lee `biometriaRequerida`: la app exige
/// huella o rostro en cada marca, diga lo que diga el servidor.
@immutable
class ContextoMarcacion {
  const ContextoMarcacion({
    required this.horaServidor,
    required this.habilitada,
    this.geocercas = const [],
    this.horarioHoy = const [],
    this.ultimaMarca,
  });

  factory ContextoMarcacion.fromJson(Map<String, dynamic> j) {
    final ultima = j['ultimaMarca'] as Map<String, dynamic>?;
    return ContextoMarcacion(
      horaServidor: BusinessClock.parseInstant(j.str('horaServidor')),
      // Sin el dato no se asume que se pueda marcar.
      habilitada: j.boolean('habilitada'),
      geocercas: List.unmodifiable(
        j.objects('geocercas').map(Geocerca.fromJsonOrNull).nonNulls,
      ),
      horarioHoy: List.unmodifiable(_horario(j.objects('horarioHoy'))),
      ultimaMarca: ultima == null ? null : Marcacion.fromJson(ultima),
    );
  }

  /// El horario es informativo: un tramo ilegible se omite sin impedir marcar.
  static Iterable<TramoHorario> _horario(
    List<Map<String, dynamic>> tramos,
  ) sync* {
    for (final t in tramos) {
      try {
        yield TramoHorario(
          BusinessClock.parseTime(t.str('horaInicio')),
          BusinessClock.parseTime(t.str('horaFin')),
        );
      } on FormatException {
        continue;
      }
    }
  }

  /// Instante UTC del servidor al responder.
  final DateTime horaServidor;
  final bool habilitada;
  final List<Geocerca> geocercas;
  final List<TramoHorario> horarioHoy;

  /// Última marca de hoy (reloj o celular); `null` si no hay.
  final Marcacion? ultimaMarca;
}
