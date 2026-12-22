import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/business_day.dart';
import '../../asistencias/public/domain.dart';
import '../../asistencias/public/providers.dart';

/// Lo que necesita la tarjeta "Hoy" de Inicio, ya combinado: la jornada que
/// informa la API, su interpretación en vivo (tramos oficiales o estimación)
/// y la plantilla de tramos mientras la API no calcula los de hoy.
@immutable
class JornadaHoyState {
  const JornadaHoyState({
    required this.hoy,
    required this.dia,
    required this.plantilla,
    required this.vivo,
    required this.errorMarcaciones,
  });

  final DateTime hoy;

  /// `null` si la API todavía no registró la jornada de hoy.
  final DiaAsistencia? dia;

  /// Tramos de referencia de días anteriores.
  final List<TramoJornada> plantilla;

  /// Interpretación de la jornada de hoy; `null` mientras no hay datos.
  final JornadaEnVivo? vivo;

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

  /// Minuto del día de cada marca esperada (`null` = sin marcar).
  List<int?> get huecos => vivo?.marcas ?? const [];

  /// Marcas usadas en la estimación (de la más antigua a la más reciente);
  /// las pendientes y rechazadas no figuran.
  List<Marcacion> get marcas => vivo?.registros ?? const [];

  /// `null` si todavía no se sabe (cargando o sin información suficiente).
  EstadoJornadaHoy? get estado => vivo?.estado;

  bool get hayMarcas => vivo?.hayMarcas ?? false;
}

/// Combina las fuentes de la jornada de hoy. La View solo dibuja y recalcula
/// lo que depende del minuto actual.
class JornadaHoyViewModel extends Notifier<AsyncValue<JornadaHoyState>> {
  @override
  AsyncValue<JornadaHoyState> build() {
    final jornada = ref.watch(jornadaHoyProvider);
    final registros = ref.watch(registrosHoyProvider);
    final plantilla =
        ref.watch(tramosReferenciaProvider).value ?? const <TramoJornada>[];
    final vivo = ref.watch(jornadaEnVivoProvider);
    final hoy = ref.watch(businessDayProvider);
    return jornada.whenData(
      (dia) => JornadaHoyState(
        hoy: hoy,
        dia: dia,
        plantilla: plantilla,
        vivo: vivo,
        errorMarcaciones:
            registros.hasError &&
            !registros.hasValue &&
            !JornadaEnVivo.tieneTramosOficiales(dia),
      ),
    );
  }
}

final jornadaHoyViewModelProvider =
    NotifierProvider.autoDispose<
      JornadaHoyViewModel,
      AsyncValue<JornadaHoyState>
    >(JornadaHoyViewModel.new);
