import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/business_day.dart';
import '../../asistencias/public/domain.dart';
import '../../asistencias/public/providers.dart';

/// Lo que necesita la tarjeta "Hoy" de Inicio, ya combinado: la jornada que
/// informa la API, las marcaciones crudas del día y la plantilla de tramos
/// mientras la API no calcula los de hoy.
@immutable
class JornadaHoyState {
  const JornadaHoyState({
    required this.hoy,
    required this.dia,
    required this.marcas,
    required this.plantilla,
    required this.huecos,
    required this.errorMarcaciones,
  });

  final DateTime hoy;

  /// `null` si la API todavía no registró la jornada de hoy.
  final DiaAsistencia? dia;

  /// Marcaciones crudas de hoy (la más reciente primero).
  final List<Marcacion> marcas;

  /// Tramos de referencia de días anteriores.
  final List<TramoJornada> plantilla;

  /// Minuto del día de cada marca esperada (`null` = sin marcar).
  final List<int?> huecos;

  /// No se pudieron leer las marcaciones y no hay tramos que mostrar.
  final bool errorMarcaciones;

  /// Tramos que calculó la API para hoy.
  List<TramoJornada> get tramos => dia?.tramos ?? const [];

  /// Tramos con los que se dibuja la jornada: los de hoy o la plantilla.
  List<TramoJornada> get referencia => tramos.isNotEmpty ? tramos : plantilla;

  int get requeridos => minutosRequeridos(
    exigibles: dia?.minutosExigibles ?? 0,
    tramos: referencia,
  );

  List<int?> get esperadas =>
      marcasEsperadas(referencia, entradaEsperada: dia?.entradaEsperada);

  EstadoJornadaHoy get estado => EstadoJornadaHoy.de(huecos);

  bool get hayMarcas => huecos.any((m) => m != null);
}

/// Combina las fuentes de la jornada de hoy. La View solo dibuja y recalcula
/// lo que depende del minuto actual.
class JornadaHoyViewModel extends Notifier<AsyncValue<JornadaHoyState>> {
  @override
  AsyncValue<JornadaHoyState> build() {
    final jornada = ref.watch(jornadaHoyProvider);
    final marcaciones = ref.watch(marcacionesHoyProvider);
    final plantilla =
        ref.watch(tramosReferenciaProvider).value ?? const <TramoJornada>[];
    final huecos = ref.watch(marcasHoyProvider) ?? const <int?>[];
    final hoy = ref.watch(businessDayProvider);
    return jornada.whenData(
      (dia) => JornadaHoyState(
        hoy: hoy,
        dia: dia,
        marcas: marcaciones.value?.data ?? const [],
        plantilla: plantilla,
        huecos: huecos,
        errorMarcaciones:
            marcaciones.hasError &&
            !marcaciones.hasValue &&
            (dia?.tramos.isEmpty ?? true),
      ),
    );
  }
}

final jornadaHoyViewModelProvider =
    NotifierProvider.autoDispose<
      JornadaHoyViewModel,
      AsyncValue<JornadaHoyState>
    >(JornadaHoyViewModel.new);
