import 'package:flutter/material.dart';
import 'package:man_power_app/core/network/api_exception.dart';
import 'package:man_power_app/core/widgets/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:man_power_app/app/app.dart';
import 'package:man_power_app/app/bootstrap.dart';
import 'package:man_power_app/core/config/app_config.dart';
import 'package:man_power_app/core/config/app_info.dart';
import 'package:man_power_app/core/network/api_transport.dart';
import 'package:man_power_app/core/network/network_providers.dart';
import 'package:man_power_app/core/notifications/local_notifications.dart';
import 'package:man_power_app/core/storage/token_storage.dart';
import 'package:man_power_app/core/utils/business_clock.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_api_backend.dart';
import 'support/fake_equipo.dart';

/// Cuenta las peticiones que llegan al backend falso.
class _Contador implements ApiTransport {
  _Contador(this._backend);
  final ApiTransport _backend;
  final peticiones = <ApiRequest>[];

  @override
  Future<ApiResponse> send(ApiRequest request) {
    peticiones.add(request);
    return _backend.send(request);
  }

  /// Marcaciones del mes (las de hoy van de hoy a hoy).
  int get marcacionesDelMes => peticiones
      .where(
        (r) =>
            r.path == '/mis-asistencias/marcaciones' &&
            r.query['fechaInicio'] == '2026-12-01',
      )
      .length;
}

late _Contador _red;

