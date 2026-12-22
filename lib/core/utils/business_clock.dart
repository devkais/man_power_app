import 'clock_time.dart';
import 'dates.dart';
import 'server_clock.dart';

/// Reloj de negocio: la API trabaja en `America/La_Paz` (UTC−4, sin horario
/// de verano). Todas las fechas y horas se muestran en esa zona sin importar
/// la zona del teléfono.
///
/// Convención: las fechas/horas de negocio se representan como `DateTime`
/// locales "de pared" (sus campos año/mes/día/hora ya son los de Bolivia).
/// Esos objetos **no son instantes**: nunca se les aplica `.toUtc()`. Para
/// comparar con un instante UTC se convierte el instante con [fromInstant].
///
/// La hora sale del reloj sincronizado con ManPower ([serverClock]); sin
/// referencia vigente usa la del teléfono. La única hora que NO se corrige es
/// `fechaHoraTelefono` de las marcaciones: ManPower la usa justo para detectar
/// diferencias, y se obtiene con [deviceNowUtc].
abstract final class BusinessClock {
  static const Duration utcOffset = Duration(hours: -4);

  /// Identificador IANA de la zona del negocio.
  static const String zona = 'America/La_Paz';

  /// Reloj sincronizado con el servidor. Lo alimenta `app/` con la cabecera
  /// `Date` y la `horaServidor` de la marcación.
  static ServerClock serverClock = ServerClock();

  /// Fuente del instante actual (UTC). Por defecto, el reloj sincronizado.
  /// Las pruebas pueden sustituirla; [reset] la restaura.
  static DateTime Function() nowUtc = _defaultNowUtc;

  static DateTime _defaultNowUtc() => serverClock.nowUtc();

  /// Restaura el reloj de producción (nuevo [serverClock] sin referencia).
  /// Las pruebas lo llaman en `tearDown`.
  static void reset() {
    serverClock.dispose();
    serverClock = ServerClock();
    nowUtc = _defaultNowUtc;
  }

  /// `true` si la hora de negocio viene de una referencia vigente del
  /// servidor; `false` = hora provisional del teléfono.
  static bool get synchronized => serverClock.synchronized;

  /// Hora REAL del teléfono en UTC, sin corregir: es la que se envía como
  /// `fechaHoraTelefono` en la marcación.
  static DateTime deviceNowUtc() => serverClock.deviceNowUtc();

  /// Fecha y hora actuales en Bolivia.
  static DateTime now() => _wall(nowUtc().add(utcOffset));

  /// Día actual en Bolivia (sin hora).
  static DateTime today() => Dates.dateOnly(now());

  /// Convierte un instante ISO 8601 (`2026-12-01T12:10:00.000Z`) a la hora de
  /// pared de Bolivia (`08:10`). Como [parseInstant], exige `Z` o
  /// desplazamiento: sin zona dependería de la del teléfono.
  static DateTime fromInstant(String iso) => fromUtc(parseInstant(iso));

  /// Un instante ya parseado → hora de pared de Bolivia.
  static DateTime fromUtc(DateTime utc) => _wall(utc.toUtc().add(utcOffset));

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

  /// Instante UTC con toda su precisión (milisegundos incluidos). La hora de
  /// pared de [fromInstant] descarta los milisegundos; para comparar
  /// operaciones se usa este.
  static DateTime parseInstant(String iso) {
    final texto = iso.trim();
    if (!_conDesplazamiento.hasMatch(texto)) {
      throw FormatException('Instante sin zona horaria explícita', iso);
    }
    return DateTime.parse(texto).toUtc();
  }

  static final _horaLocal = RegExp(r'^(\d{2}):(\d{2})(?::(\d{2})(?:\.\d+)?)?$');
  static final _conDesplazamiento = RegExp(
    r'^\d{4}-\d{2}-\d{2}[T ]\d{2}:\d{2}(:\d{2}(\.\d+)?)?(Z|[+-]\d{2}(:?\d{2})?)$',
  );

  /// Hora del día de Bolivia desde cualquiera de los formatos de los
  /// contratos: `08:00`, `08:00:00` (locales, sin conversión), un instante
  /// ISO con `Z` o con desplazamiento explícito (se convierte a Bolivia).
  /// Un formato desconocido lanza [FormatException].
  static ClockTime parseTime(String s) {
    final texto = s.trim();
    final local = _horaLocal.firstMatch(texto);
    if (local != null) {
      final hora = int.parse(local.group(1)!);
      final minuto = int.parse(local.group(2)!);
      final segundo = int.tryParse(local.group(3) ?? '0')!;
      if (hora > 23 || minuto > 59 || segundo > 59) {
        throw FormatException('Hora fuera de rango', s);
      }
      return ClockTime(hour: hora, minute: minuto);
    }
    if (_conDesplazamiento.hasMatch(texto)) {
      return ClockTime.fromDateTime(fromInstant(texto));
    }
    throw FormatException('Formato de hora no reconocido', s);
  }

  /// `null` o vacío = dato no disponible; un formato inválido lanza
  /// [FormatException].
  static ClockTime? parseTimeOrNull(String? s) =>
      (s == null || s.isEmpty) ? null : parseTime(s);

  static DateTime _wall(DateTime u) =>
      DateTime(u.year, u.month, u.day, u.hour, u.minute, u.second);
}
