import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:man_power_app/core/widgets/theme_toggle.dart';
import 'package:man_power_app/main.dart' as app;

/// Medición en un dispositivo real, en modo profile, con la sesión ya
/// guardada en el teléfono (no escribe credenciales ni envía datos):
///
/// flutter drive --profile --no-dds --keep-app-running --driver=test_driver/rendimiento_driver.dart
///   --target=integration_test/rendimiento_test.dart
///   --dart-define-from-file=.env -d ID_DEL_DISPOSITIVO
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  Future<void> esperar(WidgetTester tester, int ms) async {
    await tester.pump();
    await Future<void>.delayed(Duration(milliseconds: ms));
    await tester.pump();
  }

  testWidgets('scroll de Vacaciones y cambio de tema', (tester) async {
    await app.main();
    // Restaurar la sesión y cargar Inicio puede tardar en un equipo lento.
    for (var i = 0; i < 30 && find.text('Hoy').evaluate().isEmpty; i++) {
      await esperar(tester, 500);
    }
    expect(
      find.text('Hoy'),
      findsOneWidget,
      reason: 'Requiere sesión guardada',
    );

    // Una cuenta que no lo ha visto recibe el tutorial, que tapa la app.
    await esperar(tester, 2000);
    if (find.text('Ahora no').evaluate().isNotEmpty) {
      await tester.tap(find.text('Ahora no'));
      await esperar(tester, 500);
    }

    await tester.tap(find.text('Vacaciones').last);
    await esperar(tester, 2500);
    final lista = find.byType(Scrollable).last;

    await binding.watchPerformance(() async {
      for (var i = 0; i < 5; i++) {
        await tester.fling(lista, const Offset(0, -600), 2000);
        await esperar(tester, 900);
        await tester.fling(lista, const Offset(0, 600), 2000);
        await esperar(tester, 900);
      }
    }, reportKey: 'scroll_vacaciones');

    await binding.watchPerformance(() async {
      // Número par: el tema queda como estaba.
      for (var i = 0; i < 4; i++) {
        await tester.tap(find.byType(ThemeToggle).first);
        await esperar(tester, 1600);
      }
    }, reportKey: 'cambio_tema');
  });
}
