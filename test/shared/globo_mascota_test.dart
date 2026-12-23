import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:man_power_app/core/theme/app_theme.dart';
import 'package:man_power_app/shared/presentation/mascota/globo_mascota.dart';
import 'package:man_power_app/shared/presentation/mascota/mascota_avatar.dart';
import 'package:man_power_app/shared/presentation/mascota/mascota_interactiva.dart';

Future<void> _montar(
  WidgetTester tester,
  Widget child, {
  bool sinAnimaciones = false,
}) => tester.pumpWidget(
  MaterialApp(
    theme: AppTheme.light,
    home: MediaQuery(
      data: MediaQueryData(disableAnimations: sinAnimaciones),
      child: Scaffold(body: Center(child: child)),
    ),
  ),
);

double _escala(WidgetTester tester) => tester
    .widget<ScaleTransition>(
      find.descendant(
        of: find.byType(GloboQueHabla),
        matching: find.byType(ScaleTransition),
      ),
    )
    .scale
    .value;

void main() {
  group('forma', () {
    const r = Rect.fromLTWH(0, 0, 200, 80);
    const pie = 80 - FormaGlobo.altoPunta;

    test('la punta baja por la esquina de su lado', () {
      final izquierda = const FormaGlobo(punta: -1).getOuterPath(r);
      final derecha = const FormaGlobo(punta: 1).getOuterPath(r);
      expect(izquierda.contains(const Offset(10, pie + 6)), isTrue);
      expect(izquierda.contains(const Offset(190, pie + 6)), isFalse);
      expect(derecha.contains(const Offset(190, pie + 6)), isTrue);
      expect(derecha.contains(const Offset(10, pie + 6)), isFalse);
      for (final forma in [izquierda, derecha]) {
        expect(forma.getBounds().bottom, moreOrLessEquals(80, epsilon: 0.5));
        // Es redondo: las esquinas de arriba quedan fuera.
        expect(forma.contains(const Offset(3, 3)), isFalse);
        expect(forma.contains(const Offset(197, 3)), isFalse);
      }
    });

    test('puede salir más adentro o del medio', () {
      const adentro = FormaGlobo(punta: 1, margenPunta: 40);
      expect(
        adentro.getOuterPath(r).contains(const Offset(155, pie + 6)),
        isTrue,
      );
      final medio = const FormaGlobo(punta: 0).getOuterPath(r);
      expect(medio.contains(const Offset(105, pie + 6)), isTrue);
    });
  });

  testWidgets('cada frase nueva vuelve a salir de la mascota', (tester) async {
    Widget globo(String frase) => GloboQueHabla(
      frase: frase,
      punta: -1,
      child: GloboMascota(punta: -1, child: Text(frase)),
    );
    await _montar(tester, globo('uno'));
    expect(_escala(tester), lessThan(0.7));
    await tester.pumpAndSettle();
    expect(_escala(tester), 1);

    await _montar(tester, globo('uno'));
    expect(_escala(tester), 1);
    await _montar(tester, globo('dos'));
    expect(_escala(tester), lessThan(0.7));
    await tester.pumpAndSettle();

    await _montar(tester, globo('tres'), sinAnimaciones: true);
    expect(_escala(tester), 1);
  });

  testWidgets('en Perfil habla encima de su cara', (tester) async {
    await _montar(
      tester,
      const MascotaInteractiva(semilla: 'kais-usuario-1', nombre: 'Jairo'),
      sinAnimaciones: true,
    );
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump();
    expect(find.text('¡Hola, Jairo!'), findsOneWidget);
    final globo = tester.getRect(find.byType(GloboMascota));
    final cara = tester.getRect(find.byType(MascotaAvatar));
    expect(globo.bottom, lessThan(cara.center.dy - 20));
    expect(globo.center.dx, moreOrLessEquals(cara.center.dx, epsilon: 1));
    await tester.pump(const Duration(seconds: 3));
    expect(find.byType(GloboMascota), findsNothing);
  });
}
