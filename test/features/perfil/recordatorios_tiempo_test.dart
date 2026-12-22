import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:man_power_app/app/bootstrap.dart';
import 'package:man_power_app/core/config/app_config.dart';
import 'package:man_power_app/core/network/api_exception.dart';
import 'package:man_power_app/core/network/network_providers.dart';
import 'package:man_power_app/core/notifications/local_notifications.dart';
import 'package:man_power_app/core/notifications/programador_recordatorios.dart';
import 'package:man_power_app/core/storage/token_storage.dart';
import 'package:man_power_app/core/utils/business_clock.dart';
import 'package:man_power_app/core/utils/clock_time.dart';
import 'package:man_power_app/core/utils/server_clock.dart';
import 'package:man_power_app/features/asistencias/presentation/asistencias_providers.dart';
import 'package:man_power_app/features/auth/public/providers.dart';
import 'package:man_power_app/features/perfil/presentation/recordatorios_sync.dart';
import 'package:man_power_app/features/perfil/presentation/recordatorios_view_model.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/fake_api_backend.dart';
import '../../support/fake_equipo.dart';
import '../../support/reloj_negocio.dart';

class _Notificaciones implements LocalNotifications {
  @override
  Stream<String> get pulsaciones => const Stream.empty();

  final programadas = <int, (int, ClockTime)>{};
  int veces = 0;

  /// Si no es null, `programarSemanal` espera a que se complete.
  Completer<void>? compuerta;

  @override
  Future<bool> pedirPermiso() async => true;
  @override
  Future<bool> avisosExactos() async => true;
  @override
  Future<void> pedirAvisosExactos() async {}

  @override
  Future<void> programarSemanal({
    required int id,
    required int diaSemana,
    required ClockTime hora,
    required String titulo,
    required String cuerpo,
    String? carga,
  }) async {
    veces++;
    final espera = compuerta;
    if (espera != null) await espera.future;
    programadas[id] = (diaSemana, hora);
  }

  @override
  Future<void> mostrar({
    required int id,
    required String titulo,
    required String cuerpo,
    bool privada = false,
  }) async {}

  @override
  Future<void> cancelar(int id) async => programadas.remove(id);
}

