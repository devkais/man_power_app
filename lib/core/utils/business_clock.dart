import 'clock_time.dart';
import 'dates.dart';

/// Reloj de negocio: la API trabaja en `America/La_Paz` (UTC−4, sin horario
/// de verano). Todas las fechas y horas se muestran en esa zona sin importar
/// la zona del teléfono.
///
/// Convención: las fechas/horas de negocio se representan como `DateTime`
/// locales "de pared" (sus campos año/mes/día/hora ya son los de Bolivia).
abstract final class BusinessClock {
  static const Duration utcOffset = Duration(hours: -4);

  /// Identificador IANA de la zona del negocio.
  static const String zona = 'America/La_Paz';

  /// Reloj inyectable para pruebas.
  static DateTime Function() nowUtc = () => DateTime.now().toUtc();

  /// Fecha y hora actuales en Bolivia.
  static DateTime now() => _wall(nowUtc().add(utcOffset));

  /// Día actual en Bolivia (sin hora).
  static DateTime today() => Dates.dateOnly(now());

  /// Convierte un instante ISO 8601 (`2026-12-01T12:10:00.000Z`) a la hora de
  /// pared de Bolivia (`08:10`).
  static DateTime fromInstant(String iso) =>
      _wall(DateTime.parse(iso).toUtc().add(utcOffset));

  static DateTime? fromInstantOrNull(String? iso) =>
      iso == null ? null : fromInstant(iso);

  /// `AAAA-MM-DD` → fecha de negocio.
  static DateTime parseDate(String s) {
    final p = s.split('-').map(int.parse).toList();
    return DateTime(p[0], p[1], p[2]);
  }

  /// Fecha de negocio → `AAAA-MM-DD`.
  static String formatDate(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  /// `HH:mm` o `HH:mm:ss` → hora local sin conversión.
  static ClockTime parseTime(String s) {
    final p = s.split(':');
    return ClockTime(hour: int.parse(p[0]), minute: int.parse(p[1]));
  }

  static ClockTime? parseTimeOrNull(String? s) =>
      (s == null || s.isEmpty) ? null : parseTime(s);

  static DateTime _wall(DateTime u) =>
      DateTime(u.year, u.month, u.day, u.hour, u.minute, u.second);
}
