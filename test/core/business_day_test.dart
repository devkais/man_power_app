import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:man_power_app/core/network/api_exception.dart';
import 'package:man_power_app/core/utils/business_clock.dart';
import 'package:man_power_app/core/utils/business_day.dart';
import 'package:man_power_app/core/utils/server_clock.dart';
import 'package:man_power_app/features/asistencias/presentation/asistencias_providers.dart';

import '../support/reloj_negocio.dart';

void main() {
  late RelojDePrueba tel;

  // 08:00 del martes 8 de diciembre en Bolivia = 12:00 UTC.
  DateTime bo(int y, int m, int d, [int h = 0, int min = 0, int s = 0]) =>
      DateTime.utc(y, m, d, h + 4, min, s);

  ProviderContainer contenedor() {
    final c = ProviderContainer(retry: reintentoLectura);
    addTearDown(c.dispose);
    return c;
  }

  void sincronizar(DateTime utc) => tel.reloj.acceptSample(
    serverUtc: utc,
    latency: Duration.zero,
    source: ServerTimeSource.httpDate,
  );

  group('BusinessDayController', () {
    test('una corrección que cambia el día lo actualiza', () {
      tel = RelojDePrueba.instalar(telefono: bo(2026, 12, 8, 23, 50));
      final c = contenedor();
      final cambios = <DateTime>[];
      c.listen(businessDayProvider, (_, hoy) => cambios.add(hoy));
      expect(c.read(businessDayProvider), DateTime(2026, 12, 8));

      // El servidor dice que ya son las 00:10 del miércoles.
      sincronizar(bo(2026, 12, 9, 0, 10));
      expect(c.read(businessDayProvider), DateTime(2026, 12, 9));
      expect(cambios, [DateTime(2026, 12, 9)]);
    });

    test('una corrección dentro del mismo día no notifica', () {
      tel = RelojDePrueba.instalar(telefono: bo(2026, 12, 8, 10));
      final c = contenedor();
      var cambios = 0;
      c.listen(businessDayProvider, (_, _) => cambios++);
      c.read(businessDayProvider);

      sincronizar(bo(2026, 12, 8, 10, 7));
      tel.avanzar(const Duration(minutes: 1));
      sincronizar(bo(2026, 12, 8, 9, 30));
      expect(cambios, 0);
      expect(c.read(businessDayProvider), DateTime(2026, 12, 8));
    });

    testWidgets('al corregirse el reloj recalcula la próxima medianoche', (
      tester,
    ) async {
      tel = RelojDePrueba.instalar(telefono: bo(2026, 12, 8, 23, 0));
      final c = contenedor();
      var cambios = 0;
      c.listen(businessDayProvider, (_, _) => cambios++);
      c.read(businessDayProvider); // temporizador: medianoche en 1 h

      // El servidor va 59 minutos por delante: faltan 31 s para medianoche.
      sincronizar(bo(2026, 12, 8, 23, 59, 29));
      expect(cambios, 0);
      // Pasan 40 s: el temporizador ya reprogramado dispara solo.
      tel.avanzar(const Duration(seconds: 40));
      await tester.pump(const Duration(seconds: 40));
      expect(cambios, 1);
      expect(c.read(businessDayProvider), DateTime(2026, 12, 9));
      c.dispose(); // sin temporizadores pendientes
    });

    test('cambio de mes y de año actualiza los periodos de asistencias', () {
      tel = RelojDePrueba.instalar(telefono: bo(2026, 12, 31, 23, 58));
      final c = contenedor();
      expect(c.read(periodoMesActualProvider).inicio, DateTime(2026, 12));
      expect(c.read(periodoMesActualProvider).fin, DateTime(2026, 12, 31));

      tel.avanzar(const Duration(minutes: 3));
      c.read(businessDayProvider.notifier).check();
      expect(c.read(businessDayProvider), DateTime(2027, 1, 1));
      expect(c.read(periodoMesActualProvider).inicio, DateTime(2027, 1));
      expect(c.read(periodoMesActualProvider).fin, DateTime(2027, 1, 1));
      expect(c.read(periodoRecienteProvider).fin, DateTime(2027, 1, 1));
    });

    test(
      'tras una suspensión que cruza medianoche el día se revisa solo',
      () async {
        tel = RelojDePrueba.instalar(telefono: bo(2026, 12, 8, 23, 50));
        sincronizar(bo(2026, 12, 8, 23, 50));
        final c = contenedor();
        expect(c.read(businessDayProvider), DateTime(2026, 12, 8));
        // Duerme 30 min: el monotónico no avanzó y la referencia caduca.
        tel.suspender(const Duration(minutes: 30));
        // Una lectura cualquiera (p. ej. un build) detecta la caducidad…
        expect(BusinessClock.synchronized, isFalse);
        await Future<void>.delayed(Duration.zero);
        // …y el día se actualiza sin esperar a `check()` ni al temporizador.
        expect(c.read(businessDayProvider), DateTime(2026, 12, 9));
      },
    );

    test('un cambio de hora del teléfono sin servidor se ve al reanudar', () {
      tel = RelojDePrueba.instalar(telefono: bo(2026, 12, 8, 10));
      final c = contenedor();
      expect(c.read(businessDayProvider), DateTime(2026, 12, 8));
      tel.suspender(const Duration(days: 1));
      expect(BusinessClock.synchronized, isFalse);
      c.read(businessDayProvider.notifier).check();
      expect(c.read(businessDayProvider), DateTime(2026, 12, 9));
    });
  });
}
