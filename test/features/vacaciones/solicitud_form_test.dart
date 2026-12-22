import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:man_power_app/app/bootstrap.dart';
import 'package:man_power_app/core/config/app_config.dart';
import 'package:man_power_app/core/network/api_client.dart';
import 'package:man_power_app/core/network/api_exception.dart';
import 'package:man_power_app/core/notifications/local_notifications.dart';
import 'package:man_power_app/core/theme/app_theme.dart';
import 'package:man_power_app/core/utils/business_clock.dart';
import 'package:man_power_app/features/auth/public/domain.dart';
import 'package:man_power_app/features/auth/public/providers.dart';
import 'package:man_power_app/features/vacaciones/data/api_vacaciones_repository.dart';
import 'package:man_power_app/features/vacaciones/domain/vacaciones.dart';
import 'package:man_power_app/features/vacaciones/domain/vacaciones_repository.dart';
import 'package:man_power_app/features/vacaciones/presentation/solicitar_vacaciones_sheet.dart';
import 'package:man_power_app/features/vacaciones/presentation/vacaciones_providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/fake_api_backend.dart';

/// Repositorio sobre el backend falso que registra las escrituras y puede
/// simular que se pierde la respuesta.
class _Repo implements VacacionesRepository {
  _Repo() {
    final token = backend.auth.iniciarPrueba();
    _real = ApiVacacionesRepository(
      ApiClient(transport: backend, token: () => token),
    );
  }

  final backend = FakeApiBackend(latency: Duration.zero);
  late final VacacionesRepository _real;
  int lecturas = 0;
  List<DiaSolicitud>? enviados;

  void cortarEnvio({int? editarId, required bool guardar}) {
    backend.interceptarSiguiente(
      editarId == null ? 'POST' : 'PATCH',
      editarId == null
          ? '/vacaciones/solicitudes'
          : '/vacaciones/mis-solicitudes/$editarId',
      (procesar) {
        if (guardar) expect(procesar().isSuccess, isTrue);
        throw TimeoutException('Se interrumpió el envío');
      },
    );
  }

  @override
  Future<CuentaVacaciones?> obtenerCuenta() {
    lecturas++;
    return _real.obtenerCuenta();
  }

  @override
  Future<List<SolicitudVacaciones>> obtenerSolicitudes() {
    lecturas++;
    return _real.obtenerSolicitudes();
  }

  @override
  Future<SolicitudVacaciones> solicitarVacaciones({
    required List<DiaSolicitud> dias,
    String? motivo,
  }) {
    enviados = dias;
    return _real.solicitarVacaciones(dias: dias, motivo: motivo);
  }

  @override
  Future<SolicitudVacaciones> editarSolicitud(
    int id, {
    required List<DiaSolicitud> dias,
    String? motivo,
  }) {
    enviados = dias;
    return _real.editarSolicitud(id, dias: dias, motivo: motivo);
  }

  @override
  Future<SolicitudVacaciones> anularSolicitud(
    int id, {
    required String motivo,
  }) => _real.anularSolicitud(id, motivo: motivo);

  @override
  Future<SolicitudVacaciones> reprogramarSolicitud(
    int id, {
    required List<DiaSolicitud> dias,
    required String motivo,
  }) => _real.reprogramarSolicitud(id, dias: dias, motivo: motivo);

