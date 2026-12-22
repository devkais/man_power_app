import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:man_power_app/core/network/api_exception.dart';
import 'package:man_power_app/core/network/network_providers.dart';
import 'package:man_power_app/core/storage/token_storage.dart';
import 'package:man_power_app/core/utils/business_clock.dart';
import 'package:man_power_app/features/asistencias/presentation/asistencias_providers.dart';

void main() {
  setUp(() {
    BusinessClock.nowUtc = () => DateTime.utc(2026, 12, 9, 15); // 11:00 BO
  });

  test('por defecto es el mes en curso hasta hoy', () {
    final c = ProviderContainer(retry: reintentoLectura);
    addTearDown(c.dispose);
    final p = c.read(periodoMesActualProvider);
    expect(p.inicio, DateTime(2026, 12));
    expect(p.fin, DateTime(2026, 12, 9));
  });

  test('un mes anterior se consulta completo', () {
    final c = ProviderContainer(retry: reintentoLectura);
    addTearDown(c.dispose);
    c.read(mesAsistenciasProvider.notifier).elegir(DateTime(2026, 2));
    final p = c.read(periodoMesActualProvider);
    expect(p.inicio, DateTime(2026, 2));
    expect(p.fin, DateTime(2026, 2, 28));
  });

  test('elegir el mes actual vuelve al predeterminado', () {
    final c = ProviderContainer(retry: reintentoLectura);
    addTearDown(c.dispose);
    final notifier = c.read(mesAsistenciasProvider.notifier);
    notifier.elegir(DateTime(2026, 11));
    notifier.elegir(DateTime(2026, 12));
    expect(c.read(mesAsistenciasProvider), isNull);
  });

  test('una nueva sesión vuelve al mes en curso', () {
    final c = ProviderContainer(
      retry: reintentoLectura,
      overrides: [tokenStorageProvider.overrideWithValue(MemoryTokenStorage())],
    );
    addTearDown(c.dispose);
    c.read(sessionTokenProvider.notifier).iniciar('a');
    c.read(mesAsistenciasProvider.notifier).elegir(DateTime(2026, 10));
    expect(c.read(periodoMesActualProvider).inicio, DateTime(2026, 10));
    c.read(sessionTokenProvider.notifier).iniciar('b');
    expect(c.read(periodoMesActualProvider).inicio, DateTime(2026, 12));
  });

  test('ofrece los 12 meses, cruzando el año', () {
    final meses = mesesDisponibles(DateTime(2026, 3, 5));
    expect(meses, hasLength(12));
    expect(meses.first, DateTime(2026, 3));
    expect(meses.last, DateTime(2025, 4));
  });
}