Future<void> _esperar() async {
  for (var i = 0; i < 30; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

RecordatorioSemanal _r(int dia, int h, int m) => RecordatorioSemanal(
  diaSemana: dia,
  hora: ClockTime(hour: h, minute: m),
  titulo: 't',
  cuerpo: 'c',
);

void main() {
  group('momentoSemanal', () {
    test('sin anticipación ni desfase deja el momento intacto', () {
      final m = momentoSemanal(
        diaSemana: DateTime.tuesday,
        hora: const ClockTime(hour: 7, minute: 30),
      );
      expect((m.diaSemana, m.hora), (2, const ClockTime(hour: 7, minute: 30)));
    });

    test('entrada 00:03 con 5 minutos de anticipación es el domingo 23:58', () {
      final m = momentoSemanal(
        diaSemana: DateTime.monday,
        hora: const ClockTime(hour: 0, minute: 3),
        anticipacion: const Duration(minutes: 5),
      );
      expect((m.diaSemana, m.hora), (7, const ClockTime(hour: 23, minute: 58)));
    });

    test(
      'teléfono adelantado 10 min: el aviso de las 07:55 suena a las 08:05',
      () {
        // desfase = servidor (07:30) − teléfono (07:40) = −10 min.
        final m = momentoSemanal(
          diaSemana: DateTime.wednesday,
          hora: const ClockTime(hour: 7, minute: 55),
          desfase: const Duration(minutes: -10),
        );
        expect((m.diaSemana, m.hora), (3, const ClockTime(hour: 8, minute: 5)));
      },
    );

    test('la compensación puede cambiar el día en ambos sentidos', () {
      // Teléfono atrasado 10 min (desfase +10): el aviso de 23:55 del viernes
      // debe sonar a las 23:45 del viernes; el de 00:03 del lunes, a las 23:53.
      final a = momentoSemanal(
        diaSemana: DateTime.monday,
        hora: const ClockTime(hour: 0, minute: 3),
        desfase: const Duration(minutes: 10),
      );
      expect((a.diaSemana, a.hora), (7, const ClockTime(hour: 23, minute: 53)));
      // Teléfono adelantado 10 min: el aviso del domingo 23:55 suena el lunes.
      final b = momentoSemanal(
        diaSemana: DateTime.sunday,
        hora: const ClockTime(hour: 23, minute: 55),
        desfase: const Duration(minutes: -10),
      );
      expect((b.diaSemana, b.hora), (1, const ClockTime(hour: 0, minute: 5)));
    });

    test('combina anticipación y desfase y da la vuelta a la semana', () {
      final m = momentoSemanal(
        diaSemana: DateTime.monday,
        hora: const ClockTime(hour: 0, minute: 3),
        anticipacion: const Duration(minutes: 5),
        desfase: const Duration(minutes: 20),
      );
      expect((m.diaSemana, m.hora), (7, const ClockTime(hour: 23, minute: 38)));
    });
  });

  group('ProgramadorRecordatorios', () {
    test('no duplica lo que ya programó', () async {
      final n = _Notificaciones();
      final p = ProgramadorRecordatorios(n);
      final deseados = {1001: _r(1, 7, 25), 1002: _r(2, 7, 25)};
      await p.aplicar(deseados);
      await p.aplicar(deseados);
      expect(n.veces, 2);
      await p.aplicar({1001: _r(1, 7, 35), 1002: _r(2, 7, 25)});
      expect(n.veces, 3);
      expect(n.programadas[1001], (1, const ClockTime(hour: 7, minute: 35)));
    });

    test('una ejecución nueva los reprograma con los mismos ids', () async {
      // Así los de una versión anterior (sin carga) reciben la suya.
      final n = _Notificaciones();
      final deseados = {1001: _r(1, 7, 25), 1002: _r(2, 7, 25)};
      await ProgramadorRecordatorios(n).aplicar(deseados);
      await ProgramadorRecordatorios(n).aplicar(deseados);
      expect(n.veces, 4);
      expect(n.programadas.keys, [1001, 1002]);
    });

    test('cerrar sesión durante una programación no deja avisos', () async {
      final n = _Notificaciones()..compuerta = Completer();
      final p = ProgramadorRecordatorios(n);
      final programando = p.aplicar({
        1001: _r(1, 7, 25),
        1002: _r(2, 7, 25),
        1003: _r(3, 7, 25),
      });
      await _esperar();
      expect(n.veces, 1); // detenida dentro del primer aviso

      final cancelando = p.cancelarTodo();
      n.compuerta!.complete();
      await Future.wait([programando, cancelando]);

      expect(n.programadas, isEmpty);
      expect(n.veces, 1); // los demás ni se intentaron

      // Una cuenta nueva programa de cero.
      n.compuerta = null;
      await p.aplicar({1001: _r(1, 7, 25)});
      expect(n.programadas.keys, [1001]);
    });

    test('una programación nueva reemplaza a la que sigue en curso', () async {
      final n = _Notificaciones()..compuerta = Completer();
      final p = ProgramadorRecordatorios(n);
      final vieja = p.aplicar({1001: _r(1, 7, 25), 1002: _r(2, 7, 25)});
      await _esperar();
      final nueva = p.aplicar({1001: _r(1, 7, 35), 1002: _r(2, 7, 35)});
      n.compuerta!.complete();
      await Future.wait([vieja, nueva]);
      expect(n.programadas[1001], (1, const ClockTime(hour: 7, minute: 35)));
      expect(n.programadas[1002], (2, const ClockTime(hour: 7, minute: 35)));
    });
  });

  group('sincronización con el desfase del reloj', () {
    late RelojDePrueba tel;

    Future<(ProviderContainer, _Notificaciones)> montar() async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final notis = _Notificaciones();
      final c = ProviderContainer(
        retry: reintentoLectura,
        overrides: [
          ...appOverrides(
            prefs: prefs,
            config: const AppConfig(apiBaseUrl: 'https://test.local/api'),
          ),
          apiTransportProvider.overrideWithValue(
            conEquipoAprobado(FakeApiBackend(latency: Duration.zero)),
          ),
          equipoDePrueba(),
          tokenStorageProvider.overrideWithValue(MemoryTokenStorage()),
          localNotificationsProvider.overrideWithValue(notis),
        ],
      );
      addTearDown(c.dispose);
      await c.read(authViewModelProvider.future);
      await c.read(authViewModelProvider.notifier).signIn('mgarcia', 'secreto');
      c.listen(recordatoriosSyncProvider, (_, _) {});
      await c.read(tramosReferenciaProvider.future);
      await c.read(recordatoriosViewModelProvider.future);
      await _esperar();
      return (c, notis);
    }

    void sincronizar() => tel.reloj.acceptSample(
      serverUtc: DateTime.utc(2026, 12, 8, 15),
      latency: Duration.zero,
      source: ServerTimeSource.httpDate,
    );

    test('con el teléfono adelantado el aviso se compensa', () async {
      tel = RelojDePrueba.instalar();
      tel.cambiarHoraTelefono(const Duration(minutes: 10));
      final (c, notis) = await montar();
      // Entrada 07:30 → aviso 07:25 en hora oficial = 07:35 en este teléfono.
      expect(notis.programadas[1001], (
        1,
        const ClockTime(hour: 7, minute: 35),
      ));
      expect(c.read(authViewModelProvider).value, isNotNull);
    });

    test(
      'solo se reprograma si el desfase cambió al menos un minuto',
      () async {
        tel = RelojDePrueba.instalar();
        final (_, notis) = await montar();
        expect(notis.programadas[1001], (
          1,
          const ClockTime(hour: 7, minute: 25),
        ));
        final base = notis.veces;

        // El teléfono se desvía 30 s: no cambia nada.
        tel.cambiarHoraTelefono(const Duration(seconds: 30));
        sincronizar();
        await _esperar();
        expect(notis.veces, base);
        expect(notis.programadas[1001], (
          1,
          const ClockTime(hour: 7, minute: 25),
        ));

        // Ahora el desfase acumulado es de 1 minuto 30 s: se reprograma.
        tel.cambiarHoraTelefono(const Duration(minutes: 1));
        sincronizar();
        await _esperar();
        expect(notis.veces, greaterThan(base));
        // desfase −90 s → −2 min (`round` aleja de cero los medios): el aviso
        // oficial de 07:25 se programa a las 07:27 del teléfono.
        expect(notis.programadas[1001], (
          1,
          const ClockTime(hour: 7, minute: 27),
        ));
        // Un solo aviso por día: ids estables, sin duplicados.
        expect(notis.programadas.length, 5);
      },
    );

    test('la hora de negocio sigue siendo la oficial', () async {
      tel = RelojDePrueba.instalar();
      tel.cambiarHoraTelefono(const Duration(minutes: 10));
      sincronizar();
      expect(BusinessClock.now(), DateTime(2026, 12, 8, 11));
    });
  });
}
