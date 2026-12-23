import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/network_providers.dart';
import '../../../core/platform/device_providers.dart';
import '../../../core/utils/business_clock.dart';
import '../../../core/utils/server_clock.dart';
import '../../asistencias/public/domain.dart'
    show PeriodoAsistencia, RegistrosPeriodo;
import '../../asistencias/public/providers.dart';
import '../../auth/public/providers.dart';
import '../data/api_marcacion_repository.dart';
import '../data/biometria_equipo.dart';
import '../data/seguridad_equipo.dart';
import '../data/ubicacion_equipo.dart';
import '../domain/comprobar_marcacion.dart';
import '../domain/contexto_marcacion.dart';
import '../domain/desafio_marcacion.dart';
import '../domain/intento_marcacion.dart';
import '../domain/marcacion_repository.dart';
import '../domain/registrar_marcacion.dart';
import '../domain/resultado_marcacion.dart';
import '../domain/servicios_marcacion.dart';
import '../domain/ubicacion_marcacion.dart';
import 'marcacion_state.dart';

final marcacionRepositoryProvider = Provider<MarcacionRepository>(
  (ref) => ApiMarcacionRepository(
    api: ref.watch(apiClientProvider),
    // La hora del contexto es la referencia más precisa de la app.
    alRecibirHoraServidor:
        (serverUtc, {required latency, required wallLatency}) =>
            BusinessClock.serverClock.acceptSample(
              serverUtc: serverUtc,
              latency: latency,
              wallLatency: wallLatency,
              source: ServerTimeSource.context,
            ),
  ),
);

/// La implementación nativa: además del contrato sabe abrir Ajustes.
final _ubicacionEquipoProvider = Provider<UbicacionEquipo>(
  (ref) => UbicacionEquipo(),
);

final servicioUbicacionProvider = Provider<ServicioUbicacion>(
  (ref) => ref.watch(_ubicacionEquipoProvider),
);

/// Abre los ajustes del sistema que resuelven la causa indicada.
final abrirAjustesUbicacionProvider =
    Provider<Future<bool> Function(CausaUbicacion)>(
      (ref) => ref.watch(_ubicacionEquipoProvider).abrirAjustes,
    );

final servicioBiometriaProvider = Provider<ServicioBiometria>(
  (ref) => BiometriaEquipo(ref.watch(localBiometricsProvider)),
);

final servicioFirmaProvider = Provider<ServicioFirma>(
  (ref) => SeguridadEquipo(
    storage: ref.watch(installationStorageProvider),
    channel: ref.watch(deviceChannelProvider),
  ),
);

final relojMarcacionProvider = Provider<RelojMarcacion>(
  (ref) => const RelojDeNegocio(),
);

/// `GET /movil/marcacion/contexto` de la sesión vigente.
final contextoMarcacionProvider = FutureProvider.autoDispose<ContextoMarcacion>(
  (ref) {
    ref.watch(sesionIdProvider);
    // Sesión recién cerrada con la pantalla todavía abierta: no se pide nada.
    final hayUsuario = ref.watch(
      authViewModelProvider.select((s) => s.value != null),
    );
    if (!hayUsuario) return Completer<ContextoMarcacion>().future;
    return ref.watch(marcacionRepositoryProvider).obtenerContexto();
  },
);

/// Identidad de la sesión lógica (no el token, que se renueva). Se toma del
/// controlador para poder leerla aunque el provider que la pidió ya no exista.
SesionActual _sesionActual(Ref ref) {
  final sesiones = ref.watch(sessionTokenProvider.notifier);
  return () => sesiones.serie;
}

/// Avisa por dónde va el envío en curso.
class SeguimientoEnvio {
  void Function(EnvioMarcacion fase)? alCambiar;
}

/// El caso de uso de registro, con su seguimiento para la pantalla.
class RegistroMarcacion {
  const RegistroMarcacion(this.registrar, this.seguimiento);
  final RegistrarMarcacion registrar;
  final SeguimientoEnvio seguimiento;
}

