import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/storage/preferences.dart';
import '../data/local_perfil_repository.dart';
import '../domain/perfil_repository.dart';

final perfilRepositoryProvider = Provider<PerfilRepository>(
  (ref) => LocalPerfilRepository(ref.watch(sharedPreferencesProvider)),
);
