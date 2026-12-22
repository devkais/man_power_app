/// Reloj del servidor de pruebas. Solo avanza cuando lo decide la prueba.
/// El instante inicial por defecto es el martes 8 de diciembre a las 11 en Bolivia.
class FakeServerClock {
  FakeServerClock([DateTime? inicio])
    : _utc = inicio?.toUtc() ?? DateTime.utc(2026, 12, 8, 15);

  static const _bolivia = Duration(hours: -4);
  DateTime _utc;

  DateTime get nowUtc => _utc;
  void avanzar(Duration intervalo) => _utc = _utc.add(intervalo);

  // Campos de calendario boliviano sobre UTC para evitar que la zona del
  // equipo de desarrollo afecte a los días y a las diferencias entre fechas.
  DateTime get ahora => _utc.add(_bolivia);
  DateTime get hoy => DateTime.utc(ahora.year, ahora.month, ahora.day);

  static DateTime instante(DateTime dia, [int hora = 0, int minuto = 0]) =>
      DateTime.utc(
        dia.year,
        dia.month,
        dia.day,
        hora,
        minuto,
      ).subtract(_bolivia);
}
