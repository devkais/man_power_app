import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:man_power_app/app/avisos/anunciar_vacaciones.dart';
import 'package:man_power_app/app/bootstrap.dart';
import 'package:man_power_app/core/config/app_config.dart';
import 'package:man_power_app/core/network/api_exception.dart';
import 'package:man_power_app/core/network/network_providers.dart';
import 'package:man_power_app/core/notifications/local_notifications.dart';
import 'package:man_power_app/core/storage/token_storage.dart';
import 'package:man_power_app/core/utils/business_clock.dart';
import 'package:man_power_app/features/auth/public/providers.dart';
import 'package:man_power_app/features/avisos/presentation/avisos_providers.dart';
import 'package:man_power_app/features/perfil/presentation/recordatorios_view_model.dart';
import 'package:man_power_app/features/vacaciones/domain/vacaciones.dart';
import 'package:man_power_app/features/vacaciones/presentation/cambios_vacaciones_providers.dart';
import 'package:man_power_app/features/vacaciones/presentation/vacaciones_view_model.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/fake_api_backend.dart';
import '../../support/fake_equipo.dart';

import 'package:man_power_app/core/utils/clock_time.dart';

class _Notificaciones implements LocalNotifications {
  @override
  Stream<String> get pulsaciones => const Stream.empty();

  final mostradas = <(String, String, bool)>[];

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
  }) async {}
  @override
  Future<void> mostrar({
    required int id,
    required String titulo,
    required String cuerpo,
    bool privada = false,
  }) async => mostradas.add((titulo, cuerpo, privada));
  @override
  Future<void> cancelar(int id) async {}
}

