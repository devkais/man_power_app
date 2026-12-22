import 'package:flutter_riverpod/misc.dart';
import 'package:man_power_app/features/auth/domain/registro_equipo.dart';
import 'package:man_power_app/features/auth/presentation/auth_view_model.dart';

import 'fake_api_backend.dart';

/// `installationId` del celular de las pruebas que inician sesión.
const equipoDePruebaId = '1b4e28ba-2fa1-4d3b-a3f5-000000000001';

class FakeEquipoRepository implements EquipoRepository {
  @override
  Future<RegistroEquipo> obtenerRegistro() async => const RegistroEquipo(
    installationId: equipoDePruebaId,
    plataforma: PlataformaMovil.android,
    appVersion: '1.0.7',
    clavePublica: 'a2V5',
  );
}

/// Sustituye al canal nativo y al almacenamiento seguro en las pruebas que
/// inician sesión. El backend debe tener el celular aprobado
/// ([conEquipoAprobado]).
Override equipoDePrueba() =>
    equipoRepositoryProvider.overrideWithValue(FakeEquipoRepository());

/// [backend] con el celular de pruebas aprobado para [username].
FakeApiBackend conEquipoAprobado(
  FakeApiBackend backend, {
  String username = 'mgarcia',
}) => backend..auth.aprobar(username, equipoDePruebaId);
