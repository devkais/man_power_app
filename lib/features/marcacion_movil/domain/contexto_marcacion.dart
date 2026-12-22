import 'package:flutter/foundation.dart';

import '../../../core/utils/business_clock.dart';
import '../../../core/utils/clock_time.dart';
import '../../../core/utils/json_reader.dart';
import '../../asistencias/public/domain.dart' show Marcacion;
import 'geocerca.dart';

/// `biometriaRequerida` del contexto.
enum BiometriaRequerida {
  ninguna('NINGUNA'),

  /// Huella o rostro del propio teléfono antes de enviar.
  local('LOCAL'),

  /// Valor que la app aún no conoce (se conserva su texto).
  desconocida('');

  const BiometriaRequerida(this.codigo);

  final String codigo;

  static BiometriaRequerida fromCodigo(String codigo) =>
      values.firstWhere((b) => b.codigo == codigo, orElse: () => desconocida);
}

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

/// `GET /movil/marcacion/contexto`.
@immutable
class ContextoMarcacion {
  const ContextoMarcacion({
    required this.horaServidor,
    required this.habilitada,
    this.geocercas = const [],
    this.biometria = BiometriaRequerida.ninguna,
    this.biometriaCodigo = 'NINGUNA',
    this.horarioHoy = const [],
    this.ultimaMarca,
  });

  factory ContextoMarcacion.fromJson(Map<String, dynamic> j) {
    final biometria = j.strOrNull('biometriaRequerida') ?? 'NINGUNA';
    final ultima = j['ultimaMarca'] as Map<String, dynamic>?;
    return ContextoMarcacion(
      horaServidor: BusinessClock.parseInstant(j.str('horaServidor')),
      // Sin el dato no se asume que se pueda marcar.
      habilitada: j.boolean('habilitada'),
      geocercas: List.unmodifiable(
        j.objects('geocercas').map(Geocerca.fromJsonOrNull).nonNulls,
      ),
      biometria: BiometriaRequerida.fromCodigo(biometria),
      biometriaCodigo: biometria,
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
  final BiometriaRequerida biometria;
  final String biometriaCodigo;
  final List<TramoHorario> horarioHoy;

  /// Última marca de hoy (reloj o celular); `null` si no hay.
  final Marcacion? ultimaMarca;

  /// Un requisito que la app no conoce también se verifica: pedir de más es
  /// preferible a enviar una marca que quede en revisión.
  bool get requiereBiometria => biometria != BiometriaRequerida.ninguna;
}