  /// Crea directamente (para preparar datos).
  Future<SolicitudVacaciones> sembrar(List<DiaSolicitud> dias) =>
      _real.solicitarVacaciones(dias: dias, motivo: 'Preparado');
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

Future<void> _abrir(
  WidgetTester tester,
  _Repo repo, {
  List<PermisoVacaciones> permisos = PermisoVacaciones.values,
  ModoSolicitud modo = ModoSolicitud.nueva,
  SolicitudVacaciones? solicitud,
}) async {
  BusinessClock.nowUtc = () => DateTime.utc(2026, 12, 8, 15);
  final usuario = _usuario(permisos);
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  await tester.binding.setSurfaceSize(const Size(800, 1600));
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
        authViewModelProvider.overrideWith(() => _AuthFijo(usuario)),
        usuarioActualProvider.overrideWithValue(usuario),
        localNotificationsProvider.overrideWithValue(
          const SilentLocalNotifications(),
        ),
      ],
      child: MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: SingleChildScrollView(
            child: SolicitarVacacionesSheet(modo: modo, solicitud: solicitud),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tocar(WidgetTester tester, String texto) async {
  await tester.ensureVisible(find.text(texto));
  await tester.tap(find.text(texto));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('editar solo el motivo conserva los días exactos', (
    tester,
  ) async {
    final repo = _Repo();
    // Fechas sueltas y una media jornada (p. ej. creada desde la web).
    final dias = [
      DiaSolicitud(
        fecha: DateTime(2027, 1, 11),
        jornada: JornadaVacacion.completa,
      ),
      DiaSolicitud(
        fecha: DateTime(2027, 1, 13),
        jornada: JornadaVacacion.tarde,
      ),
    ];
    final original = await tester.runAsync(() => repo.sembrar(dias));
    await _abrir(tester, repo, modo: ModoSolicitud.editar, solicitud: original);
    expect(find.textContaining('Se conservan los 2 días'), findsOneWidget);
    expect(find.text('1.5 días'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'Viaje familiar');
    await _tocar(tester, 'Guardar cambios');
    expect(
      repo.enviados!.map((d) => (d.fecha, d.jornada)),
      dias.map((d) => (d.fecha, d.jornada)),
    );
    await tester.pump(const Duration(seconds: 2));
  });

  group('editar solo el motivo y se pierde la respuesta', () {
    final dias = [
      DiaSolicitud(
        fecha: DateTime(2027, 1, 11),
        jornada: JornadaVacacion.completa,
      ),
    ];

    testWidgets('si no llegó al servidor, no se da por guardada', (
      tester,
    ) async {
      final repo = _Repo();
      final original = await tester.runAsync(() => repo.sembrar(dias));
      repo.cortarEnvio(editarId: original!.id, guardar: false);
      await _abrir(
        tester,
        repo,
        modo: ModoSolicitud.editar,
        solicitud: original,
      );
      await tester.enterText(find.byType(TextField), 'Viaje familiar');
      await _tocar(tester, 'Guardar cambios');
      expect(find.textContaining('actualizada'), findsNothing);
      expect(find.textContaining('Todavía no aparece'), findsOneWidget);
    });

    testWidgets('si se guardó, se confirma', (tester) async {
      final repo = _Repo();
      final original = await tester.runAsync(() => repo.sembrar(dias));
      repo.cortarEnvio(editarId: original!.id, guardar: true);
      await _abrir(
        tester,
        repo,
        modo: ModoSolicitud.editar,
        solicitud: original,
      );
      await tester.enterText(find.byType(TextField), 'Viaje familiar');
      await _tocar(tester, 'Guardar cambios');
      expect(find.textContaining('actualizada'), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
    });
  });

  testWidgets('el saldo excedido avisa pero permite enviar', (tester) async {
    final repo = _Repo();
    // 12 días más por aprobar: saldo 13 − (1.5 + 12) pendientes − 2 pedidos.
    await tester.runAsync(
      () => repo.sembrar(
        diasDelRango(DateTime(2027, 1, 4), DateTime(2027, 1, 19)),
      ),
    );
    await _abrir(tester, repo);
    expect(
      find.textContaining('Si se registra, quedará pendiente'),
      findsOneWidget,
    );
    expect(find.text('-2.5 días'), findsOneWidget);
    await _tocar(tester, 'Enviar solicitud de vacaciones');
    expect(repo.enviados, hasLength(2));
    expect(find.textContaining('Solicitud creada'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('con crear y sin ver se puede enviar sin consultar el saldo', (
    tester,
  ) async {
    final repo = _Repo();
    await _abrir(tester, repo, permisos: const [PermisoVacaciones.crear]);
    expect(repo.lecturas, 0);
    await _tocar(tester, 'Enviar solicitud de vacaciones');
    expect(repo.enviados, isNotNull);
    expect(find.textContaining('Solicitud creada'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('timeout con la solicitud guardada: se confirma con el folio', (
    tester,
  ) async {
    final repo = _Repo()..cortarEnvio(guardar: true);
    await _abrir(tester, repo);
    await _tocar(tester, 'Enviar solicitud de vacaciones');
    expect(find.textContaining('Solicitud creada'), findsOneWidget);
    expect(find.textContaining('Folio #'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('timeout sin guardar: queda por confirmar y no reenvía solo', (
    tester,
  ) async {
    final repo = _Repo()..cortarEnvio(guardar: false);
    await _abrir(tester, repo);
    await _tocar(tester, 'Enviar solicitud de vacaciones');
    expect(find.textContaining('Todavía no aparece'), findsOneWidget);
    expect(find.text('Comprobar de nuevo'), findsOneWidget);
    expect(find.text('Enviar de nuevo'), findsOneWidget);
    expect(find.text('Enviar solicitud de vacaciones'), findsNothing);
  });
}
