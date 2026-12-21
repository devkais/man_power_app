import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:man_power_app/core/notifications/local_notifications.dart';
import 'package:man_power_app/core/storage/preferences.dart';
import 'package:man_power_app/features/perfil/presentation/recordatorios_view_model.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Notificaciones con el permiso de alarmas exactas controlado por la prueba.
class _Notificaciones extends SilentLocalNotifications {
  _Notificaciones({required this.exactos});

  bool exactos;
  int pedidos = 0;

  @override
  Future<bool> avisosExactos() async => exactos;

  @override
  Future<void> pedirAvisosExactos() async => pedidos++;
}

Future<(ProviderContainer, RecordatoriosViewModel)> _vm(
  _Notificaciones notis,
) async {
  // Entrada activada, almuerzo desactivado, vacaciones activado.
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final container = ProviderContainer(
    retry: (_, _) => null,
    overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
      localNotificationsProvider.overrideWithValue(notis),
    ],
  );
  addTearDown(container.dispose);
  container.listen(avisosPuedenRetrasarseProvider, (_, _) {});
  await container.read(recordatoriosViewModelProvider.future);
  return (container, container.read(recordatoriosViewModelProvider.notifier));
}

void main() {
  test(
    'activar un recordatorio con hora sin alarmas exactas pide permiso',
    () async {
      final notis = _Notificaciones(exactos: false);
      final (container, vm) = await _vm(notis);

      expect(await vm.cambiarAlmuerzo(true), isTrue);
      expect(
        container.read(recordatoriosViewModelProvider).value!.almuerzo,
        isTrue,
      );
      // Desactivar o el recordatorio de vacaciones (sin hora) no lo piden.
      expect(await vm.cambiarAlmuerzo(false), isFalse);
      expect(await vm.cambiarEstadoVacaciones(true), isFalse);

      await vm.pedirAvisosExactos();
      expect(notis.pedidos, 1);
    },
  );

  test('con alarmas exactas no se pide permiso', () async {
    final (_, vm) = await _vm(_Notificaciones(exactos: true));
    expect(await vm.cambiarEntradaManana(true), isFalse);
  });

  test('el aviso de retraso solo aparece con recordatorios con hora', () async {
    final (container, vm) = await _vm(_Notificaciones(exactos: false));
    await container.read(avisosExactosProvider.future);
    expect(container.read(avisosPuedenRetrasarseProvider), isTrue);

    await vm.cambiarEntradaManana(false);
    expect(container.read(avisosPuedenRetrasarseProvider), isFalse);
  });
}
