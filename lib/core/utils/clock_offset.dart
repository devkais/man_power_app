import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'business_clock.dart';

/// Diferencia mínima entre el desfase aplicado y el nuevo para que cambie el
/// estado (y con él se reprogramen los recordatorios).
const desfaseRelevante = Duration(minutes: 1);

/// `desfase = horaServidor − horaTelefono` aplicado por los consumidores que
/// programan cosas en el teléfono (recordatorios). Solo cambia cuando el
/// desfase se movió al menos [desfaseRelevante] respecto al aplicado: las
/// correcciones pequeñas no provocan reprogramaciones. Sin referencia vigente
/// conserva el último valor conocido.
class ClockOffsetController extends Notifier<Duration> {
  @override
  Duration build() {
    final reloj = BusinessClock.serverClock;
    void escuchar() => actualizar(reloj.offset);
    reloj.addListener(escuchar);
    ref.onDispose(() => reloj.removeListener(escuchar));
    return reloj.offset ?? Duration.zero;
  }

  void actualizar(Duration? nuevo) {
    if (nuevo == null) return;
    if ((nuevo - state).abs() >= desfaseRelevante) state = nuevo;
  }
}

final clockOffsetProvider = NotifierProvider<ClockOffsetController, Duration>(
  ClockOffsetController.new,
);
