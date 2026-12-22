import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'business_clock.dart';

/// Día de negocio en La Paz que avanza solo: a medianoche de Bolivia, al
/// reanudar la app ([BusinessDayController.check]) y cuando el reloj
/// sincronizado recibe una corrección relevante o su referencia deja de estar
/// vigente (p. ej. tras una suspensión). Los periodos de consulta lo
/// observan para no quedarse en el día anterior.
///
/// Notifica solo si cambia el día; una corrección que deja el mismo día solo
/// recalcula la próxima medianoche. Nunca se dispara por segundo.
class BusinessDayController extends Notifier<DateTime> {
  Timer? _timer;

  @override
  DateTime build() {
    final reloj = BusinessClock.serverClock;
    reloj.addListener(check);
    ref.onDispose(() {
      reloj.removeListener(check);
      _timer?.cancel();
    });
    _schedule();
    return BusinessClock.today();
  }

  /// Revisa si cambió el día (p. ej. al volver del segundo plano o tras
  /// corregirse el reloj) y reprograma el temporizador de medianoche.
  void check() {
    final today = BusinessClock.today();
    if (today != state) state = today;
    _schedule();
  }

  void _schedule() {
    _timer?.cancel();
    final now = BusinessClock.now();
    // Los campos son de Bolivia: se resta en UTC para que un cambio de
    // horario de verano de la zona del teléfono no altere la espera.
    final ahora = DateTime.utc(
      now.year,
      now.month,
      now.day,
      now.hour,
      now.minute,
      now.second,
    );
    final midnight = DateTime.utc(now.year, now.month, now.day + 1);
    // Un segundo de margen para caer ya en el día nuevo.
    _timer = Timer(
      midnight.difference(ahora) + const Duration(seconds: 1),
      check,
    );
  }
}

final businessDayProvider = NotifierProvider<BusinessDayController, DateTime>(
  BusinessDayController.new,
);
