import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:man_power_app/app/bootstrap.dart';
import 'package:man_power_app/core/config/app_config.dart';
import 'package:man_power_app/core/network/api_client.dart';
import 'package:man_power_app/core/network/api_exception.dart';
import 'package:man_power_app/core/network/api_transport.dart';
import 'package:man_power_app/core/notifications/local_notifications.dart';
import 'package:man_power_app/core/theme/app_theme.dart';
import 'package:man_power_app/core/utils/business_clock.dart';
import 'package:man_power_app/features/auth/public/domain.dart';
import 'package:man_power_app/features/auth/public/providers.dart';
import 'package:man_power_app/features/vacaciones/data/api_vacaciones_repository.dart';
import 'package:man_power_app/features/vacaciones/domain/vacaciones.dart';
import 'package:man_power_app/features/vacaciones/domain/vacaciones_repository.dart';
import 'package:man_power_app/features/vacaciones/presentation/cambios_sin_guardar_providers.dart';
import 'package:man_power_app/features/vacaciones/presentation/detalle_solicitud_sheet.dart';
import 'package:man_power_app/features/vacaciones/presentation/solicitar_vacaciones_sheet.dart';
import 'package:man_power_app/features/vacaciones/presentation/solicitud_vacaciones_view_model.dart';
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
  Widget? contenido,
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
            child:
                contenido ??
                SolicitarVacacionesSheet(modo: modo, solicitud: solicitud),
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

/// Abre el detalle de [s] y, encima, la hoja para anularla.
Future<void> _abrirAnular(
  WidgetTester tester,
  _Repo repo,
  SolicitudVacaciones s,
) async {
  await _abrir(
    tester,
    repo,
    contenido: Builder(
      builder: (context) => TextButton(
        onPressed: () => showDetalleSolicitudSheet(context, s.id),
        child: const Text('Ver'),
      ),
    ),
  );
  // La pantalla de Vacaciones ya tendría el historial cargado.
  await _tocar(tester, 'Ver');
  await _tocar(tester, 'Anular solicitud');
  expect(find.text('Anular solicitud ${s.folioVisible}'), findsOneWidget);
}

/// El botón de la hoja (el del detalle, debajo, se llama igual).
Finder get _botonAnular => find.descendant(
  of: find.byType(AnularSolicitudSheet),
  matching: find.text('Anular solicitud'),
);

/// Lo que `app/` consulta antes de terminar la sesión.
bool _hayCambios(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(Scaffold).first))
        .read(cambiosSinGuardarProvider)
        .hay;

