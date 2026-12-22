import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:man_power_app/app/bootstrap.dart';
import 'package:man_power_app/core/config/app_config.dart';
import 'package:man_power_app/core/network/api_exception.dart';
import 'package:man_power_app/core/network/network_providers.dart';
import 'package:man_power_app/core/notifications/local_notifications.dart';
import 'package:man_power_app/core/storage/token_storage.dart';
import 'package:man_power_app/features/asistencias/presentation/asistencias_providers.dart';
import 'package:man_power_app/features/auth/public/providers.dart';
import 'package:man_power_app/features/perfil/presentation/recordatorios_view_model.dart';
import 'package:man_power_app/app/avisos/anunciar_vacaciones.dart';
import 'package:man_power_app/features/perfil/presentation/recordatorios_sync.dart';
import 'package:man_power_app/features/vacaciones/presentation/vacaciones_view_model.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/fake_api_backend.dart';
import '../../support/fake_equipo.dart';
import '../../support/reloj_negocio.dart';

import 'package:man_power_app/core/utils/clock_time.dart';

/// Registra lo que la app programa o muestra.
class _Notificaciones implements LocalNotifications {
  @override
  Stream<String> get pulsaciones => const Stream.empty();

  final programadas = <int, (int, ClockTime, String)>{};
  final mostradas = <String>[];

  @override
  Future<bool> pedirPermiso() async => true;

  bool exactos = true;

  @override
  Future<bool> avisosExactos() async => exactos;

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
    cargas.add(carga);
    programadas[id] = (diaSemana, hora, titulo);
  }

  int veces = 0;
  final cargas = <String?>{};

  @override
  Future<void> mostrar({
    required int id,
    required String titulo,
    required String cuerpo,
    bool privada = false,
  }) async => mostradas.add(titulo);

  @override
  Future<void> cancelar(int id) async => programadas.remove(id);
}

Future<void> _esperar() async {
  for (var i = 0; i < 20; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  test('programa entrada y almuerzo y avisa cambios de vacaciones', () async {
    RelojDePrueba.instalar();
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final backend = FakeApiBackend(latency: Duration.zero);
    final notis = _Notificaciones();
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
      ],
    );
    addTearDown(container.dispose);

    await container.read(authViewModelProvider.future);
    await container
        .read(authViewModelProvider.notifier)
        .signIn('mgarcia', 'secreto');

    container.listen(recordatoriosSyncProvider, (_, _) {});
    container.listen(anunciarVacacionesProvider, (_, _) {});
    await container.read(tramosReferenciaProvider.future);
    await container.read(recordatoriosViewModelProvider.future);
    await container.read(vacacionesViewModelProvider.future);
    await _esperar();

    // Entrada 07:30 → aviso 07:25 de lunes a viernes; almuerzo apagado.
    final entradas = notis.programadas.values
        .where((p) => p.$3.startsWith('Tu jornada'))
        .toList();
    expect(entradas.map((p) => p.$1), [1, 2, 3, 4, 5]);
    expect(entradas.first.$2, const ClockTime(hour: 7, minute: 25));
    expect(
      notis.programadas.values.where((p) => p.$3 == 'Hora de almuerzo'),
      isEmpty,
    );

    await container
        .read(recordatoriosViewModelProvider.notifier)
        .actualizar((r) => r.copyWith(almuerzo: true));
    await _esperar();
    final almuerzos = notis.programadas.values
        .where((p) => p.$3 == 'Hora de almuerzo')
        .toList();
    expect(almuerzos, hasLength(5));
    expect(almuerzos.first.$2, const ClockTime(hour: 12, minute: 0));

    // Todos llevan la cuenta: al pulsarlos solo abren Marcar para ella.
    expect(notis.cargas, {'asistencia:3'});

    // La primera carga solo guarda los estados; un cambio posterior avisa.
    expect(notis.mostradas, isEmpty);
    await container
        .read(vacacionesViewModelProvider.notifier)
        .anularSolicitud(25, motivo: 'Cambio de planes');
    await _esperar();
    expect(notis.mostradas, ['Solicitud #25 anulada']);
  });

  test('al conceder alarmas exactas se reprograman los avisos', () async {
    RelojDePrueba.instalar();
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final notis = _Notificaciones()..exactos = false;
    final container = ProviderContainer(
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
    addTearDown(container.dispose);
    await container.read(authViewModelProvider.future);
    await container
        .read(authViewModelProvider.notifier)
        .signIn('mgarcia', 'secreto');
    container.listen(recordatoriosSyncProvider, (_, _) {});
    await container.read(tramosReferenciaProvider.future);
    await container.read(recordatoriosViewModelProvider.future);
    expect(await container.read(avisosExactosProvider.future), isFalse);
    await _esperar();
    final antes = notis.veces;
    expect(antes, greaterThan(0));

    // El usuario vuelve del ajuste con el permiso concedido.
    notis.exactos = true;
    container.invalidate(avisosExactosProvider);
    expect(await container.read(avisosExactosProvider.future), isTrue);
    await _esperar();
    expect(notis.veces, greaterThan(antes));
  });
}
