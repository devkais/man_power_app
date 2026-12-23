import 'dart:async';
import 'dart:ui' show AppLifecycleState;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/network_providers.dart';
import '../../../core/platform/device_providers.dart';
import '../../../core/storage/preferences.dart';
import '../../../core/utils/momento_telefono.dart';
import '../data/local_acceso_biometrico_repository.dart';
import '../data/verificador_equipo.dart';
import '../domain/acceso_biometrico.dart';
import 'acceso_biometrico_state.dart';

final verificadorAccesoProvider = Provider<VerificadorAcceso>(
  (ref) => VerificadorEquipo(ref.watch(localBiometricsProvider)),
);

final accesoBiometricoRepositoryProvider = Provider<AccesoBiometricoRepository>(
  (ref) => LocalAccesoBiometricoRepository(
    ref.watch(sharedPreferencesProvider),
    ref.watch(installationStorageProvider),
  ),
);

/// Los relojes del teléfono, para medir el tiempo en segundo plano.
final relojAccesoProvider = Provider<MomentoTelefono Function()>(
  (ref) => MomentoTelefono.actual,
);

final tipoBiometriaProvider = FutureProvider.autoDispose<TipoBiometria>(
  (ref) => ref.watch(verificadorAccesoProvider).tipo(),
);

/// El bloqueo local de la app con huella o rostro. **No es otro gestor de
/// sesiones**: no toca el token ni llama al servidor. `AuthViewModel` le
/// pregunta antes de restaurar y le avisa quién entró o salió; aquí nunca se
/// lee `authViewModelProvider`.
///
/// Toda verificación recuerda la sesión en la que empezó (`sesionId`): el
/// resultado de otra se descarta.
class AccesoBiometricoViewModel extends Notifier<AccesoBiometricoState> {
  AccesoBiometricoRepository get _repo =>
      ref.read(accesoBiometricoRepositoryProvider);
  VerificadorAcceso get _verificador => ref.read(verificadorAccesoProvider);

  int get _sesion => ref.read(sessionTokenProvider.notifier).serie;
  bool get _haySesion => ref.read(sessionTokenProvider) != null;

  /// Cambia al bloquear y al entrar o salir una cuenta: una verificación
  /// anterior ya no decide nada.
  int _episodio = 0;

  /// La cuenta que está dentro.
  int? _usuarioId;

  /// La restauración de la sesión, esperando el desbloqueo.
  Completer<bool>? _arranque;

  /// Desde cuándo está en segundo plano.
  MomentoTelefono? _salida;

  /// El diálogo se abre solo una vez por bloqueo.
  bool _abrirDialogo = false;

  /// Bloqueada a mano: abrir el diálogo enseguida la desbloquearía sola con
  /// Face ID. Se espera a que la persona vuelva a la app.
  bool _bloqueoManual = false;

  /// El último desbloqueo falló porque el celular ya no tiene biometría.
  bool _sinBiometria = false;

  /// Se cerró la sesión y falta borrar la preferencia ([olvidar]).
  bool _porOlvidar = false;

  bool _ofrecer = false;
  bool _cambiando = false;

  @override
  AccesoBiometricoState build() => _repo.asociacion == null
      ? const AccesoDesactivado()
      : const AccesoBloqueado(comprobando: true);

  /// Cuenta del desbloqueo, para dibujar su mascota.
  int? get usuarioAsociado => _repo.asociacion?.usuarioId;

  // ── Sesión (lo llama `AuthViewModel`) ───────────────────────────────────

  /// Lo guardado es de otra instalación: no se restaura (ver
  /// [AccesoBiometricoRepository.esDeOtraInstalacion]).
  Future<bool> esDeOtraInstalacion() => _repo.esDeOtraInstalacion();

  /// Antes de establecer la sesión guardada. Espera el desbloqueo si hace falta;
  /// `false`: no hay sesión que restaurar o se prefirió la contraseña.
  Future<bool> autorizarRestauracion() async {
    // Las preferencias pudieron verse vacías al arrancar (iOS, antes del primer
    // desbloqueo del teléfono).
    if (state is AccesoDesactivado && _repo.asociacion != null) {
      state = const AccesoBloqueado(comprobando: true);
    }
    if (!state.bloquea) return true;
    if (state case AccesoBloqueado(comprobando: true)) {
      bool haySesion;
      try {
        haySesion = await ref
            .read(sessionTokenProvider.notifier)
            .haySesionGuardada();
      } on Object {
        // No se sabe: se desbloquea igual y la restauración dará su error.
        haySesion = true;
      }
      if (!haySesion || !ref.mounted) return false;
      _abrirDialogo = true;
      state = const AccesoBloqueado();
    }
    return (_arranque ??= Completer<bool>()).future;
  }

