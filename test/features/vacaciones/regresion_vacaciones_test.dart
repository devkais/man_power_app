/// Casos de regresión de vacaciones que no estaban cubiertos en otras pruebas de
/// vacaciones: estados del saldo, motivo eliminado y anulaciones.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:man_power_app/app/bootstrap.dart';
import 'package:man_power_app/core/config/app_config.dart';
import 'package:man_power_app/core/network/api_client.dart';
import 'package:man_power_app/core/network/api_exception.dart';
import 'package:man_power_app/core/theme/app_theme.dart';
import 'package:man_power_app/core/utils/business_clock.dart';
import 'package:man_power_app/core/utils/formatters.dart';
import 'package:man_power_app/features/auth/public/domain.dart';
import 'package:man_power_app/features/auth/public/providers.dart';
import 'package:man_power_app/features/vacaciones/data/api_vacaciones_repository.dart';
import 'package:man_power_app/features/vacaciones/domain/vacaciones.dart';
import 'package:man_power_app/features/vacaciones/domain/vacaciones_repository.dart';
import 'package:man_power_app/features/vacaciones/presentation/vacaciones_page.dart';
import 'package:man_power_app/features/vacaciones/presentation/vacaciones_providers.dart';
import 'package:man_power_app/shared/presentation/empleado_header.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/fake_api_backend.dart';

class _SoloCuenta implements VacacionesRepository {
  _SoloCuenta(this.cuenta);
  final CuentaVacaciones? cuenta;

  bool falla = false;

  @override
  Future<CuentaVacaciones?> obtenerCuenta() async => falla
      ? throw const ApiException('Sin servicio', statusCode: 400)
      : cuenta;

  @override
  Future<List<SolicitudVacaciones>> obtenerSolicitudes() async => const [];

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _AuthFijo extends AuthViewModel {
  @override
  Future<Usuario?> build() async => _usuario;
}

final _usuario = Usuario.fromJson({
  'id': 3,
  'nombre': 'Mariana',
  'username': 'mgarcia',
  'rol': 'USUARIO',
  'estado': 'activo',
  'empleadoId': 1042,
  'permisos': [for (final p in PermisoVacaciones.values) p.clave],
});

CuentaVacaciones _cuenta(double saldo) => CuentaVacaciones(
  cuentaId: 1,
  empleadoId: 1042,
  empleadoNombre: 'Mariana',
  saldo: saldo,
  saldoNegativo: saldo < 0,
  deudaAnticipada: saldo < 0 ? -saldo : 0,
  totalAdquirido: 15,
  totalAjustes: saldo - 15,
);

Future<_SoloCuenta> _abrirPagina(
  WidgetTester tester,
  CuentaVacaciones? cuenta, {
  bool falla = false,
}) async {
  final repo = _SoloCuenta(cuenta)..falla = falla;
  BusinessClock.nowUtc = () => DateTime.utc(2026, 12, 8, 15);
  addTearDown(BusinessClock.reset);
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  await tester.binding.setSurfaceSize(const Size(400, 1600));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    ProviderScope(
      retry: reintentoLectura,
      overrides: [
        ...appOverrides(
          prefs: prefs,
          config: const AppConfig(apiBaseUrl: 'https://test.local/api'),
        ),
        vacacionesRepositoryProvider.overrideWithValue(repo),
        authViewModelProvider.overrideWith(_AuthFijo.new),
        usuarioActualProvider.overrideWithValue(_usuario),
      ],
      child: MaterialApp(theme: AppTheme.light, home: const VacacionesPage()),
    ),
  );
  await tester.pumpAndSettle();
  return repo;
}

void main() {
  testWidgets('si la carga falla, el error se ve bajo el encabezado y se '
      'puede reintentar', (tester) async {
    final repo = await _abrirPagina(tester, _cuenta(5), falla: true);
    final titulo = tester.getRect(find.text('Vacaciones'));
    final error = tester.getRect(find.text('Sin servicio'));
    final encabezado = tester.getRect(find.byType(EmpleadoHeader));
    expect(titulo.top, greaterThanOrEqualTo(encabezado.bottom));
    expect(error.top, greaterThan(titulo.bottom));
    expect(error.left, titulo.left);

    repo.falla = false;
    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();
    expect(find.text(Fmt.dias(5)), findsOneWidget);
  });

  group('estados del saldo', () {
    testWidgets('cuenta inexistente no se muestra como saldo cero', (
      tester,
    ) async {
      await _abrirPagina(tester, null);
      expect(
        find.textContaining('No tienes una cuenta activa'),
        findsOneWidget,
      );
      expect(find.text(Fmt.dias(0)), findsNothing);
    });

    testWidgets('saldo cero', (tester) async {
      await _abrirPagina(tester, _cuenta(0));
      expect(find.text(Fmt.dias(0)), findsOneWidget);
      expect(find.textContaining('No tienes una cuenta'), findsNothing);
      expect(find.textContaining('anticipo'), findsNothing);
    });

    testWidgets('saldo negativo explica el anticipo', (tester) async {
      await _abrirPagina(tester, _cuenta(-2.5));
      expect(
        find.textContaining('Tienes un anticipo de ${Fmt.dias(2.5)}'),
        findsOneWidget,
      );
    });
  });

  group('operaciones contra el backend falso', () {
    late FakeApiBackend backend;
    late ApiVacacionesRepository repo;
    late SolicitudVacaciones creada;

    setUp(() async {
      BusinessClock.nowUtc = () => DateTime.utc(2026, 12, 8, 15);
      addTearDown(BusinessClock.reset);
      backend = FakeApiBackend(latency: Duration.zero);
      final token = backend.auth.iniciarPrueba();
      repo = ApiVacacionesRepository(
        ApiClient(transport: backend, token: () => token),
      );
      creada = await repo.solicitarVacaciones(
        dias: diasDelRango(DateTime(2027, 2, 1), DateTime(2027, 2, 2)),
        motivo: 'Viaje',
      );
    });

    test('editar sin motivo lo elimina y conserva los días', () async {
      final editada = await repo.editarSolicitud(
        creada.id,
        dias: creada.dias,
        motivo: '  ',
      );
      expect(editada.motivoSolicitud, isNull);
      expect(
        editada.dias.map((d) => (d.fecha, d.jornada)),
        creada.dias.map((d) => (d.fecha, d.jornada)),
      );
    });

    for (final (nombre, estado) in [
      ('pendiente', null),
      ('aprobada', 'APROBADA'),
    ]) {
      test('anular una solicitud $nombre', () async {
        if (estado != null) backend.resolverSolicitud(creada.id, estado);
        final anulada = await repo.anularSolicitud(creada.id, motivo: 'Cambio');
        expect(anulada.estado, EstadoSolicitud.anulada);
      });
    }

    test('reprogramar una aprobada deja ambas vinculadas', () async {
      backend.resolverSolicitud(creada.id, 'APROBADA');
      final nueva = await repo.reprogramarSolicitud(
        creada.id,
        dias: diasDelRango(DateTime(2027, 3, 1), DateTime(2027, 3, 1)),
        motivo: 'Cambio de fechas',
      );
      final original = (await repo.obtenerSolicitudes()).firstWhere(
        (s) => s.id == creada.id,
      );
      expect(nueva.reprogramadaDesdeId, creada.id);
      expect(original.reprogramadaAId, nueva.id);
      expect(original.estado, EstadoSolicitud.reprogramada);
    });
  });
}