void main() {
  group('cambios sin guardar', () {
    final dias = [
      DiaSolicitud(
        fecha: DateTime(2027, 1, 11),
        jornada: JornadaVacacion.completa,
      ),
    ];

    testWidgets('nueva: solo con algo escrito', (tester) async {
      await _abrir(tester, _Repo());
      expect(_hayCambios(tester), isFalse);
      await tester.enterText(find.byType(TextField), 'Viaje');
      expect(_hayCambios(tester), isTrue);
      await tester.enterText(find.byType(TextField), '  ');
      expect(_hayCambios(tester), isFalse);
    });

    testWidgets('nueva: también las fechas elegidas', (tester) async {
      await _abrir(tester, _Repo());
      const f = (modo: ModoSolicitud.nueva, original: null);
      ProviderScope.containerOf(tester.element(find.byType(Scaffold).first))
          .read(solicitudVacacionesViewModelProvider(f).notifier)
          .elegirFin(DateTime(2026, 12, 18));
      expect(_hayCambios(tester), isTrue);
    });

    testWidgets('editar: el motivo guardado no es un cambio', (tester) async {
      final repo = _Repo();
      final s = await tester.runAsync(() => repo.sembrar(dias));
      await _abrir(tester, repo, modo: ModoSolicitud.editar, solicitud: s);
      expect(_hayCambios(tester), isFalse);
      await tester.enterText(find.byType(TextField), 'Otro motivo');
      expect(_hayCambios(tester), isTrue);
      await tester.enterText(find.byType(TextField), 'Preparado');
      expect(_hayCambios(tester), isFalse);
    });

    testWidgets('reprogramar: el motivo del cambio', (tester) async {
      final repo = _Repo();
      final s = await tester.runAsync(() => repo.sembrar(dias));
      await _abrir(tester, repo, modo: ModoSolicitud.reprogramar, solicitud: s);
      expect(_hayCambios(tester), isFalse);
      await tester.enterText(find.byType(TextField), 'Cambio de turno');
      expect(_hayCambios(tester), isTrue);
    });

    testWidgets('anular: el motivo, hasta confirmarse o cerrar', (
      tester,
    ) async {
      final repo = _Repo();
      final s = (await tester.runAsync(() => repo.sembrar(dias)))!;
      await _abrirAnular(tester, repo, s);
      expect(_hayCambios(tester), isFalse);
      await tester.enterText(find.byType(TextField), 'Cambio de planes');
      expect(_hayCambios(tester), isTrue);
      await tester.tap(_botonAnular);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Solicitud ${s.folioVisible} anulada'), findsOneWidget);
      expect(_hayCambios(tester), isFalse);
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(find.byType(AnularSolicitudSheet), findsNothing);
      expect(_hayCambios(tester), isFalse);
    });
  });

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

  testWidgets('con el historial caído solo se puede comprobar', (tester) async {
    final repo = _Repo();
    await _abrir(tester, repo);
    repo.cortarEnvio(guardar: true);
    repo.backend.interceptarSiguiente(
      'GET',
      '/vacaciones/mis-solicitudes',
      (_) => const ApiResponse(500, ''),
    );
    await _tocar(tester, 'Enviar solicitud de vacaciones');
    expect(find.text('No sabemos si se registró.'), findsOneWidget);
    expect(find.text('Enviar de nuevo'), findsNothing);
    await _tocar(tester, 'Comprobar de nuevo');
    expect(find.textContaining('Solicitud creada'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('sin permiso de ver, reenviar pide confirmación', (tester) async {
    final repo = _Repo()..cortarEnvio(guardar: false);
    await _abrir(tester, repo, permisos: const [PermisoVacaciones.crear]);
    await _tocar(tester, 'Enviar solicitud de vacaciones');
    repo.enviados = null;

    await _tocar(tester, 'Enviar de nuevo');
    expect(find.text('¿Enviar de nuevo?'), findsOneWidget);
    await _tocar(tester, 'Cancelar');
    expect(repo.enviados, isNull);

    await _tocar(tester, 'Enviar de nuevo');
    await _tocar(tester, 'Enviar');
    expect(repo.enviados, isNotNull);
    expect(repo.lecturas, 0);
    expect(find.textContaining('Solicitud creada'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('si se editó tras el envío, avisa que lo nuevo no se envió', (
    tester,
  ) async {
    final repo = _Repo();
    await _abrir(tester, repo);
    repo.cortarEnvio(guardar: true);
    repo.backend.interceptarSiguiente(
      'GET',
      '/vacaciones/mis-solicitudes',
      (_) => const ApiResponse(500, ''),
    );
    await _tocar(tester, 'Enviar solicitud de vacaciones');
    await tester.enterText(find.byType(TextField), 'Otro motivo');
    await _tocar(tester, 'Comprobar de nuevo');
    expect(find.textContaining('no se enviaron'), findsOneWidget);
    expect(find.textContaining('Solicitud creada'), findsNothing);
    // No se cierra sola: hay algo que leer.
    await tester.pump(const Duration(seconds: 2));
    expect(find.textContaining('no se enviaron'), findsOneWidget);
  });

  testWidgets('sin conocer el historial previo, el texto no se la atribuye', (
    tester,
  ) async {
    final repo = _Repo()..cortarEnvio(guardar: true);
    for (var i = 0; i < 3; i++) {
      repo.backend.interceptarSiguiente(
        'GET',
        '/vacaciones/mi-cuenta',
        (_) => const ApiResponse(500, ''),
      );
    }
    await _abrir(tester, repo);
    await _tocar(tester, 'Enviar solicitud de vacaciones');
    expect(find.textContaining('Solicitud encontrada'), findsOneWidget);
    expect(find.textContaining('Solicitud creada'), findsNothing);
    await tester.pump(const Duration(seconds: 8));
  });

  testWidgets('más de 366 fechas: lo explica y no deja enviar', (tester) async {
    final repo = _Repo();
    final original = await tester.runAsync(
      () => repo.sembrar(diasDelRango(DateTime(2027), DateTime(2028, 5, 26))),
    );
    // Un día más de los que el servidor acepta.
    original!.dias.add(
      DiaSolicitud(
        fecha: DateTime(2028, 5, 29),
        jornada: JornadaVacacion.completa,
      ),
    );
    expect(original.dias, hasLength(367));
    await _abrir(tester, repo, modo: ModoSolicitud.editar, solicitud: original);
    expect(find.text('Máximo 366 fechas por solicitud.'), findsOneWidget);
    await _tocar(tester, 'Guardar cambios');
    expect(repo.enviados, isNull);
  });

  group('hoja de anular', () {
    final dias = diasDelRango(DateTime(2027, 1, 11), DateTime(2027, 1, 12));

    void responder(_Repo repo, int id, {required bool guardar}) =>
        repo.backend.interceptarSiguiente(
          'POST',
          '/vacaciones/mis-solicitudes/$id/anular',
          (procesar) {
            if (guardar) expect(procesar().isSuccess, isTrue);
            return const ApiResponse(500, '');
          },
        );

    testWidgets('sin confirmar conserva el motivo; al anular vuelve al '
        'detalle actualizado', (tester) async {
      final repo = _Repo();
      final s = (await tester.runAsync(() => repo.sembrar(dias)))!;
      await _abrirAnular(tester, repo, s);

      // El motivo es obligatorio.
      await tester.tap(_botonAnular);
      await tester.pumpAndSettle();
      expect(find.text('Escribe un motivo.'), findsOneWidget);

      responder(repo, s.id, guardar: false);
      await tester.enterText(find.byType(TextField), 'Cambio de planes');
      await tester.tap(_botonAnular);
      await tester.pumpAndSettle();
      expect(find.text('Todavía no figura como anulada.'), findsOneWidget);
      expect(find.text('Comprobar de nuevo'), findsOneWidget);
      expect(find.text('Cambio de planes'), findsOneWidget);

      await tester.tap(find.text('Anular de nuevo'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Solicitud ${s.folioVisible} anulada'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.byType(AnularSolicitudSheet), findsNothing);
      expect(find.byType(DetalleSolicitudSheet), findsOneWidget);
      expect(find.text('ANULADA'), findsOneWidget);
    });

    testWidgets('sin conocer el estado no ofrece volver a anular', (
      tester,
    ) async {
      final repo = _Repo();
      final s = (await tester.runAsync(() => repo.sembrar(dias)))!;
      await _abrirAnular(tester, repo, s);
      responder(repo, s.id, guardar: true);
      repo.backend.interceptarSiguiente(
        'GET',
        '/vacaciones/mis-solicitudes',
        (_) => const ApiResponse(500, ''),
      );
      await tester.enterText(find.byType(TextField), 'Cambio de planes');
      await tester.tap(_botonAnular);
      await tester.pumpAndSettle();
      expect(find.text('No sabemos si se anuló.'), findsOneWidget);
      expect(find.text('Anular de nuevo'), findsNothing);
      expect(find.text('Cambio de planes'), findsOneWidget);

      await _tocar(tester, 'Comprobar de nuevo');
      expect(find.textContaining('anulada'), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
    });

    for (final conAtras in [true, false]) {
      testWidgets('cerrarla durante el envío (atrás: $conAtras) no lo cancela '
          'ni cierra el detalle', (tester) async {
        final repo = _Repo();
        final s = (await tester.runAsync(() => repo.sembrar(dias)))!;
        await _abrirAnular(tester, repo, s);
        final respuesta = Completer<void>();
        repo.backend.interceptarSiguiente(
          'POST',
          '/vacaciones/mis-solicitudes/${s.id}/anular',
          (procesar) async {
            await respuesta.future;
            return procesar();
          },
        );
        await tester.enterText(find.byType(TextField), 'Cambio de planes');
        await tester.tap(_botonAnular);
        await tester.pump();
        if (conAtras) {
          await tester.binding.handlePopRoute();
        } else {
          await tester.tap(find.bySemanticsLabel('Cerrar').last);
        }
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.byType(AnularSolicitudSheet), findsNothing);
        respuesta.complete();
        await tester.pump(const Duration(seconds: 2));
        await tester.pumpAndSettle();
        expect(find.byType(DetalleSolicitudSheet), findsOneWidget);
        expect(find.text('ANULADA'), findsOneWidget);
      });
    }

    testWidgets('cerrarla justo antes del cierre automático no cierra también '
        'el detalle', (tester) async {
      final repo = _Repo();
      final s = (await tester.runAsync(() => repo.sembrar(dias)))!;
      await _abrirAnular(tester, repo, s);
      await tester.enterText(find.byType(TextField), 'Cambio de planes');
      await tester.tap(_botonAnular);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 850));
      expect(find.text('Solicitud ${s.folioVisible} anulada'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pump(const Duration(milliseconds: 60));
      await tester.pumpAndSettle();
      expect(find.byType(AnularSolicitudSheet), findsNothing);
      expect(find.byType(DetalleSolicitudSheet), findsOneWidget);
    });
  });
}