  /// La sesión guardada era de [usuarioId].
  void alRestaurar(int usuarioId) {
    _usuarioId = usuarioId;
    final asociacion = _repo.asociacion;
    if (asociacion != null && asociacion.usuarioId != usuarioId) {
      unawaited(_quitar());
    }
  }

  /// [usuarioId] entró con su contraseña: ya se identificó.
  void alIngresar(int usuarioId) {
    _episodio++;
    _usuarioId = usuarioId;
    _soltarArranque(false);
    final asociacion = _repo.asociacion;
    // Sin biometría en el celular, el acceso solo dejaría a la persona fuera.
    if (asociacion?.usuarioId == usuarioId && !_sinBiometria && !_porOlvidar) {
      state = const AccesoDesbloqueado();
      unawaited(_comprobarInstalacion());
    } else {
      if (asociacion != null) unawaited(_quitar());
      state = const AccesoDesactivado();
    }
    _sinBiometria = false;
    _porOlvidar = false;
    _ofrecer = !state.activo && !_repo.ofertaRechazada(usuarioId);
  }

  /// Cierre de sesión definitivo: el acceso termina con ella. Lo guardado se
  /// borra después, con [olvidar].
  void alCerrarSesion() {
    _episodio++;
    _usuarioId = null;
    _ofrecer = false;
    _sinBiometria = false;
    _porOlvidar = true;
    state = const AccesoDesactivado();
    _soltarArranque(false);
  }

  /// La sesión cerrada ya no puede restaurarse: recién entonces se borra la
  /// preferencia. Si se borrara antes y la app terminara a medias, al abrirla
  /// se entraría sin verificar. No toca la de quien haya entrado después.
  Future<void> olvidar() async {
    if (!_porOlvidar) return;
    _porOlvidar = false;
    await _quitar();
  }

  /// «Usar contraseña» al abrir la app: la restauración se abandona. `false`
  /// si no había ninguna esperando.
  bool abandonarArranque() {
    _episodio++;
    if (state is AccesoVerificando) state = const AccesoBloqueado();
    return _soltarArranque(false);
  }

  bool _soltarArranque(bool autorizado) {
    final espera = _arranque;
    _arranque = null;
    espera?.complete(autorizado);
    return espera != null;
  }

  /// Si el borrado falla, la preferencia que queda es de una cuenta sin token
  /// guardado: al entrar otra vez se corrige.
  Future<void> _quitar() async {
    state = const AccesoDesactivado();
    try {
      await _repo.desactivar();
    } on Object {
      // Ver arriba.
    }
  }

  Future<void> _comprobarInstalacion() async {
    final episodio = _episodio;
    if (!await _repo.esDeOtraInstalacion()) return;
    if (ref.mounted && episodio == _episodio) await _quitar();
  }

  // ── Bloquear y desbloquear ──────────────────────────────────────────────

  /// Cada cambio del ciclo de vida de la app. Perder el foco (`inactive`: un
  /// diálogo del sistema, el centro de control) tapa el contenido pero no
  /// bloquea ni pide nada.
  void alCambiarCiclo(AppLifecycleState estado) {
    switch (estado) {
      case AppLifecycleState.inactive:
        // También se pasa por aquí al volver: se decide antes de dibujar.
        if (_salida != null) {
          _bloquearSiVencio();
        } else if (!_verificador.enCurso) {
          _tapar();
        }
      case AppLifecycleState.hidden || AppLifecycleState.paused:
        _salida ??= ref.read(relojAccesoProvider)();
        _tapar();
      case AppLifecycleState.resumed:
        if (_salida != null) {
          _bloquearSiVencio();
          _salida = null;
          if (_bloqueoManual) _abrirDialogo = true;
          _bloqueoManual = false;
        }
        if (state is AccesoDesbloqueado) state = const AccesoDesbloqueado();
      case AppLifecycleState.detached:
        break;
    }
  }

  void _tapar() {
    if (state is AccesoDesbloqueado) {
      state = const AccesoDesbloqueado(oculto: true);
    }
  }

  void _bloquearSiVencio() {
    if (state is! AccesoDesbloqueado) return;
    if (!requiereDesbloqueo(_salida!, ref.read(relojAccesoProvider)())) return;
    _episodio++;
    _abrirDialogo = true;
    state = const AccesoBloqueado();
  }

  /// «Bloquear KAIS»: conserva la sesión, los formularios y los recordatorios.
  void bloquear() {
    if (state is! AccesoDesbloqueado) return;
    _episodio++;
    _abrirDialogo = false;
    _bloqueoManual = true;
    state = const AccesoBloqueado();
  }

