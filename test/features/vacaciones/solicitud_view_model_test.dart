import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:man_power_app/app/bootstrap.dart';
import 'package:man_power_app/core/config/app_config.dart';
import 'package:man_power_app/core/network/api_exception.dart';
import 'package:man_power_app/core/utils/business_clock.dart';
import 'package:man_power_app/features/auth/domain/usuario.dart';
import 'package:man_power_app/features/auth/presentation/auth_view_model.dart';
import 'package:man_power_app/features/vacaciones/domain/borrador_solicitud.dart';
import 'package:man_power_app/features/vacaciones/domain/vacaciones.dart';
import 'package:man_power_app/features/vacaciones/domain/vacaciones_repository.dart';
import 'package:man_power_app/features/vacaciones/presentation/solicitud_vacaciones_view_model.dart';
import 'package:man_power_app/features/vacaciones/presentation/vacaciones_providers.dart';
import 'package:man_power_app/features/vacaciones/presentation/vacaciones_view_model.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Repositorio con cuenta y sin historial cuyas escrituras controla la prueba.
class _Repo implements VacacionesRepository {
  int escrituras = 0;
  Completer<SolicitudVacaciones> respuesta = Completer();

  @override
  Future<CuentaVacaciones?> obtenerCuenta() async => const CuentaVacaciones(
    cuentaId: 1,
    empleadoId: 1042,
    empleadoNombre: 'Mariana García',
    saldo: 10,
    saldoNegativo: false,
    deudaAnticipada: 0,
    totalAdquirido: 15,
    totalAjustes: 0,
  );

  @override
  Future<List<SolicitudVacaciones>> obtenerSolicitudes() async => const [];

  @override
  Future<SolicitudVacaciones> solicitarVacaciones({
    required List<DiaSolicitud> dias,
    String? motivo,
  }) {
    escrituras++;
    return respuesta.future;
  }

  @override
  Future<SolicitudVacaciones> editarSolicitud(
    int id, {
    required List<DiaSolicitud> dias,
    String? motivo,
  }) => throw UnimplementedError();

  @override
  Future<SolicitudVacaciones> anularSolicitud(
    int id, {
    required String motivo,
  }) => throw UnimplementedError();

  @override
  Future<SolicitudVacaciones> reprogramarSolicitud(
    int id, {
    required List<DiaSolicitud> dias,
    required String motivo,
  }) => throw UnimplementedError();
}

class _AuthFijo extends AuthViewModel {
  _AuthFijo(this.usuario);
  final Usuario usuario;

  @override
  Future<Usuario?> build() async => usuario;
}

Usuario _usuario(List<PermisoVacaciones> permisos) => Usuario.fromJson({
  'id': 3,
  'nombre': 'Mariana',
  'apellido': 'García',
  'username': 'mgarcia',
  'rol': 'USUARIO',
  'estado': 'activo',
  'empleadoId': 1042,
  'roles': const <Object>[],
  'permisos': [for (final p in permisos) p.clave],
});

const _nueva = (modo: ModoSolicitud.nueva, original: null);

Future<ProviderContainer> _contenedor(
  _Repo repo, {
  List<PermisoVacaciones> permisos = PermisoVacaciones.values,
}) async {
  BusinessClock.nowUtc = () => DateTime.utc(2026, 12, 8, 15);
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final usuario = _usuario(permisos);
  final container = ProviderContainer(
    retry: (_, _) => null,
    overrides: [
      ...appOverrides(
        prefs: prefs,
        config: const AppConfig(apiBaseUrl: 'https://test.local/api'),
      ),
      vacacionesRepositoryProvider.overrideWithValue(repo),
      authViewModelProvider.overrideWith(() => _AuthFijo(usuario)),
      usuarioActualProvider.overrideWithValue(usuario),
    ],
  );
  addTearDown(container.dispose);
  // Mantiene vivos el formulario y el contexto, como la hoja abierta.
  container.listen(solicitudVacacionesViewModelProvider(_nueva), (_, _) {});
  container.listen(contextoSolicitudProvider(_nueva), (_, _) {});
  await container.read(vacacionesViewModelProvider.future);
  return container;
}

void main() {
  test('un doble toque envía una sola vez', () async {
    final repo = _Repo();
    final container = await _contenedor(repo);
    final vm = container.read(
      solicitudVacacionesViewModelProvider(_nueva).notifier,
    );

    final primero = vm.enviar('');
    final segundo = vm.enviar('');
    expect(
      container.read(solicitudVacacionesViewModelProvider(_nueva)).envio,
      isA<Enviando>(),
    );
    repo.respuesta.completeError(
      const ApiException('Fechas solapadas', statusCode: 409),
    );
    await Future.wait([primero, segundo]);
    expect(repo.escrituras, 1);
  });

  test('el rechazo del servidor permite corregir y reenviar', () async {
    final repo = _Repo();
    final container = await _contenedor(repo);
    final provider = solicitudVacacionesViewModelProvider(_nueva);
    final vm = container.read(provider.notifier);

    final envio = vm.enviar('');
    repo.respuesta.completeError(
      const ApiException('Fechas solapadas', statusCode: 409),
    );
    await envio;
    final rechazo = container.read(provider).envio;
    expect(rechazo, isA<EnvioRechazado>());
    expect((rechazo as EnvioRechazado).mensaje, 'Fechas solapadas');

    // Cambiar el borrador descarta el rechazo.
    vm.elegirJornada(JornadaVacacion.manana);
    expect(container.read(provider).envio, isA<SinEnviar>());

    repo.respuesta = Completer();
    final reenvio = vm.enviar('');
    await Future<void>.delayed(Duration.zero);
    expect(repo.escrituras, 2);
    repo.respuesta.completeError(
      const ApiException('Fechas solapadas', statusCode: 409),
    );
    await reenvio;
  });

  test('sin permiso no envía', () async {
    final repo = _Repo();
    final container = await _contenedor(
      repo,
      permisos: const [PermisoVacaciones.ver],
    );
    expect(
      container.read(contextoSolicitudProvider(_nueva)).bloqueo,
      BloqueoSolicitud.sinPermiso,
    );
    await container
        .read(solicitudVacacionesViewModelProvider(_nueva).notifier)
        .enviar('');
    expect(repo.escrituras, 0);
  });
}
