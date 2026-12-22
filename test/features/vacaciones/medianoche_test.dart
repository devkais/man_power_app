import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:man_power_app/app/bootstrap.dart';
import 'package:man_power_app/core/config/app_config.dart';
import 'package:man_power_app/core/utils/business_day.dart';
import 'package:man_power_app/features/auth/public/domain.dart';
import 'package:man_power_app/features/auth/public/providers.dart';
import 'package:man_power_app/features/vacaciones/domain/borrador_solicitud.dart';
import 'package:man_power_app/features/vacaciones/domain/vacaciones.dart';
import 'package:man_power_app/features/vacaciones/domain/vacaciones_repository.dart';
import 'package:man_power_app/features/vacaciones/presentation/anulacion_solicitud_view_model.dart';
import 'package:man_power_app/features/vacaciones/presentation/solicitud_vacaciones_view_model.dart';
import 'package:man_power_app/features/vacaciones/presentation/vacaciones_providers.dart';
import 'package:man_power_app/features/vacaciones/presentation/vacaciones_view_model.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/reloj_negocio.dart';

DiaSolicitud _dia(int dia) => DiaSolicitud(
  fecha: DateTime(2026, 12, dia),
  jornada: JornadaVacacion.completa,
);

SolicitudVacaciones _solicitud({
  int id = 7,
  EstadoSolicitud estado = EstadoSolicitud.pendiente,
  List<int> dias = const [9, 10],
}) {
  final d = [for (final x in dias) _dia(x)];
  return SolicitudVacaciones(
    id: id,
    cuentaId: 1,
    empleadoId: 1042,
    empleadoNombre: 'Mariana García',
    tipoVacacionId: 1,
    tipoVacacionCodigo: 'VA',
    tipoVacacionNombre: 'Vacación anual',
    descuentaSaldo: true,
    origen: OrigenSolicitud.solicitada,
    estado: estado,
    cantidadDias: totalDias(d),
    fechaDesde: d.first.fecha,
    fechaHasta: d.last.fecha,
    fechaCreacion: DateTime(2026, 12, 1),
    motivoSolicitud: 'Viaje familiar',
    dias: d,
  );
}

class _Repo implements VacacionesRepository {
  _Repo(this.solicitudes);
  List<SolicitudVacaciones> solicitudes;
  final escrituras = <String>[];

  @override
  Future<CuentaVacaciones?> obtenerCuenta() async => const CuentaVacaciones(
    cuentaId: 1,
    empleadoId: 1042,
    empleadoNombre: 'Mariana García',
    saldo: 10,
    saldoNegativo: false,
    deudaAnticipada: 0,
    totalAdquirido: 15,
    totalAjustes: 0,
  );

  @override
  Future<List<SolicitudVacaciones>> obtenerSolicitudes() async => solicitudes;

  @override
  Future<SolicitudVacaciones> solicitarVacaciones({
    required List<DiaSolicitud> dias,
    String? motivo,
  }) async {
    escrituras.add('nueva');
    return _solicitud(id: 99);
  }

  @override
  Future<SolicitudVacaciones> editarSolicitud(
    int id, {
    required List<DiaSolicitud> dias,
    String? motivo,
  }) async {
    escrituras.add('editar');
    return _solicitud(id: id);
  }

  @override
  Future<SolicitudVacaciones> anularSolicitud(
    int id, {
    required String motivo,
  }) async {
    escrituras.add('anular');
    return _solicitud(id: id, estado: EstadoSolicitud.anulada);
  }

  @override
  Future<SolicitudVacaciones> reprogramarSolicitud(
    int id, {
    required List<DiaSolicitud> dias,
    required String motivo,
  }) async {
    escrituras.add('reprogramar');
    return _solicitud(id: 100);
  }
}

class _AuthFijo extends AuthViewModel {
  _AuthFijo(this.usuario);
  final Usuario usuario;

  @override
  Future<Usuario?> build() async => usuario;
}