Future<void> _esperar() async {
  for (var i = 0; i < 20; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

/// App con sesión iniciada sobre [prefs] (compartidas entre "arranques").
Future<ProviderContainer> _arrancar(
  SharedPreferences prefs,
  FakeApiBackend backend,
  _Notificaciones notis, {
  bool enPantalla = false,
}) async {
  final container = ProviderContainer(
    retry: reintentoLectura,
    overrides: [
      ...appOverrides(
        prefs: prefs,
        config: const AppConfig(apiBaseUrl: 'https://test.local/api'),
      ),
      apiTransportProvider.overrideWithValue(conEquipoAprobado(backend)),
      equipoDePrueba(),
      tokenStorageProvider.overrideWithValue(MemoryTokenStorage()),
      localNotificationsProvider.overrideWithValue(notis),
      appEnPantallaProvider.overrideWithValue(() => enPantalla),
    ],
  );
  await container.read(authViewModelProvider.future);
  await container
      .read(authViewModelProvider.notifier)
      .signIn('mgarcia', 'secreto');
  container.listen(anunciarVacacionesProvider, (_, _) {});
  container.listen(avisosProvider, (_, _) {});
  await container.read(recordatoriosViewModelProvider.future);
  await container.read(vacacionesViewModelProvider.future);
  await _esperar();
  return container;
}

void main() {
  setUp(() {
    BusinessClock.nowUtc = () => DateTime.utc(2026, 12, 8, 15);
    SharedPreferences.setMockInitialValues({});
  });

  test('aprobada fuera de la app: aviso en la bandeja y notificación '
      'privada sin quién resolvió', () async {
    final prefs = await SharedPreferences.getInstance();
    final backend = FakeApiBackend(latency: Duration.zero);
    final notis = _Notificaciones();
    final c = await _arrancar(prefs, backend, notis);
    addTearDown(c.dispose);

    // Primera carga: solo punto de partida.
    expect(c.read(cambiosVacacionesProvider), isEmpty);

    backend.resolverSolicitud(25, 'APROBADA');
    c.invalidate(vacacionesViewModelProvider);
    await c.read(vacacionesViewModelProvider.future);
    await _esperar();

    final avisos = c.read(avisosProvider);
    expect(avisos.single.frase, '¡Aprobaron tu solicitud de vacaciones!');
    expect(avisos.single.id, 'vacaciones:solicitud-25-APROBADA:0');
    final (titulo, cuerpo, privada) = notis.mostradas.single;
    expect(titulo, 'Solicitud #25 aprobada');
    expect(privada, isTrue);
    expect(cuerpo, isNot(contains('Recursos Humanos')));
  });

  test('con la app en pantalla habla la mascota (sin notificación)', () async {
    final prefs = await SharedPreferences.getInstance();
    final backend = FakeApiBackend(latency: Duration.zero);
    final notis = _Notificaciones();
    final c = await _arrancar(prefs, backend, notis, enPantalla: true);
    addTearDown(c.dispose);

    backend.resolverSolicitud(25, 'RECHAZADA');
    c.invalidate(vacacionesViewModelProvider);
    await c.read(vacacionesViewModelProvider.future);
    await _esperar();

    expect(
      c.read(avisosProvider).single.frase,
      'Tu solicitud #25 no fue aprobada',
    );
    expect(notis.mostradas, isEmpty);
    expect(c.read(cambiosVacacionesProvider).single.notificado, isTrue);
  });

  test('un estado desconocido no se anuncia ni repite el anterior', () async {
    final prefs = await SharedPreferences.getInstance();
    final backend = FakeApiBackend(latency: Duration.zero);
    final notis = _Notificaciones();
    final c = await _arrancar(prefs, backend, notis);
    addTearDown(c.dispose);

    for (final estado in ['APROBADA', 'EN_TRAMITE', 'APROBADA']) {
      backend.resolverSolicitud(25, estado);
      c.invalidate(vacacionesViewModelProvider);
      await c.read(vacacionesViewModelProvider.future);
      await _esperar();
    }
    expect(notis.mostradas.single.$1, 'Solicitud #25 aprobada');
    expect(c.read(cambiosVacacionesProvider), hasLength(1));
  });

  test('un error de carga no cuenta como cero solicitudes', () async {
    final prefs = await SharedPreferences.getInstance();
    final backend = FakeApiBackend(latency: Duration.zero);
    final notis = _Notificaciones();
    final c = await _arrancar(prefs, backend, notis);
    addTearDown(c.dispose);

    backend.fallarSolicitudes = true;
    c.invalidate(vacacionesViewModelProvider);
    c.listen(vacacionesViewModelProvider, (_, _) {});
    await _esperar();
    expect(c.read(vacacionesViewModelProvider).hasError, isTrue);
    await _esperar();

    // Vuelve: nada se tomó como "nueva" ni cambió.
    backend.fallarSolicitudes = false;
    c.invalidate(vacacionesViewModelProvider);
    await c.read(vacacionesViewModelProvider.future);
    await _esperar();
    expect(c.read(cambiosVacacionesProvider), isEmpty);
    expect(notis.mostradas, isEmpty);
  });

  test('tras cerrar la app: el aviso sigue, ya hablado no se repite y '
      'no se vuelve a notificar', () async {
    final prefs = await SharedPreferences.getInstance();
    final backend = FakeApiBackend(latency: Duration.zero);
    final notis = _Notificaciones();
    final c1 = await _arrancar(prefs, backend, notis);
    backend.resolverSolicitud(25, 'APROBADA');
    c1.invalidate(vacacionesViewModelProvider);
    await c1.read(vacacionesViewModelProvider.future);
    await _esperar();
    final id = c1.read(avisosProvider).single.id;
    c1.read(estadosAvisosProvider.notifier).marcarHablado(id);
    c1.dispose();

    final c2 = await _arrancar(prefs, backend, notis);
    addTearDown(c2.dispose);
    expect(c2.read(avisosProvider).single.id, id);
    expect(c2.read(estadosAvisosProvider.notifier).de(id).hablado, isTrue);
    expect(notis.mostradas, hasLength(1));
    expect(
      c2.read(vacacionesViewModelProvider).value!.porId(25)!.estado,
      EstadoSolicitud.aprobada,
    );
  });

  test('otra cuenta no ve los avisos ni estados de la primera', () async {
    final prefs = await SharedPreferences.getInstance();
    final backend = FakeApiBackend(latency: Duration.zero);
    final notis = _Notificaciones();
    final c = await _arrancar(prefs, backend, notis);
    addTearDown(c.dispose);
    backend.resolverSolicitud(25, 'APROBADA');
    c.invalidate(vacacionesViewModelProvider);
    await c.read(vacacionesViewModelProvider.future);
    await _esperar();
    final id = c.read(avisosProvider).single.id;
    c.read(estadosAvisosProvider.notifier).descartar(id);

    // Otra cuenta (id distinto) en el mismo teléfono: registros separados.
    final usuarioId = c.read(authViewModelProvider).value!.id;
    expect(prefs.getString('avisos-estados-v1-$usuarioId'), isNotNull);
    expect(prefs.getString('avisos-estados-v1-${usuarioId + 1}'), isNull);
    expect(prefs.getString('vacaciones-registro-v1-${usuarioId + 1}'), isNull);
  });

  test('la víspera de unas vacaciones aprobadas avisa que empiezan', () async {
    final prefs = await SharedPreferences.getInstance();
    final backend = FakeApiBackend(latency: Duration.zero);
    final notis = _Notificaciones();
    backend.resolverSolicitud(25, 'APROBADA');
    // La #25 empieza en 20 días (lunes 28): el domingo 27 es la víspera.
    BusinessClock.nowUtc = () => DateTime.utc(2026, 12, 27, 15);
    final c = await _arrancar(prefs, backend, notis);
    addTearDown(c.dispose);

    final aviso = c
        .read(avisosProvider)
        .singleWhere((a) => a.evento.startsWith('inicio-25'));
    expect(aviso.frase, '¡Mañana empiezan tus vacaciones!');
    expect(aviso.vence, DateTime(2026, 12, 28));
  });

  test('si empiezan el lunes, el viernes ya avisa "el lunes"', () async {
    final prefs = await SharedPreferences.getInstance();
    final backend = FakeApiBackend(latency: Duration.zero);
    backend.resolverSolicitud(25, 'APROBADA');
    BusinessClock.nowUtc = () => DateTime.utc(2026, 12, 25, 15);
    final c = await _arrancar(prefs, backend, _Notificaciones());
    addTearDown(c.dispose);
    expect(
      c.read(avisosProvider).map((a) => a.frase),
      contains('¡El lunes empiezan tus vacaciones!'),
    );
  });
}