class _BiometriaSeguida implements ServicioBiometria {
  _BiometriaSeguida(this._biometria, this._seguimiento);
  final ServicioBiometria _biometria;
  final SeguimientoEnvio _seguimiento;

  @override
  Future<ResultadoBiometria> verificar() async {
    _seguimiento.alCambiar?.call(const VerificandoBiometria());
    try {
      return await _biometria.verificar();
    } finally {
      _seguimiento.alCambiar?.call(const Preparando());
    }
  }
}

class _RepositorioSeguido implements MarcacionRepository {
  _RepositorioSeguido(this._repositorio, this._seguimiento);
  final MarcacionRepository _repositorio;
  final SeguimientoEnvio _seguimiento;

  @override
  Future<ContextoMarcacion> obtenerContexto() => _repositorio.obtenerContexto();

  @override
  Future<DesafioMarcacion> solicitarDesafio() {
    // También en el segundo intento, tras un desafío vencido.
    _seguimiento.alCambiar?.call(const Preparando());
    return _repositorio.solicitarDesafio();
  }

  @override
  Future<ResultadoMarcacion> registrar(SolicitudMarcacion solicitud) {
    _seguimiento.alCambiar?.call(const Enviando());
    return _repositorio.registrar(solicitud);
  }
}

/// Una marca ya autorizada sigue con KAIS bloqueada, pero no enciende el GPS:
/// sin una posición reciente termina, y se ve al desbloquear.
class _UbicacionConPermisoDeUso implements ServicioUbicacion {
  _UbicacionConPermisoDeUso(this._ubicacion, this._bloqueada);
  final ServicioUbicacion _ubicacion;
  final bool Function() _bloqueada;

  @override
  Future<CausaUbicacion?> estadoPermiso() => _ubicacion.estadoPermiso();

  @override
  Future<CausaUbicacion?> pedirPermiso() => _ubicacion.pedirPermiso();

  @override
  Stream<UbicacionMarcacion> observar() => _ubicacion.observar();

  @override
  Future<UbicacionMarcacion> obtenerPosicion() async {
    if (_bloqueada()) {
      throw const UbicacionNoDisponible(CausaUbicacion.sinPosicion);
    }
    return _ubicacion.obtenerPosicion();
  }
}

/// Uno por sesión: su bloqueo de doble envío no pasa a otra cuenta.
final registroMarcacionProvider = Provider<RegistroMarcacion>((ref) {
  ref.watch(sesionIdProvider);
  final seguimiento = SeguimientoEnvio();
  return RegistroMarcacion(
    RegistrarMarcacion(
      repositorio: _RepositorioSeguido(
        ref.watch(marcacionRepositoryProvider),
        seguimiento,
      ),
      firma: ref.watch(servicioFirmaProvider),
      biometria: _BiometriaSeguida(
        ref.watch(servicioBiometriaProvider),
        seguimiento,
      ),
      ubicacion: _UbicacionConPermisoDeUso(
        ref.watch(servicioUbicacionProvider),
        () => ref.read(appBloqueadaProvider),
      ),
      reloj: ref.watch(relojMarcacionProvider),
      sesionActual: _sesionActual(ref),
      renovacionEnCurso: ref.watch(esperarRenovacionProvider),
    ),
    seguimiento,
  );
});

final comprobarMarcacionProvider = Provider<ComprobarMarcacion>((ref) {
  ref.watch(sesionIdProvider);
  return ComprobarMarcacion(
    repositorio: ref.watch(marcacionRepositoryProvider),
    // Siempre del servidor: los registros en caché no tendrían la marca.
    consultarRegistros: (PeriodoAsistencia periodo) async {
      ref.invalidate(registrosPeriodoProvider(periodo));
      final consulta = ref.listen<Future<RegistrosPeriodo>>(
        registrosPeriodoProvider(periodo).future,
        (_, _) {},
      );
      try {
        return await consulta.read();
      } finally {
        consulta.close();
      }
    },
    sesionActual: _sesionActual(ref),
  );
});