final _usuario = Usuario.fromJson({
  'id': 3,
  'nombre': 'Mariana',
  'apellido': 'García',
  'username': 'mgarcia',
  'rol': 'USUARIO',
  'estado': 'activo',
  'empleadoId': 1042,
  'roles': const <Object>[],
  'permisos': [for (final p in PermisoVacaciones.values) p.clave],
});

void main() {
  late RelojDePrueba tel;

  /// Martes 8 de diciembre, 23:58 en Bolivia (03:58 UTC del miércoles).
  setUp(
    () => tel = RelojDePrueba.instalar(
      telefono: DateTime.utc(2026, 12, 9, 3, 58),
    ),
  );

  Future<ProviderContainer> abrir(
    _Repo repo,
    FormularioSolicitud formulario,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final c = ProviderContainer(
      retry: (_, _) => null,
      overrides: [
        ...appOverrides(
          prefs: prefs,
          config: const AppConfig(apiBaseUrl: 'https://test.local/api'),
        ),
        vacacionesRepositoryProvider.overrideWithValue(repo),
        authViewModelProvider.overrideWith(() => _AuthFijo(_usuario)),
        usuarioActualProvider.overrideWithValue(_usuario),
      ],
    );
    addTearDown(c.dispose);
    c.listen(solicitudVacacionesViewModelProvider(formulario), (_, _) {});
    c.listen(contextoSolicitudProvider(formulario), (_, _) {});
    await c.read(vacacionesViewModelProvider.future);
    return c;
  }

  void pasarMedianoche(ProviderContainer c) {
    tel.avanzar(const Duration(minutes: 3)); // 00:01 del miércoles
    c.read(businessDayProvider.notifier).check();
  }

  test('nueva: pasa la medianoche, conserva lo elegido y revalida', () async {
    const nueva = (modo: ModoSolicitud.nueva, original: null);
    final repo = _Repo(const []);
    final c = await abrir(repo, nueva);
    final provider = solicitudVacacionesViewModelProvider(nueva);
    final vm = c.read(provider.notifier);
    expect(c.read(provider).borrador.inicio, DateTime(2026, 12, 8));
    vm.elegirJornada(JornadaVacacion.manana);
    final antes = c.read(provider).borrador;
    expect(c.read(contextoSolicitudProvider(nueva)).bloqueo, isNull);

    pasarMedianoche(c);

    final despues = c.read(provider).borrador;
    // Los límites de los selectores avanzan…
    expect(despues.hoy, DateTime(2026, 12, 9));
    expect(despues.primerDia, DateTime(2026, 12, 9));
    // …pero los días elegidos NO se cambian solos.
    expect(despues.inicio, antes.inicio);
    expect(despues.fin, antes.fin);
    expect(
      c.read(contextoSolicitudProvider(nueva)).bloqueo,
      BloqueoSolicitud.fechaPasada,
    );

    // Enviar con fechas pasadas no escribe nada.
    await vm.enviar('Viaje');
    expect(repo.escrituras, isEmpty);

    // El empleado elige otras fechas y ya puede enviar.
    vm.elegirRango(DateTime(2026, 12, 10), DateTime(2026, 12, 11));
    expect(c.read(contextoSolicitudProvider(nueva)).bloqueo, isNull);
    await vm.enviar('Viaje');
    expect(repo.escrituras, ['nueva']);
  });

  test('enviar revalida el día aunque nadie lo haya revisado aún', () async {
    const nueva = (modo: ModoSolicitud.nueva, original: null);
    final repo = _Repo(const []);
    final c = await abrir(repo, nueva);
    final vm = c.read(solicitudVacacionesViewModelProvider(nueva).notifier);
    // Pasa la medianoche sin que dispare el temporizador ni se llame a
    // `check()`: el formulario todavía cree que es martes.
    tel.avanzar(const Duration(minutes: 3));
    expect(
      c.read(solicitudVacacionesViewModelProvider(nueva)).borrador.hoy,
      DateTime(2026, 12, 8),
    );
    await vm.enviar('Viaje');
    expect(repo.escrituras, isEmpty);
    expect(
      c.read(contextoSolicitudProvider(nueva)).bloqueo,
      BloqueoSolicitud.fechaPasada,
    );
  });

  test(
    'editar: la vacación empieza a medianoche y ya no se puede guardar',
    () async {
      final original = _solicitud();
      final formulario = (modo: ModoSolicitud.editar, original: original);
      final repo = _Repo([original]);
      final c = await abrir(repo, formulario);
      final provider = solicitudVacacionesViewModelProvider(formulario);
      final vm = c.read(provider.notifier);
      expect(c.read(contextoSolicitudProvider(formulario)).bloqueo, isNull);
      final dias = c.read(provider).borrador.dias;

      pasarMedianoche(c);

      expect(
        c.read(contextoSolicitudProvider(formulario)).bloqueo,
        BloqueoSolicitud.yaIniciada,
      );
      expect(c.read(provider).borrador.dias, dias);
      await vm.enviar('otro motivo');
      expect(repo.escrituras, isEmpty);
    },
  );

  test('reprogramar: si la solicitud cambió de estado, se informa', () async {
    final original = _solicitud(
      estado: EstadoSolicitud.aprobada,
      dias: [14, 15],
    );
    final formulario = (modo: ModoSolicitud.reprogramar, original: original);
    final repo = _Repo([original]);
    final c = await abrir(repo, formulario);
    expect(c.read(contextoSolicitudProvider(formulario)).bloqueo, isNull);

    // Mientras el formulario estaba abierto, RR. HH. la anuló.
    repo.solicitudes = [
      _solicitud(estado: EstadoSolicitud.anulada, dias: [14, 15]),
    ];
    c.invalidate(vacacionesViewModelProvider);
    await c.read(vacacionesViewModelProvider.future);
    expect(
      c.read(contextoSolicitudProvider(formulario)).bloqueo,
      BloqueoSolicitud.noDisponible,
    );
    await c
        .read(solicitudVacacionesViewModelProvider(formulario).notifier)
        .enviar('Cambio de planes');
    expect(repo.escrituras, isEmpty);
  });

  test('anular: se revalida con el día y el estado de ahora', () async {
    final original = _solicitud();
    final repo = _Repo([original]);
    final c = await abrir(repo, (modo: ModoSolicitud.nueva, original: null));
    final anulacion = anulacionSolicitudViewModelProvider(original);
    c.listen(anulacion, (_, _) {});
    // Pasa la medianoche sin que nadie lo haya revisado.
    tel.avanzar(const Duration(minutes: 3));
    await c.read(anulacion.notifier).anular('Cambio de planes');
    expect(
      (c.read(anulacion) as EnvioRechazado).mensaje,
      contains('ya empezaron'),
    );
    expect(repo.escrituras, isEmpty);

    // Otra que RR. HH. rechazó mientras la hoja estaba abierta.
    final otra = _solicitud(id: 8, dias: [14, 15]);
    repo.solicitudes = [
      _solicitud(id: 8, estado: EstadoSolicitud.rechazada, dias: [14, 15]),
    ];
    c.invalidate(vacacionesViewModelProvider);
    await c.read(vacacionesViewModelProvider.future);
    final anulacionOtra = anulacionSolicitudViewModelProvider(otra);
    c.listen(anulacionOtra, (_, _) {});
    await c.read(anulacionOtra.notifier).anular('Cambio de planes');
    expect(
      (c.read(anulacionOtra) as EnvioRechazado).mensaje,
      contains('ya no se puede anular'),
    );
    expect(repo.escrituras, isEmpty);
  });

  test('editar solo el borrador no se reinicia con el cambio de día', () async {
    final original = _solicitud(dias: [14, 15]);
    final formulario = (modo: ModoSolicitud.editar, original: original);
    final c = await abrir(_Repo([original]), formulario);
    final provider = solicitudVacacionesViewModelProvider(formulario);
    c
        .read(provider.notifier)
        .elegirRango(DateTime(2026, 12, 16), DateTime(2026, 12, 17));
    pasarMedianoche(c);
    final b = c.read(provider).borrador;
    expect(b.inicio, DateTime(2026, 12, 16));
    expect(b.fin, DateTime(2026, 12, 17));
    expect(c.read(contextoSolicitudProvider(formulario)).bloqueo, isNull);
  });
}
