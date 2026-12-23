import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/network_providers.dart';
import '../../../core/utils/business_day.dart';
import '../../asistencias/public/domain.dart'
    show PeriodoAsistencia, RegistrosPeriodo;
import '../../asistencias/public/providers.dart';
import '../domain/comprobar_marcacion.dart';
import '../domain/contexto_marcacion.dart';
import '../domain/intento_marcacion.dart';
import '../domain/registrar_marcacion.dart';
import '../domain/resultado_marcacion.dart';
import '../domain/ubicacion_marcacion.dart';
import 'marcacion_providers.dart';
import 'marcacion_state.dart';

/// El envío de una marca. Vive con la sesión, no con la pantalla: cerrar
/// «Marcar» no interrumpe un envío ni olvida un intento por confirmar, y
/// cerrar sesión lo borra todo.
class EnvioMarcacionViewModel extends Notifier<EnvioMarcacion> {
  /// El resultado actual ya se vio: al volver a entrar no se repite.
  bool _visto = false;

  /// Lo que hace falta para poder descartar un intento sin confirmar (ver
  /// [PorConfirmar.puedeDescartar]).
  Timer? _espera;
  bool _esperaCumplida = false;
  bool _registrosVistos = false;

  /// La **última** comprobación respondió, con el historial completo, y no lo
  /// aclaró. Una que falla o llega incompleta lo retira.
  bool _incierto = false;

  @override
  EnvioMarcacion build() {
    ref.watch(sesionIdProvider);
    ref.onDispose(() => _espera?.cancel());
    _visto = false;
    return const SinEnviar();
  }

  bool _vigente(int sesion) =>
      ref.mounted && ref.read(sesionIdProvider) == sesion;

  /// Se bloquea desde esta llamada, antes de cualquier espera.
  Future<void> marcar(
    ContextoMarcacion contexto,
    UbicacionMarcacion? posicion,
  ) async {
    if (!state.permiteMarcar) return;
    _visto = false;
    state = const Preparando();
    final sesion = ref.read(sesionIdProvider);
    final registro = ref.read(registroMarcacionProvider);
    registro.seguimiento.alCambiar = (fase) {
      if (_vigente(sesion) && state.enCurso) state = fase;
    };
    final desenlace = await registro.registrar(
      contexto: contexto,
      posicion: posicion,
    );
    if (!_vigente(sesion)) return;
    registro.seguimiento.alCambiar = null;
    switch (desenlace) {
      case MarcacionRegistrada(:final resultado):
        state = Registrada(resultado);
        _actualizar();
      case MarcacionPorConfirmar(:final intento):
        _esperarDescarte();
        state = PorConfirmar(intento);
        await comprobar();
      case MarcacionNoRealizada(error: BiometriaCancelada()):
        state = const SinEnviar();
      case MarcacionNoRealizada(:final error):
        state = EnvioFallido(error);
        // Un fallo del teléfono o de la red no cambia nada en el servidor.
        final delTelefono = switch (error) {
          SinRespuestaConcluyente() ||
          BiometriaNoVerificada() ||
          BiometriaNoDisponible() ||
          BiometriaOcupada() ||
          BiometriaBloqueada() ||
          FalloBiometria() ||
          UbicacionNoDisponible() ||
          IdentidadPerdida() ||
          FalloPreparacion() => true,
          _ => false,
        };
        if (!delTelefono) ref.invalidate(contextoMarcacionProvider);
      case MarcacionDescartada():
        state = const SinEnviar();
    }
  }

  /// Averigua si el envío sin respuesta llegó a guardarse.
  Future<void> comprobar() => _comprobar(descartar: false);

  /// Salida explícita de un intento que no se puede aclarar: el empleado
  /// confirmó que su marca no está en sus registros. Se comprueba una vez más
  /// y, solo si el servidor responde con el historial completo y sigue sin
  /// aclararlo, se olvida el intento. No marca nada: hay que volver a pulsar
  /// «Marcar».
  Future<void> descartarIntento() async {
    if (state case PorConfirmar(puedeDescartar: true)) {
      await _comprobar(descartar: true);
    }
  }

  PeriodoAsistencia? get _periodo =>
      _periodoDelIntento(state, ref.read(businessDayProvider));

  /// El empleado va a mirar sus registros: se piden de nuevo al servidor.
  void recargarRegistros() {
    if (_periodo case final periodo?) {
      ref.invalidate(registrosPeriodoProvider(periodo));
    }
  }

