import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:man_power_app/app/bootstrap.dart';
import 'package:man_power_app/core/config/app_config.dart';
import 'package:man_power_app/features/auth/domain/usuario.dart';
import 'package:man_power_app/features/auth/presentation/auth_view_model.dart';
import 'package:man_power_app/features/vacaciones/domain/vacaciones.dart';
import 'package:man_power_app/features/vacaciones/domain/vacaciones_repository.dart';
import 'package:man_power_app/features/vacaciones/presentation/vacaciones_providers.dart';
import 'package:man_power_app/features/vacaciones/presentation/vacaciones_view_model.dart';
import 'package:man_power_app/shared/presentation/empleado_header.dart';
import 'package:man_power_app/shared/presentation/refrescar.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Cuenta las lecturas del historial.
class _Repo implements VacacionesRepository {
  int lecturas = 0;

  @override
  Future<CuentaVacaciones?> obtenerCuenta() async => null;

  @override
  Future<List<SolicitudVacaciones>> obtenerSolicitudes() async {
    lecturas++;
    return const [];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _AuthFijo extends AuthViewModel {
  _AuthFijo(this.usuario);
  final Usuario usuario;

  @override
  Future<Usuario?> build() async => usuario;
}

void main() {
  final usuario = Usuario.fromJson({
    'id': 3,
    'nombre': 'Mariana',
    'apellido': 'García',
    'username': 'mgarcia',
    'rol': 'USUARIO',
    'estado': 'activo',
    'empleadoId': 1042,
    'roles': const <Object>[],
    'permisos': [for (final p in PermisoVacaciones.values) p.clave],
  });

  Future<(ProviderContainer, _Repo)> contenedor() async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final repo = _Repo();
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
    return (container, repo);
  }

  test(
    'app/ conecta el refresco global: recarga las vacaciones en uso',
    () async {
      final (container, repo) = await contenedor();
      container.listen(vacacionesViewModelProvider, (_, _) {});
      await container.read(vacacionesViewModelProvider.future);
      expect(repo.lecturas, 1);

      container.read(refrescarDatosProvider)();
      await container.read(vacacionesViewModelProvider.future);
      expect(repo.lecturas, 2);
    },
  );

  test('app/ conecta los datos del encabezado', () async {
    final (container, _) = await contenedor();
    final datos = container.read(datosEmpleadoProvider);
    expect(datos.nombre, usuario.nombreCompleto);
    expect(datos.subtitulo, '${usuario.nombreRoles} · #1042');
    expect(container.read(campanaEncabezadoProvider), isNotNull);
  });
}
