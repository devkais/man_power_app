import 'package:flutter/foundation.dart';

/// Hora de pared (`HH:mm`) sin fecha ni zona: la hora de negocio de Bolivia
/// tal como la entrega la API. Reemplaza a `TimeOfDay` fuera de las vistas
/// para que `domain/` no dependa de Material.
@immutable
class ClockTime implements Comparable<ClockTime> {
  const ClockTime({required this.hour, required this.minute})
    : assert(hour >= 0 && hour < 24),
      assert(minute >= 0 && minute < 60);

  /// Hora y minuto de [d] (sin conversión de zona).
  ClockTime.fromDateTime(DateTime d) : hour = d.hour, minute = d.minute;

  /// Minutos desde la medianoche.
  factory ClockTime.fromMinutes(int minutes) {
    final m = minutes % (24 * 60);
    return ClockTime(hour: m ~/ 60, minute: m % 60);
  }

  final int hour;
  final int minute;

  /// Minutos desde la medianoche.
  int get minutesOfDay => hour * 60 + minute;

  bool isBefore(ClockTime other) => compareTo(other) < 0;
  bool isAfter(ClockTime other) => compareTo(other) > 0;

  @override
  int compareTo(ClockTime other) => minutesOfDay - other.minutesOfDay;

  @override
  bool operator ==(Object other) =>
      other is ClockTime && other.hour == hour && other.minute == minute;

  @override
  int get hashCode => Object.hash(hour, minute);

  @override
  String toString() =>
      '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';
}
