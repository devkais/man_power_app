import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/network_providers.dart';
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
  /// El resultado actual ya se mostró: al volver a entrar no se repite.
  bool _visto = false;

  /// Lo que hace falta para poder descartar un intento sin confirmar (ver
  /// [PorConfirmar.puedeDescartar]).
  Timer? _espera;
  bool _esperaCumplida = false;
  bool _registrosVistos = false;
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
      case MarcacionNoRealizada(:final error):
        state = EnvioFallido(error);
        // Un fallo del teléfono o de la red no cambia nada en el servidor.
        final delTelefono = switch (error) {
          SinRespuestaConcluyente() ||
          BiometriaNoVerificada() ||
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
  /// y, si el servidor sigue sin aclararlo, se olvida el intento. No marca nada:
  /// hay que volver a pulsar «Marcar».
  Future<void> descartarIntento() async {
    if (state case PorConfirmar(puedeDescartar: true)) {
      await _comprobar(descartar: true);
    }
  }

  void alVerRegistros() {
    ref.read(refrescarAsistenciasProvider)();
    _registrosVistos = true;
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
          'No encontramos una marca nueva. Puedes volver a marcar.',
        );
        _actualizar();
      case MarcacionIncierta() when descartar:
        state = const SinEnviar('Ya puedes volver a marcar.');
        _actualizar();
      case MarcacionIncierta():
        _incierto = true;
        state = PorConfirmar(
          intento,
          aviso:
              'Todavía no podemos confirmarlo. Revisa tus registros: si tu '
              'marca no aparece, en un par de minutos podrás volver a marcar.',
          puedeDescartar: _puedeDescartar,
        );
      case ComprobacionFallida():
        state = PorConfirmar(
          intento,
          aviso:
              'No se pudo comprobar. Revisa tu conexión e inténtalo de nuevo.',
          puedeDescartar: _puedeDescartar,
        );
      case ComprobacionDescartada():
        state = const SinEnviar();
    }
  }

  /// La pantalla está mostrando el estado actual.
  void marcarVisto() => _visto = true;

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
