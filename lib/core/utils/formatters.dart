import 'clock_time.dart';
import 'dates.dart';

/// Formatos de fecha/hora en español neutro, según la guía de contenido:
/// `14 dic 2026`, `08:58 a.m.`, `Lun 7 dic`, `Viernes 4 dic`.
abstract final class Fmt {
  static const _monthsShort = [
    'ene',
    'feb',
    'mar',
    'abr',
    'may',
    'jun',
    'jul',
    'ago',
    'sep',
    'oct',
    'nov',
    'dic',
  ];
  static const _monthsLong = [
    'Enero',
    'Febrero',
    'Marzo',
    'Abril',
    'Mayo',
    'Junio',
    'Julio',
    'Agosto',
    'Septiembre',
    'Octubre',
    'Noviembre',
    'Diciembre',
  ];
  static const _weekdaysShort = [
    'Lun',
    'Mar',
    'Mié',
    'Jue',
    'Vie',
    'Sáb',
    'Dom',
  ];
  static const _weekdaysLong = [
    'Lunes',
    'Martes',
    'Miércoles',
    'Jueves',
    'Viernes',
    'Sábado',
    'Domingo',
  ];

  /// `16 oct 2026`
  static String date(DateTime d) =>
      '${d.day} ${_monthsShort[d.month - 1]} ${d.year}';

  /// `Lun 7 dic`
  static String shortDay(DateTime d) =>
      '${_weekdaysShort[d.weekday - 1]} ${d.day} ${_monthsShort[d.month - 1]}';

  /// `Viernes 4 dic`
  static String longDay(DateTime d) =>
      '${_weekdaysLong[d.weekday - 1]} ${d.day} ${_monthsShort[d.month - 1]}';

  /// `Jueves, 17 de diciembre`
  static String fullDay(DateTime d) =>
      '${_weekdaysLong[d.weekday - 1]}, ${d.day} de '
      '${_monthsLong[d.month - 1].toLowerCase()}';

  /// `Diciembre 2026`
  static String monthYear(DateTime d) =>
      '${_monthsLong[d.month - 1]} ${d.year}';

  /// `28/12/2026` (para los selectores de fecha).
  static String numericDate(DateTime d) =>
      '${_two(d.day)}/${_two(d.month)}/${d.year}';

  /// `16 oct 2026` o `10 – 11 jul 2026` o `28 dic – 2 ene 2027`.
  static String dateRange(DateTime start, DateTime end) {
    if (Dates.isSameDay(start, end)) return date(start);
    if (start.year == end.year && start.month == end.month) {
      return '${start.day} – ${end.day} ${_monthsShort[end.month - 1]} ${end.year}';
    }
    if (start.year == end.year) {
      return '${start.day} ${_monthsShort[start.month - 1]} – ${date(end)}';
    }
    return '${date(start)} – ${date(end)}';
  }

  /// `07:28` (24 h) o `--:--` si no hay marca.
  static String time(ClockTime? t) =>
      t == null ? '--:--' : '${_two(t.hour)}:${_two(t.minute)}';

  /// `07:29 a.m.`
  static String time12(ClockTime t) {
    final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
    return '${_two(h)}:${_two(t.minute)} ${t.hour < 12 ? 'a.m.' : 'p.m.'}';
  }

  /// `07:30 – 16:30`
  static String timeRange(ClockTime a, ClockTime b, {String sep = ' – '}) =>
      '${time(a)}$sep${time(b)}';

  /// `1 día` / `3 días`
  static String days(int n) => n == 1 ? '1 día' : '$n días';

  /// Cantidad de días que admite medios días: `1 día`, `1.5 días`, `0.5 días`.
  static String dias(num n) => n == 1 ? '1 día' : '${number(n)} días';

  /// Cantidad con un decimal fijo: `1.0 día`, `0.5 días`.
  static String diasFijo(num n) =>
      '${n.toStringAsFixed(1)} ${n == 1 ? 'día' : 'días'}';

  /// `15`, `1.5`, `-0.5` (sin ceros decimales sobrantes).
  static String number(num n) {
    if (n == n.roundToDouble()) return n.round().toString();
    return n.toStringAsFixed(2).replaceFirst(RegExp(r'0+$'), '');
  }

  /// `+14` / `-1` / `0`.
  static String signed(num n) => n > 0 ? '+${number(n)}' : number(n);

  /// `7h 50m`, `45m`, `8h`.
  static String minutes(int m) {
    final h = m ~/ 60;
    final r = m % 60;
    if (h == 0) return '${r}m';
    if (r == 0) return '${h}h';
    return '${h}h ${r}m';
  }

  /// `8 dic · 11:00`
  static String dateTimeShort(DateTime d) =>
      '${d.day} ${_monthsShort[d.month - 1]} · '
      '${_two(d.hour)}:${_two(d.minute)}';

  /// `08:10` a partir de un `DateTime` de pared.
  static String clock(DateTime d) => '${_two(d.hour)}:${_two(d.minute)}';

  static String _two(int n) => n.toString().padLeft(2, '0');
}
