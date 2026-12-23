import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:man_power_app/core/theme/transition/liquid_blob.dart';
import 'package:man_power_app/core/theme/transition/theme_transition.dart';

void main() {
  group('LiquidBlob', () {
    // Teléfono vertical, tablet horizontal y vertical.
    const sizes = [Size(390, 844), Size(1280, 800), Size(800, 1280)];

    test('al final cubre toda la pantalla desde cualquier origen', () {
      for (final size in sizes) {
        for (final origin in [
          Offset.zero,
          Offset(size.width, 0),
          size.center(Offset.zero),
          Offset(size.width - 30, size.height - 30),
        ]) {
          final blob = LiquidBlob(random: math.Random(7));
          final path = blob.pathAt(1, origin, size);
          for (final corner in [
            Offset.zero,
            Offset(size.width, 0),
            Offset(0, size.height),
            Offset(size.width, size.height),
          ]) {
            expect(
              path.contains(corner),
              isTrue,
              reason: '$size $origin $corner',
            );
          }
        }
      }
    });

    test('empieza diminuta alrededor del origen', () {
      const origin = Offset(300, 60);
      final bounds = LiquidBlob(random: math.Random(1))
          .pathAt(0, origin, const Size(390, 844))
          .getBounds();
      expect(bounds.longestSide, lessThan(10));
      expect(bounds.center.dx, closeTo(origin.dx, 5));
      expect(bounds.center.dy, closeTo(origin.dy, 5));
    });

    test('la gota ondula sin perder su tamaño ni su centro', () {
      final blob = LiquidBlob(random: math.Random(3));
      for (final progress in [0.0, 0.5, 1.0]) {
        final drop = blob.dropAt(progress, 40);
        expect(drop.contains(Offset.zero), isTrue);
        final bounds = drop.getBounds();
        expect(bounds.shortestSide, greaterThan(40 * 2 * 0.7));
        expect(bounds.longestSide, lessThan(40 * 2 * 1.3));
      }
    });
  });

  group('ThemeTransition', () {
    testWidgets('aplica el cambio, anima y libera la captura', (tester) async {
      var dark = false;
      late BuildContext toggleContext;
      await tester.pumpWidget(
        ThemeTransitionHost(
          child: StatefulBuilder(
            builder: (context, setState) => MaterialApp(
              theme: ThemeData.light(),
              darkTheme: ThemeData.dark(),
              themeMode: dark ? ThemeMode.dark : ThemeMode.light,
              home: Scaffold(
                body: Center(
                  child: Builder(
                    builder: (c) {
                      toggleContext = c;
                      return SizedBox(
                        width: 48,
                        height: 28,
                        child: GestureDetector(
                          onTap: () => ThemeTransition.run(
                            c,
                            origin: ThemeTransition.originOf(c),
                            apply: () => setState(() => dark = true),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      expect(ThemeTransition.originOf(toggleContext), const Offset(400, 300));

      await tester.tap(find.byType(GestureDetector).last);
      await tester.pump();
      expect(dark, isTrue);
      expect(find.byType(AbsorbPointer), findsWidgets);
      expect(ThemeTransition.isRunning(toggleContext), isTrue);

      await tester.pump(const Duration(milliseconds: 600));
      expect(ThemeTransition.isRunning(toggleContext), isTrue);

      await tester.pumpAndSettle();
      expect(ThemeTransition.isRunning(toggleContext), isFalse);
    });

    testWidgets('al dejar el primer plano se retira la captura y el tema '
        'queda aplicado', (tester) async {
      var dark = false;
      late BuildContext contexto;
      await tester.pumpWidget(
        ThemeTransitionHost(
          child: StatefulBuilder(
            builder: (context, setState) => MaterialApp(
              theme: ThemeData.light(),
              darkTheme: ThemeData.dark(),
              themeMode: dark ? ThemeMode.dark : ThemeMode.light,
              home: Builder(
                builder: (c) {
                  contexto = c;
                  return TextButton(
                    onPressed: () => ThemeTransition.run(
                      c,
                      origin: Offset.zero,
                      apply: () => setState(() => dark = !dark),
                    ),
                    child: const Text('Tema'),
                  );
                },
              ),
            ),
          ),
        ),
      );
      addTearDown(
        () => tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        ),
      );
      await tester.tap(find.text('Tema'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(ThemeTransition.isRunning(contexto), isTrue);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      expect(ThemeTransition.isRunning(contexto), isFalse);
      expect(dark, isTrue);

      // Después vuelve a funcionar.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.tap(find.text('Tema'));
      await tester.pump();
      expect(ThemeTransition.isRunning(contexto), isTrue);
      await tester.pumpAndSettle();
      expect(dark, isFalse);
    });

    testWidgets('sin host, solo aplica el cambio', (tester) async {
      var applied = false;
      await tester.pumpWidget(
        Builder(
          builder: (c) {
            ThemeTransition.run(
              c,
              origin: Offset.zero,
              apply: () => applied = true,
            );
            return const SizedBox();
          },
        ),
      );
      expect(applied, isTrue);
    });
  });
}
