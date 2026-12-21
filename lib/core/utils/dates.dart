/// Utilidades de calendario sin Flutter UI (equivalen a las de `DateUtils`
/// de Material, que `domain/` no puede importar).
abstract final class Dates {
  /// [d] sin hora: medianoche del mismo día.
  static DateTime dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

  /// `true` si ambas fechas caen en el mismo día (las dos `null` no cuentan).
  static bool isSameDay(DateTime? a, DateTime? b) =>
      a != null &&
      b != null &&
      a.year == b.year &&
      a.month == b.month &&
      a.day == b.day;
}
