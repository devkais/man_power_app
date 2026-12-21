import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/network_providers.dart';
import '../data/api_vacaciones_repository.dart';
import '../domain/vacaciones_repository.dart';

final vacacionesRepositoryProvider = Provider<VacacionesRepository>(
  (ref) => ApiVacacionesRepository(ref.watch(apiClientProvider)),
);

/// Último departamento conocido del empleado, tomado de su historial cuando
/// otra pantalla lo carga. El encabezado lo usa sin provocar esa descarga.
class DepartamentoController extends Notifier<String?> {
  @override
  String? build() {
    ref.watch(sesionIdProvider);
    return null;
  }

  void set(String? departamento) => state = departamento;
}

final departamentoProvider =
    NotifierProvider.autoDispose<DepartamentoController, String?>(
      DepartamentoController.new,
    );