  /// La pantalla de desbloqueo está a la vista. Abre el diálogo una sola vez
  /// por bloqueo; después queda el botón.
  Future<void> desbloquearAlAbrir() async {
    if (_abrirDialogo) await desbloquear();
  }

  Future<void> desbloquear() async {
    final listo = switch (state) {
      AccesoBloqueado(:final comprobando) => !comprobando,
      AccesoConError() => true,
      _ => false,
    };
    if (!listo) return;
    _abrirDialogo = false;
    _bloqueoManual = false;
    final episodio = _episodio;
    final sesion = _sesion;
    state = const AccesoVerificando();
    final resultado = await _verificador.verificar(
      'Confirma tu identidad para entrar a KAIS',
    );
    if (!ref.mounted || episodio != _episodio) return;
    // La sesión terminó mientras tanto: no hay nada que abrir.
    if (sesion != _sesion) {
      state = const AccesoBloqueado();
      return;
    }
    _sinBiometria = resultado == ResultadoVerificacion.noDisponible;
    if (resultado == ResultadoVerificacion.verificada) {
      state = AccesoDesbloqueado(oculto: _salida != null);
      _soltarArranque(true);
      return;
    }
    final mensaje = resultado.mensaje;
    state = mensaje == null ? const AccesoBloqueado() : AccesoConError(mensaje);
  }

  // ── Activar y desactivar ────────────────────────────────────────────────

  Future<CambioAcceso> activar() => _cambiar(
    aplicar: (usuarioId) async {
      await _repo.activar(usuarioId);
      return const AccesoDesbloqueado();
    },
  );

  /// La sesión sigue abierta.
  Future<CambioAcceso> desactivar() => _cambiar(
    sinBiometria: 'Cierra sesión y entra con tu contraseña.',
    aplicar: (_) async {
      await _repo.desactivar();
      return const AccesoDesactivado();
    },
  );

  Future<CambioAcceso> _cambiar({
    required Future<AccesoBiometricoState> Function(int usuarioId) aplicar,
    String? sinBiometria,
  }) async {
    final usuarioId = _usuarioId;
    if (_cambiando || usuarioId == null || !_haySesion || state.bloquea) {
      return const CambioAcceso.sinCambios();
    }
    _cambiando = true;
    final sesion = _sesion;
    final episodio = _episodio;
    bool vigente() =>
        ref.mounted &&
        episodio == _episodio &&
        sesion == _sesion &&
        _haySesion &&
        usuarioId == _usuarioId;
    try {
      final resultado = await _verificador.verificar(
        'Confirma tu identidad para cambiar el acceso',
      );
      if (!vigente()) return const CambioAcceso.sinCambios();
      if (resultado != ResultadoVerificacion.verificada) {
        return CambioAcceso.sinCambios(
          resultado == ResultadoVerificacion.noDisponible
              ? sinBiometria ?? resultado.mensaje
              : resultado.mensaje,
        );
      }
      final nuevo = await aplicar(usuarioId);
      if (!vigente()) {
        // La sesión cambió mientras se guardaba: nadie hereda la preferencia.
        if (ref.mounted && !state.activo && _repo.asociacion != null) {
          await _repo.desactivar();
        }
        return const CambioAcceso.sinCambios();
      }
      _ofrecer = false;
      state = nuevo is AccesoDesbloqueado && _salida != null
          ? const AccesoDesbloqueado(oculto: true)
          : nuevo;
      return const CambioAcceso.realizado();
    } on Object {
      return const CambioAcceso.sinCambios(
        'No se pudo guardar el cambio. Inténtalo de nuevo.',
      );
    } finally {
      _cambiando = false;
    }
  }

  // ── Oferta tras entrar con contraseña ───────────────────────────────────

  /// `true` una sola vez por ingreso, si el celular tiene huella o rostro y la
  /// persona no dijo antes «Ahora no».
  Future<bool> tomarOferta() async {
    if (!_ofrecer) return false;
    _ofrecer = false;
    final sesion = _sesion;
    final tipo = await _verificador.tipo();
    return ref.mounted &&
        sesion == _sesion &&
        !state.activo &&
        tipo != TipoBiometria.ninguna;
  }

  Future<void> rechazarOferta() async {
    if (_usuarioId case final usuarioId?) await _repo.rechazarOferta(usuarioId);
  }
}

final accesoBiometricoProvider =
    NotifierProvider<AccesoBiometricoViewModel, AccesoBiometricoState>(
      AccesoBiometricoViewModel.new,
    );
