import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/network_providers.dart';
import '../../../core/utils/business_day.dart';
import '../../asistencias/public/domain.dart' show RegistrosPeriodo;
import '../../auth/public/providers.dart';
import '../domain/contexto_marcacion.dart';
import '../domain/evaluacion_geocerca.dart';
import '../domain/resultado_marcacion.dart';
import '../domain/ubicacion_marcacion.dart';
import 'envio_marcacion_view_model.dart';
import 'marcacion_providers.dart';
import 'marcacion_state.dart';

/// La hoja Marcar: contexto, permiso y posición en vivo. Vive lo que la
/// hoja, así que al salir se apagan el GPS y sus temporizadores. El envío
/// sigue en [envioMarcacionViewModelProvider].
class MarcacionViewModel extends Notifier<MarcacionState> {
  /// Cuánto se espera la primera posición antes de avisar (se sigue buscando).
  static const esperaSenal = Duration(seconds: 20);

  /// Cuánto se espera a que mejore una primera posición dudosa antes de
  /// mostrarla y habilitar el botón.
  static const esperaPrecision = Duration(seconds: 4);

  StreamSubscription<UbicacionMarcacion>? _escucha;
  Timer? _espera;
  Timer? _afinado;

  /// La posición ya se puede mostrar aunque sea dudosa.
  bool _afinada = false;

  /// Consulta de permiso en curso; cambia para descartar las anteriores.
  int _consulta = 0;
  bool _consultando = false;
  EstadoUbicacion _estado = const UbicacionSinComprobar();
  UbicacionMarcacion? _posicion;
  bool _primerPlano = true;
  bool _integridadPreparada = false;
  bool _sinEmpleado = false;

  @override
  MarcacionState build() {
    ref.watch(sesionIdProvider);
    final tieneEmpleado = ref.watch(
      authViewModelProvider.select((s) => s.value?.tieneEmpleado),
    );
    _sinEmpleado = tieneEmpleado == false;
    _estado = const UbicacionSinComprobar();
    _integridadPreparada = false;
    ref.onDispose(_detener);
    // Sin empleado vinculado no hay nada que pedir.
    if (_sinEmpleado) {
      return const MarcacionState(sinEmpleado: true, cargando: false);
    }
    // Mientras no se sabe quién es, no se consulta nada.
    if (tieneEmpleado == null) return const MarcacionState();
    ref.listen(contextoMarcacionProvider, (_, _) => _revisar());
    ref.listen(envioMarcacionViewModelProvider, (_, _) => _publicar());
    // La última marca y el horario del contexto son «de hoy». En segundo plano
    // no se pide nada: al volver se renueva siempre.
    ref.listen(businessDayProvider, (_, _) {
      if (_primerPlano) ref.invalidate(contextoMarcacionProvider);
    });
    Future.microtask(() {
      if (!ref.mounted) return;
      ref.read(envioMarcacionViewModelProvider.notifier).olvidarSiVisto();
      _revisar();
    });
    return _componer();
  }

  /// Al cambiar la sesión, Riverpod conserva el valor anterior mientras carga
  /// el nuevo: sería el contexto de otra cuenta.
  ContextoMarcacion? get _contexto {
    final consulta = ref.read(contextoMarcacionProvider);
    return consulta.isReloading ? null : consulta.value;
  }

  MarcacionState _componer() {
    final consulta = ref.read(contextoMarcacionProvider);
    final contexto = _contexto;
    var ubicacion = _estado;
    final posicion = _posicion;
    if (posicion != null && contexto != null) {
      final evaluacion = posicion.defectos.isEmpty
          ? evaluarGeocercas(contexto.geocercas, posicion)
          : null;
      if (evaluacion == null) {
        ubicacion = const UbicacionSinSenal();
      } else {
        if (evaluacion.decision != DecisionGeocerca.advertir) _afinada = true;
        ubicacion = _afinada
            ? UbicacionLista(posicion, evaluacion)
            : const BuscandoUbicacion();
      }
    }
    final envio = ref.read(envioMarcacionViewModelProvider);
    return MarcacionState(
      contexto: contexto,
      errorContexto: consulta.isLoading ? null : consulta.error,
      cargando: consulta.isLoading && contexto == null,
      ubicacion: ubicacion,
      envio: envio,
    );
  }

  void _publicar() {
    if (!ref.mounted) return;
    state = _componer();
  }

  /// Enciende o apaga el GPS según lo que diga el contexto.
  void _revisar() {
    final contexto = _contexto;
    if (contexto != null) {
      if (contexto.habilitada && contexto.geocercas.isNotEmpty) {
        if (!_integridadPreparada) {
          _integridadPreparada = true;
          unawaited(ref.read(servicioIntegridadProvider).preparar());
        }
        // Lo que falta solo se revisa cuando el empleado hace algo.
        if (_estado is! UbicacionBloqueada && _estado is! PermisoPendiente) {
          unawaited(_encender());
        }
      } else {
        _detener();
        _estado = const UbicacionSinComprobar();
      }
    }
    _publicar();
  }

