import 'package:flutter/foundation.dart';

/// Preferencias de recordatorios del empleado.
@immutable
class Recordatorios {
  const Recordatorios({
    required this.entradaManana,
    required this.almuerzo,
    required this.estadoVacaciones,
  });

  final bool entradaManana;
  final bool almuerzo;
  final bool estadoVacaciones;

  /// Entrada y almuerzo avisan a una hora fija: necesitan alarmas exactas.
  /// El de vacaciones no.
  bool get conHora => entradaManana || almuerzo;

  Recordatorios copyWith({
    bool? entradaManana,
    bool? almuerzo,
    bool? estadoVacaciones,
  }) => Recordatorios(
    entradaManana: entradaManana ?? this.entradaManana,
    almuerzo: almuerzo ?? this.almuerzo,
    estadoVacaciones: estadoVacaciones ?? this.estadoVacaciones,
  );
}
