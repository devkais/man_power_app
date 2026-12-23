import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:man_power_app/core/network/api_exception.dart';
import 'package:man_power_app/core/network/network_providers.dart';
import 'package:man_power_app/core/theme/app_theme.dart';
import 'package:man_power_app/core/utils/business_day.dart';
import 'package:man_power_app/features/avisos/presentation/avisos_providers.dart';
import 'package:man_power_app/features/avisos/presentation/widgets/ejecutar_accion_aviso.dart';
import 'package:man_power_app/features/avisos/presentation/widgets/mascota_flotante.dart';
import 'package:man_power_app/shared/domain/avisos/aviso.dart';
import 'package:man_power_app/shared/presentation/mascota/globo_mascota.dart';
import 'package:man_power_app/shared/presentation/mascota/mascota_avatar.dart';

import '../../support/reloj_negocio.dart';

final _creado = DateTime(2026, 12, 10);

Aviso _aviso(
  String evento, {
  NivelAviso nivel = NivelAviso.normal,
  String? frase,
  DateTime? vence,
  DateTime? creado,
}) => Aviso(
  fuente: 'prueba',
  evento: evento,
  nivel: nivel,
  tono: TonoAviso.exito,
  frase: frase ?? 'Frase $evento',
  titulo: 'Título $evento',
  creado: creado ?? _creado,
  vence: vence,
  accion: AbrirSolicitud(evento.length),
);

/// Fuente de prueba: la lista se puede cambiar durante la prueba.
final _fuente = NotifierProvider<_Fuente, List<Aviso>>(_Fuente.new);

class _Fuente extends Notifier<List<Aviso>> {
  @override
  List<Aviso> build() => const [];

  set valor(List<Aviso> v) => state = v;
}

late List<AccionAviso> _acciones;

Future<ProviderContainer> _montar(
  WidgetTester tester, {
  List<Aviso> avisos = const [],
  bool visible = true,
}) async {
  _acciones = [];
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      const FakeAccessibilityFeatures(disableAnimations: true);
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
  final container = ProviderContainer(
    retry: reintentoLectura,
    overrides: [
      sesionIdProvider.overrideWithValue(1),
      businessDayProvider.overrideWith(DiaDeNegocioSinTemporizador.new),
      fuentesDeAvisosProvider.overrideWithValue([_fuente]),
      ejecutarAccionAvisoProvider.overrideWithValue(
        (_, accion) => _acciones.add(accion),
      ),
    ],
  );
  addTearDown(container.dispose);
  container.read(_fuente.notifier).valor = avisos;
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomRight,
            child: MascotaFlotante(semilla: 'kais-usuario-1', visible: visible),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
  return container;
}

/// Deja vencer la nube y el regreso a reposo (sin timers pendientes).
Future<void> _esperarCierre(WidgetTester tester) async {
  await tester.pump(MascotaFlotante.duracionNube);
  await tester.pump(const Duration(seconds: 2));
}