  /// Consulta el permiso, sin preguntar salvo [pedir], y enciende el GPS.
  Future<void> _encender({bool pedir = false}) async {
    if (!_primerPlano || _escucha != null || (_consultando && !pedir)) return;
    _consultando = true;
    final consulta = ++_consulta;
    final servicio = ref.read(servicioUbicacionProvider);
    final causa = pedir
        ? await servicio.pedirPermiso()
        : await servicio.estadoPermiso();
    // Se salió, se ocultó la app o cambió la sesión mientras tanto.
    if (!ref.mounted || consulta != _consulta) return;
    _consultando = false;
    switch (causa) {
      case null:
        _escuchar();
      case CausaUbicacion.permisoDenegado when !pedir:
        _estado = const PermisoPendiente();
      default:
        _estado = _segunCausa(causa);
    }
    _publicar();
  }

  static EstadoUbicacion _segunCausa(CausaUbicacion causa) =>
      causa == CausaUbicacion.sinPosicion
      ? const UbicacionSinSenal()
      : UbicacionBloqueada(causa);

  void _escuchar() {
    _estado = const BuscandoUbicacion();
    _espera = Timer(esperaSenal, () {
      if (_posicion != null) return;
      _estado = const UbicacionSinSenal();
      _publicar();
    });
    _escucha = ref
        .read(servicioUbicacionProvider)
        .observar()
        .listen(
          (posicion) {
            _espera?.cancel();
            _posicion = posicion;
            _afinado ??= Timer(esperaPrecision, () {
              _afinada = true;
              _publicar();
            });
            _publicar();
          },
          onError: (Object error) {
            _detener();
            _estado = error is UbicacionNoDisponible
                ? _segunCausa(error.causa)
                : const UbicacionSinSenal();
            _publicar();
          },
        );
  }

  void _detener() {
    _espera?.cancel();
    _espera = null;
    _afinado?.cancel();
    _afinado = null;
    _afinada = false;
    _consulta++;
    _consultando = false;
    unawaited(_escucha?.cancel());
    _escucha = null;
    _posicion = null;
  }

  /// Tras la explicación: muestra el diálogo del sistema si hace falta y
  /// enciende el GPS.
  Future<void> permitirUbicacion() {
    _detener();
    return _encender(pedir: true);
  }

  /// Vuelve a buscar la posición, sin preguntar nada.
  void reintentarUbicacion() {
    _detener();
    _estado = const UbicacionSinComprobar();
    _revisar();
  }

  Future<void> abrirAjustes(CausaUbicacion causa) =>
      ref.read(abrirAjustesUbicacionProvider)(causa);

  /// La app pasa a segundo plano: nada de GPS.
  void alOcultar() {
    if (_sinEmpleado) return;
    _primerPlano = false;
    _detener();
    _estado = const UbicacionSinComprobar();
    _publicar();
  }

  /// Vuelve al primer plano (quizá desde Ajustes, o tras caducar «solo esta
  /// vez»): contexto y permiso de nuevo, sin preguntar. Un resultado que ya se
  /// había visto se retira; uno que llegó mientras tanto se muestra ahora.
  void alVolver() {
    if (_sinEmpleado || _primerPlano) return;
    ref.read(envioMarcacionViewModelProvider.notifier).olvidarSiVisto();
    _primerPlano = true;
    ref.invalidate(contextoMarcacionProvider);
    _revisar();
  }

  void reintentar() => ref.invalidate(contextoMarcacionProvider);

  Future<void> marcar() async {
    final contexto = state.contexto;
    if (contexto == null || !state.puedeMarcar) return;
    await ref
        .read(envioMarcacionViewModelProvider.notifier)
        .marcar(contexto, _posicion);
  }

  Future<void> comprobar() =>
      ref.read(envioMarcacionViewModelProvider.notifier).comprobar();

  /// Tras un aviso o un error. Con todo en orden marca ya; si falta algo o la
  /// señal es dudosa, vuelve a la preparación, que lo explica antes de marcar.
  Future<void> volverAMarcar() async {
    final u = state.ubicacion;
    if (state.puedeMarcar &&
        u is UbicacionLista &&
        u.evaluacion.decision == DecisionGeocerca.permitir) {
      return marcar();
    }
    ref.read(envioMarcacionViewModelProvider.notifier).cerrarAviso();
  }

  /// La hoja pintó [envio], abierta del todo y sin estar cerrándose. Con la app
  /// oculta nadie lo vio.
  void alMostrarEnvio(EnvioMarcacion envio) {
    if (!_primerPlano) return;
    ref.read(envioMarcacionViewModelProvider.notifier).marcarVisto(envio);
  }

  void recargarRegistros() =>
      ref.read(envioMarcacionViewModelProvider.notifier).recargarRegistros();

  /// Igual que [alMostrarEnvio], con los registros del intento (`null` = se
  /// mostró un error).
  void alMostrarRegistros(RegistrosPeriodo? registros) {
    if (!_primerPlano) return;
    ref
        .read(envioMarcacionViewModelProvider.notifier)
        .alMostrarRegistros(registros);
  }

  /// El empleado confirmó que su marca no aparece en sus registros.
  Future<void> descartarIntento() =>
      ref.read(envioMarcacionViewModelProvider.notifier).descartarIntento();
}

final marcacionViewModelProvider =
    NotifierProvider.autoDispose<MarcacionViewModel, MarcacionState>(
      MarcacionViewModel.new,
    );
