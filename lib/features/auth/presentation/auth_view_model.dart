import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/network/network_providers.dart';
import '../../../core/notifications/ids_notificaciones.dart';
import '../../../core/notifications/local_notifications.dart';
import '../data/api_auth_repository.dart';
import '../domain/auth_repository.dart';
import '../domain/usuario.dart';

final authRepositoryProvider = Provider<AuthRepository>(
  (ref) => ApiAuthRepository(ref.watch(apiClientProvider)),
);

/// Sesión actual: `null` si no hay usuario autenticado. Al arrancar intenta
/// restaurar la sesión con el token guardado (`GET /auth/me`).
class AuthViewModel extends AsyncNotifier<Usuario?> {
  AuthRepository get _repo => ref.read(authRepositoryProvider);

  @override
  Future<Usuario?> build() async {
    // Si la API invalida el token (401), se cierra la sesión local y se
    // cancelan sus recordatorios.
    ref.listen(sessionTokenProvider, (anterior, actual) {
      if (anterior != null && actual == null && state.value != null) {
        state = const AsyncData(null);
        unawaited(cancelarRecordatorios(ref.read(localNotificationsProvider)));
      }
    });

    final storage = ref.read(tokenStorageProvider);
    final token = await storage.read();
    if (token == null) return null;
    ref.read(sessionTokenProvider.notifier).set(token);
    try {
      return await _repo.me();
    } on ApiException catch (e) {
      if (e.isUnauthorized) await _limpiar();
      return null;
    } on AppException {
      // Sin conexión: se pide login de nuevo, sin borrar el token.
      ref.read(sessionTokenProvider.notifier).set(null);
      return null;
    }
  }

  Future<void> signIn(String username, String password) async {
    if (username.trim().isEmpty || password.isEmpty) {
      throw const AppException('Ingresa tu usuario y contraseña.');
    }
    final sesion = await _repo.signIn(username: username, password: password);
    await ref.read(tokenStorageProvider).write(sesion.accessToken);
    ref.read(sessionTokenProvider.notifier).set(sesion.accessToken);
    // /auth/me confirma permisos vigentes; si falla por red se usa el del
    // login. Un 401 significa que el token recién emitido no es válido.
    Usuario usuario = sesion.usuario;
    try {
      usuario = await _repo.me();
    } on ApiException catch (e) {
      if (e.isUnauthorized) {
        await _limpiar();
        throw const AppException(
          'No se pudo validar tu sesión. Vuelve a iniciar sesión.',
        );
      }
    } on AppException {
      // Sin conexión: se conserva el usuario devuelto por el login.
    }
    state = AsyncData(usuario);
  }

  Future<void> signOut() async {
    try {
      await _repo.signOut();
    } on AppException {
      // El token local se borra igualmente.
    }
    await _limpiar();
    await cancelarRecordatorios(ref.read(localNotificationsProvider));
    state = const AsyncData(null);
  }

  Future<void> _limpiar() async {
    await ref.read(tokenStorageProvider).clear();
    ref.read(sessionTokenProvider.notifier).set(null);
  }
}

final authViewModelProvider = AsyncNotifierProvider<AuthViewModel, Usuario?>(
  AuthViewModel.new,
);

/// Usuario autenticado. Solo usar dentro de rutas protegidas.
final usuarioActualProvider = Provider<Usuario>((ref) {
  final usuario = ref.watch(authViewModelProvider).value;
  if (usuario == null) throw StateError('No hay sesión activa');
  return usuario;
});
