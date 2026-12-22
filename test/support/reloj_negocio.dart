import 'package:flutter_test/flutter_test.dart';
import 'package:man_power_app/core/utils/business_clock.dart';
import 'package:man_power_app/core/utils/business_day.dart';
import 'package:man_power_app/core/utils/server_clock.dart';

/// Reloj del teléfono de pruebas, con el tiempo de pared y el monotónico por
/// separado para simular suspensiones y cambios manuales de hora sin esperar.
/// Empieza el martes 8 de diciembre de 2026 a las 11:00 en Bolivia.
class RelojDePrueba {
  RelojDePrueba({
    DateTime? telefono,
    ServerClock Function(RelojDePrueba)? crear,
  }) : _wall = telefono?.toUtc() ?? DateTime.utc(2026, 12, 8, 15) {
    reloj =
        crear?.call(this) ??
        ServerClock(wallClock: () => _wall, monotonicClock: () => _mono);
  }

  DateTime _wall;
  Duration _mono = Duration.zero;
  late final ServerClock reloj;

  DateTime get telefono => _wall;
  Duration get monotonico => _mono;

  /// Paso normal del tiempo: avanzan los dos relojes.
  void avanzar(Duration d) {
    _wall = _wall.add(d);
    _mono += d;
  }

  /// El sistema durmió: el reloj de pared avanzó y el monotónico no.
  void suspender(Duration d) => _wall = _wall.add(d);

  /// El usuario cambió la hora del teléfono (no afecta al monotónico).
  void cambiarHoraTelefono(Duration d) => _wall = _wall.add(d);

  /// Instala este reloj como el de negocio y lo restaura al terminar la
  /// prueba (así ninguna prueba hereda la referencia de otra).
  static RelojDePrueba instalar({DateTime? telefono}) {
    final r = RelojDePrueba(telefono: telefono);
    BusinessClock.reset();
    BusinessClock.serverClock.dispose();
    BusinessClock.serverClock = r.reloj;
    addTearDown(BusinessClock.reset);
    return r;
  }
}

/// Día de negocio sin temporizador: para pruebas de widgets cuyo árbol no se
/// desmonta antes de que `flutter_test` compruebe los timers pendientes.
class DiaDeNegocioSinTemporizador extends BusinessDayController {
  @override
  DateTime build() => BusinessClock.today();
}
