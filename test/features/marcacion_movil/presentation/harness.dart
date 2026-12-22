import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:man_power_app/core/storage/preferences.dart';
import 'package:man_power_app/core/theme/app_theme.dart';
import 'package:man_power_app/core/widgets/widgets.dart';
import 'package:man_power_app/features/asistencias/public/domain.dart';
import 'package:man_power_app/features/asistencias/public/providers.dart';
import 'package:man_power_app/features/auth/public/domain.dart';
import 'package:man_power_app/features/auth/public/providers.dart';
import 'package:man_power_app/features/marcacion_movil/presentation/marcacion_providers.dart';
import 'package:man_power_app/features/marcacion_movil/presentation/marcar_asistencia_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../support/fake_device_services.dart';
import '../dobles.dart';

const conEmpleado = Usuario(
  id: 1,
  nombre: 'Mariana',
  username: 'mgarcia',
  rol: 'EMPLEADO',
  estado: 'ACTIVO',
  empleadoId: 1042,
);

const sinEmpleado = Usuario(
  id: 2,
  nombre: 'Sin',
  username: 'sinempleado',
  rol: 'EMPLEADO',
  estado: 'ACTIVO',
);

class AuthFija extends AuthViewModel {
  AuthFija(this.usuario);
  final Usuario? usuario;

  @override
  Future<Usuario?> build() async => usuario;
}

/// El historial que consulta la comprobación y lo que se invalida después.
class Registros {
  List<Marcacion> marcas = [];
  Object? fallo;
  bool completo = true;
  int consultas = 0;

  /// Periodos pedidos, en orden.
  final periodos = <PeriodoAsistencia>[];

  /// Retiene las respuestas.
  Completer<void>? espera;
}

/// Marcación con repositorio y equipo de prueba, sin red ni plugins.
Future<List<Override>> overridesMarcacion({
  required RepositorioDoble repositorio,
  required FakeDeviceServices equipo,
  Usuario usuario = conEmpleado,
  Registros? historial,
}) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final registrosDoble = historial ?? Registros();
  return [
    sharedPreferencesProvider.overrideWithValue(prefs),
    authViewModelProvider.overrideWith(() => AuthFija(usuario)),
    marcacionRepositoryProvider.overrideWithValue(repositorio),
    registrosPeriodoProvider.overrideWith((ref, periodo) async {
      registrosDoble
        ..consultas += 1
        ..periodos.add(periodo);
      await registrosDoble.espera?.future;
      if (registrosDoble.fallo case final fallo?) throw fallo;
      return registros(
        periodo,
        registrosDoble.marcas,
        completo: registrosDoble.completo,
      );
    }),
    ...equipo.overrides,
  ];
}

/// Monta la app de prueba con la hoja abierta sobre una página vacía.
Future<void> abrirHoja(
  WidgetTester tester, {
  required RepositorioDoble repo,
  required FakeDeviceServices equipo,
  Usuario usuario = conEmpleado,
  Registros? historial,
  ThemeMode tema = ThemeMode.light,
  double escala = 1,
  Size pantalla = const Size(360, 640),
}) async {
  tester.view.physicalSize = pantalla * tester.view.devicePixelRatio;
  addTearDown(tester.view.reset);
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      const FakeAccessibilityFeatures(disableAnimations: true);
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
  await tester.pumpWidget(
    ProviderScope(
      retry: (_, _) => null,
      overrides: await overridesMarcacion(
        repositorio: repo,
        equipo: equipo,
        usuario: usuario,
        historial: historial,
      ),
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light,
        darkTheme: AppTheme.dark,
        themeMode: tema,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(escala)),
          child: child!,
        ),
        home: const Scaffold(key: Key('debajo')),
      ),
    ),
  );
  await reabrirHoja(tester);
}

Future<void> reabrirHoja(WidgetTester tester) async {
  unawaited(
    showAppBottomSheet<void>(
      tester.element(find.byKey(const Key('debajo'))),
      builder: (_) => const MarcarAsistenciaSheet(),
    ),
  );
  await tester.pump();
  // Entra la hoja, llega el contexto y se ajusta su altura.
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pump(const Duration(milliseconds: 300));
}