void main() {
  test('orden: nivel, vencimiento, más reciente e id', () {
    final avisos = [
      _aviso('c', creado: DateTime(2026, 12, 1)),
      _aviso('info', nivel: NivelAviso.informativo),
      _aviso('vence', vence: DateTime(2026, 12, 20)),
      _aviso('critico', nivel: NivelAviso.critico),
      _aviso('b', creado: DateTime(2026, 12, 5)),
      _aviso('a', creado: DateTime(2026, 12, 5)),
    ]..sort(compararAvisos);
    expect(avisos.map((a) => a.evento), [
      'critico',
      'vence',
      'a',
      'b',
      'c',
      'info',
    ]);
  });

  testWidgets('dice el aviso más importante y la nube abre ese aviso', (
    tester,
  ) async {
    final c = await _montar(
      tester,
      avisos: [
        _aviso('normal', frase: 'Hay una nueva versión'),
        _aviso(
          'importante',
          nivel: NivelAviso.importante,
          frase: '¡Aprobaron!',
        ),
      ],
    );
    expect(find.text('¡Aprobaron!'), findsOneWidget);
    expect(find.text('Hay una nueva versión'), findsNothing);
    expect(find.text('2'), findsOneWidget);

    await tester.tap(find.text('¡Aprobaron!'));
    await tester.pump();
    expect(_acciones, [const AbrirSolicitud('importante'.length)]);
    expect(c.read(avisosNoLeidosProvider), 1);
    expect(find.text('¡Aprobaron!'), findsNothing);
    await _esperarCierre(tester);
  });

  testWidgets('habla en un globo encima de su cara', (tester) async {
    await _montar(tester, avisos: [_aviso('uno')]);
    final globo = tester.getRect(find.byType(GloboMascota));
    final cara = tester.getRect(find.byType(MascotaAvatar));
    expect(globo.bottom, lessThanOrEqualTo(cara.top));
    expect(
      globo.right - FormaGlobo.margen,
      inInclusiveRange(cara.left, cara.right),
    );
    await _esperarCierre(tester);
    expect(find.byType(GloboMascota), findsNothing);
  });

  testWidgets('habla una sola vez por visita', (tester) async {
    final c = await _montar(tester, avisos: [_aviso('uno')]);
    expect(find.text('Frase uno'), findsOneWidget);
    await _esperarCierre(tester);
    expect(find.text('Frase uno'), findsNothing);

    c.read(_fuente.notifier).valor = [_aviso('uno'), _aviso('dos')];
    await tester.pump();
    await tester.pump();
    expect(find.text('Frase dos'), findsNothing);
    expect(find.text('2'), findsOneWidget);

    // Una nueva visita permite hablar del aviso que aún no dijo.
    c.read(nubeProvider.notifier).nuevaVisita();
    c.read(_fuente.notifier).valor = [_aviso('dos'), _aviso('uno')];
    await tester.pump();
    await tester.pump();
    expect(find.text('Frase dos'), findsOneWidget);
    await _esperarCierre(tester);
  });

  testWidgets('un aviso importante que llega después lo dice igual', (
    tester,
  ) async {
    final c = await _montar(tester, avisos: [_aviso('uno')]);
    await _esperarCierre(tester);

    // P. ej. la versión nueva encontrada mientras usas la app.
    c.read(_fuente.notifier).valor = [
      _aviso('uno'),
      _aviso('version', nivel: NivelAviso.importante),
    ];
    await tester.pump();
    await tester.pump();
    expect(find.text('Frase version'), findsOneWidget);
    await _esperarCierre(tester);
  });

  testWidgets('si la frase no cabe completa, no habla y queda el contador', (
    tester,
  ) async {
    await _montar(tester, avisos: [_aviso('largo', frase: 'palabra ' * 60)]);
    expect(find.textContaining('palabra'), findsNothing);
    expect(find.text('1'), findsOneWidget);
  });

  testWidgets('la cara abre la bandeja y ahí se descarta', (tester) async {
    final c = await _montar(tester, avisos: [_aviso('uno')]);
    await tester.tap(
      find.bySemanticsLabel(RegExp('Asistente de KAIS, 1 aviso sin leer')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Avisos'), findsOneWidget);
    expect(find.text('Título uno'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Descartar aviso'));
    await tester.pumpAndSettle();
    expect(find.text('Título uno'), findsNothing);
    expect(
      find.text('Todo al día. Te aviso cuando haya novedades.'),
      findsOneWidget,
    );
    expect(c.read(avisosNoLeidosProvider), 0);
    await _esperarCierre(tester);
  });

  testWidgets('oculta no muestra nada ni gasta la visita', (tester) async {
    final c = await _montar(tester, avisos: [_aviso('uno')], visible: false);
    expect(find.byType(MascotaFlotante), findsOneWidget);
    expect(find.text('Frase uno'), findsNothing);
    expect(c.read(nubeProvider.notifier).candidato()?.evento, 'uno');
  });

  test('un aviso vencido no aparece', () {
    final c = ProviderContainer(
      retry: reintentoLectura,
      overrides: [
        sesionIdProvider.overrideWithValue(1),
        businessDayProvider.overrideWith(DiaDeNegocioSinTemporizador.new),
        fuentesDeAvisosProvider.overrideWithValue([_fuente]),
      ],
    );
    addTearDown(c.dispose);
    c.read(_fuente.notifier).valor = [
      _aviso('viejo', vence: DateTime(2020)),
      _aviso('vigente'),
    ];
    expect(c.read(avisosProvider).map((a) => a.evento), ['vigente']);
  });
}