Future<void> _pumpApp(WidgetTester tester) async {
  // Martes 8 dic 2026, 11:00 en Bolivia.
  BusinessClock.nowUtc = () => DateTime.utc(2026, 12, 8, 15);
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  // Con "reducir movimiento" el punto de "En jornada" no late y
  // pumpAndSettle puede terminar.
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      const FakeAccessibilityFeatures(disableAnimations: true);
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
  await tester.pumpWidget(
    ProviderScope(
      retry: reintentoLectura,
      overrides: [
        ...appOverrides(
          prefs: prefs,
          config: const AppConfig(apiBaseUrl: 'https://test.local/api'),
          info: const AppInfo(version: '1.0.5'),
        ),
        apiTransportProvider.overrideWithValue(
          _red = _Contador(conEquipoAprobado(FakeApiBackend())),
        ),
        equipoDePrueba(),
        tokenStorageProvider.overrideWithValue(MemoryTokenStorage()),
        localNotificationsProvider.overrideWithValue(
          const SilentLocalNotifications(),
        ),
      ],
      child: const KaisApp(),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _login(WidgetTester tester) async {
  await tester.enterText(find.byType(TextField).at(0), 'mgarcia');
  await tester.enterText(find.byType(TextField).at(1), 'secreto123');
  await tester.tap(find.text('Iniciar sesión'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('credenciales inválidas muestran el error de la API', (
    tester,
  ) async {
    await _pumpApp(tester);
    await tester.enterText(find.byType(TextField).at(0), 'mgarcia');
    await tester.enterText(find.byType(TextField).at(1), '12');
    await tester.tap(find.text('Iniciar sesión'));
    await tester.pumpAndSettle();
    expect(find.text('Credenciales invalidas'), findsOneWidget);
  });

  testWidgets('login lleva a Inicio y se navega por las pestañas', (
    tester,
  ) async {
    await _pumpApp(tester);
    expect(find.text('Bienvenido'), findsOneWidget);
    await _login(tester);

    expect(find.text('Hoy'), findsOneWidget);
    expect(find.text('Mariana García'), findsOneWidget);
    expect(find.text('Contabilidad · #1042'), findsOneWidget);
    expect(find.textContaining('Almuerzo 12:00–13:00'), findsOneWidget);
    expect(find.text('Ent'), findsNWidgets(2));
    expect(_red.marcacionesDelMes, 0);
    // Línea de la jornada: inicio y fin en los extremos.
    expect(find.text('07:30'), findsWidgets);
    expect(find.text('16:30'), findsWidgets);
    expect(find.textContaining('trabajadas'), findsOneWidget);
    expect(find.textContaining('% de 8h'), findsOneWidget);
    expect(find.textContaining(' · Mar 8 dic'), findsOneWidget);

    await tester.tap(find.text('Asistencias').last);
    await tester.pumpAndSettle();
    expect(find.text('Registros'), findsOneWidget);
    // El mes de la cabecera abre el selector con el mes actual marcado.
    final selectorMes = find.byWidgetPredicate(
      (w) => w is TapScale && (w.semanticLabel ?? '').contains('Cambiar mes'),
    );
    await tester.tap(selectorMes);
    await tester.pumpAndSettle();
    expect(find.text('Elegir mes'), findsOneWidget);
    expect(find.text('Mes actual'), findsOneWidget);
    expect(find.byIcon(Icons.check_rounded), findsOneWidget);
    await tester.tapAt(const Offset(10, 10)); // cerrar sin elegir
    await tester.pumpAndSettle();
    expect(find.text('Elegir mes'), findsNothing);
    // Jornadas no pide las marcaciones del mes: se cargan al abrir su vista.
    expect(_red.marcacionesDelMes, 0);
    await tester.tap(find.text('Marcaciones'));
    await tester.pumpAndSettle();
    expect(_red.marcacionesDelMes, 1);
    expect(find.textContaining('Marcaciones ('), findsOneWidget);
    expect(find.textContaining('Total: '), findsOneWidget);
    expect(find.text('Página 1 de 1'), findsOneWidget);

    await tester.tap(find.text('Vacaciones').last);
    await tester.pumpAndSettle();
    expect(find.text('Mis solicitudes'), findsOneWidget);
    // Saldo oficial y pendientes por separado (sin «Máx. por solicitud»).
    expect(find.text('13 días'), findsOneWidget);
    expect(find.textContaining('1.5 por aprobar'), findsOneWidget);
    expect(find.textContaining('Máx.'), findsNothing);
    await tester.scrollUntilVisible(
      find.text('Periodos y movimientos'),
      300,
      scrollable: find.byType(Scrollable).last,
    );
    // Las filas se construyen al acercarse (lista perezosa).
    await tester.scrollUntilVisible(
      find.text('Adquisición anual'),
      300,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('Adquisición anual'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('#25 · VA'),
      -300,
      scrollable: find.byType(Scrollable).last,
    );

    // Detalle de la solicitud pendiente.
    await tester.tap(find.text('#25 · VA'));
    await tester.pumpAndSettle();
    expect(find.text('Detalle de solicitud'), findsOneWidget);
    expect(find.text('PENDIENTE'), findsOneWidget);
    expect(find.text('Anular solicitud'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Cerrar'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Perfil').last);
    await tester.pumpAndSettle();
    expect(find.text('Mostrar mascota'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('jairo.fpl'),
      300,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('jairo.fpl'), findsOneWidget);
    expect(find.text('v1.0.5'), findsOneWidget);
    expect(find.textContaining('Rol '), findsOneWidget);
  });

  testWidgets('el botón + abre el bottom sheet de vacaciones', (tester) async {
    await _pumpApp(tester);
    await _login(tester);

    await tester.tap(find.bySemanticsLabel('Solicitar vacaciones'));
    await tester.pumpAndSettle();
    expect(find.text('Enviar solicitud de vacaciones'), findsOneWidget);
    // Por defecto: hoy (mar 8) y el siguiente día hábil (mié 9).
    expect(find.text('2 días'), findsOneWidget);
    expect(find.text('08/12/2026'), findsOneWidget);
    expect(find.text('09/12/2026'), findsOneWidget);

    // Varios días: la jornada queda fija en completa.
    expect(find.text('Jornada · varios días: completa'), findsOneWidget);
    await tester.tap(find.text('Mañana (0.5)'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.text('2 días'), findsOneWidget);

    // Android: Primer día abre el selector de rango (las dos fechas juntas).
    await tester.tap(find.text('Primer día'));
    await tester.pumpAndSettle();
    expect(find.byType(DateRangePickerDialog), findsOneWidget);
    // Muestra el rango actual (8 → 9 dic) ya marcado.
    expect(
      find.descendant(
        of: find.byType(DateRangePickerDialog),
        matching: find.textContaining('9 dic'),
      ),
      findsOneWidget,
    );
    // Vie 11 → mar 15: sábado y domingo no cuentan.
    await tester.tap(find.text('11').first);
    await tester.tap(find.text('15').first);
    await tester.tap(find.text('Listo'));
    await tester.pumpAndSettle();
    expect(find.byType(DateRangePickerDialog), findsNothing);
    expect(find.text('11/12/2026'), findsOneWidget);
    expect(find.text('15/12/2026'), findsOneWidget);
    expect(find.text('3 días'), findsOneWidget);

    // Un solo día (mismo inicio y fin): se puede elegir media jornada.
    await tester.tap(find.text('Último día'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('16').first);
    await tester.tap(find.text('16').first);
    await tester.tap(find.text('Listo'));
    await tester.pumpAndSettle();
    expect(find.text('16/12/2026'), findsNWidgets(2));
    expect(find.text('1 día'), findsOneWidget);
    expect(find.text('Jornada'), findsOneWidget);
    await tester.tap(find.text('Tarde (0.5)'));
    await tester.pumpAndSettle();
    expect(find.text('0.5 días'), findsOneWidget);
  });

  testWidgets('el interruptor cambia a modo oscuro', (tester) async {
    await _pumpApp(tester);
    final ctx = tester.element(find.text('Bienvenido'));
    expect(Theme.of(ctx).brightness, Brightness.light);

    await tester.tap(
      find.bySemanticsLabel('Cambiar entre modo claro y modo oscuro'),
    );
    await tester.pumpAndSettle();
    expect(
      Theme.of(tester.element(find.text('Bienvenido'))).brightness,
      Brightness.dark,
    );
    expect(find.text('Oscuro'), findsOneWidget);
  });
}
