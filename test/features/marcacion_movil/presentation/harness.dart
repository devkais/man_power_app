import 'package:flutter_riverpod/misc.dart';
import 'package:man_power_app/core/storage/preferences.dart';
import 'package:man_power_app/features/asistencias/public/domain.dart';
import 'package:man_power_app/features/asistencias/public/providers.dart';
import 'package:man_power_app/features/auth/public/domain.dart';
import 'package:man_power_app/features/auth/public/providers.dart';
import 'package:man_power_app/features/marcacion_movil/presentation/marcacion_providers.dart';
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
  int consultas = 0;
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
      registrosDoble.consultas++;
      if (registrosDoble.fallo case final fallo?) throw fallo;
      return registros(periodo, registrosDoble.marcas);
    }),
    ...equipo.overrides,
  ];
}