  /// La hoja muestra ahora los registros del intento ([mostrados]) o, con
  /// `null`, un error. Solo un historial completo y de ese periodo cuenta como
  /// visto; uno que después falla deja de contar.
  void alMostrarRegistros(RegistrosPeriodo? mostrados) {
    final vistos =
        mostrados != null &&
        mostrados.completo &&
        mostrados.periodo == _periodo;
    if (vistos == _registrosVistos) return;
    _registrosVistos = vistos;
    _revisarDescarte();
  }

  void _esperarDescarte() {
    _espera?.cancel();
    _esperaCumplida = false;
    _registrosVistos = false;
    _incierto = false;
    _espera = Timer(PorConfirmar.esperaDescarte, () {
      _esperaCumplida = true;
      _revisarDescarte();
    });
  }

  bool get _puedeDescartar => _incierto && _registrosVistos && _esperaCumplida;

  void _revisarDescarte() {
    if (state case PorConfirmar(:final intento, :final aviso)) {
      state = PorConfirmar(
        intento,
        aviso: aviso,
        puedeDescartar: _puedeDescartar,
      );
    }
  }

  Future<void> _comprobar({required bool descartar}) async {
    final actual = state;
    if (actual is! PorConfirmar) return;
    final IntentoMarcacion intento = actual.intento;
    _visto = false;
    state = Comprobando(intento);
    final sesion = ref.read(sesionIdProvider);
    final comprobacion = await ref.read(comprobarMarcacionProvider)(intento);
    if (!_vigente(sesion)) return;
    switch (comprobacion) {
      case MarcacionRecuperada(:final marca):
        state = Registrada.recuperada(marca);
        _actualizar();
      case MarcacionSinRegistro():
        state = const SinEnviar(
          'Tu marca no se registró. Puedes volver a marcar.',
        );
        _actualizar();
      case MarcacionIncierta() when descartar:
        state = const SinEnviar('Ya puedes volver a marcar.');
        _actualizar();
      case MarcacionIncierta():
        _incierto = true;
        state = PorConfirmar(
          intento,
          aviso: 'No pudimos confirmarla. Revisa tus registros.',
          puedeDescartar: _puedeDescartar,
        );
      case HistorialIncompleto():
        _incierto = false;
        state = PorConfirmar(
          intento,
          aviso: 'Faltan registros. Vuelve a comprobar.',
        );
      case ComprobacionFallida():
        _incierto = false;
        state = PorConfirmar(
          intento,
          aviso: 'No pudimos comprobarla. Revisa tu conexión.',
        );
      case ComprobacionDescartada():
        state = const SinEnviar();
    }
  }

  /// La hoja pintó [mostrado] a la vista del empleado.
  void marcarVisto(EnvioMarcacion mostrado) {
    if (identical(mostrado, state) && state.esDesenlace) _visto = true;
  }

  /// El empleado pasa del aviso a preparar otra marca.
  void cerrarAviso() {
    if (state is EnvioFallido || state is SinEnviar) state = const SinEnviar();
  }

  /// Al entrar de nuevo o al volver a la app: un resultado ya mostrado no se
  /// vuelve a anunciar («Marca registrada» de la mañana no puede parecer la de
  /// la tarde). Lo pendiente de confirmar nunca se olvida.
  void olvidarSiVisto() {
    if (!_visto) return;
    _visto = false;
    if (state.esDesenlace) state = const SinEnviar();
  }

  void _actualizar() {
    ref.invalidate(contextoMarcacionProvider);
    ref.read(refrescarAsistenciasProvider)();
  }
}

final envioMarcacionViewModelProvider =
    NotifierProvider<EnvioMarcacionViewModel, EnvioMarcacion>(
      EnvioMarcacionViewModel.new,
    );

/// Hay una marca enviada que no se sabe si llegó: conviene avisar antes de
/// terminar la sesión.
final marcaPorConfirmarProvider = Provider<bool>(
  (ref) =>
      ref.watch(envioMarcacionViewModelProvider.select((e) => e.sinResolver)),
);

/// Los días del intento por confirmar; `null` si no hay ninguno.
PeriodoAsistencia? _periodoDelIntento(EnvioMarcacion envio, DateTime hoy) =>
    switch (envio) {
      PorConfirmar(:final intento) || Comprobando(:final intento) =>
        ComprobarMarcacion.periodoDe(intento, hoy: hoy),
      _ => null,
    };

/// Registros de esos días, para enseñarlos en la hoja.
final registrosIntentoProvider =
    Provider.autoDispose<AsyncValue<RegistrosPeriodo>?>((ref) {
      final periodo = _periodoDelIntento(
        ref.watch(envioMarcacionViewModelProvider),
        ref.watch(businessDayProvider),
      );
      return periodo == null
          ? null
          : ref.watch(registrosPeriodoProvider(periodo));
    });
