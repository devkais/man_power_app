import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:man_power_app/core/storage/preferences.dart';
import 'package:man_power_app/features/auth/public/domain.dart';
import 'package:man_power_app/features/auth/public/providers.dart';
import 'package:man_power_app/features/tutorial/domain/guion_tutorial.dart';
import 'package:man_power_app/features/tutorial/domain/tutorial_repository.dart';
import 'package:man_power_app/features/tutorial/presentation/tutorial_providers.dart';
import 'package:man_power_app/features/tutorial/public/providers.dart';
import 'package:man_power_app/shared/domain/tutorial/objetivo_tutorial.dart';
import 'package:shared_preferences/shared_preferences.dart';

Usuario _usuario(int id, {bool conPermisos = true}) => Usuario(
  id: id,
  nombre: 'Jairo',
  username: 'u$id',
  rol: 'USUARIO',
  estado: 'activo',
  empleadoId: 1000 + id,
  permisos: [
    if (conPermisos)
      for (final p in PermisoVacaciones.values) p.clave,
  ],
);

class _Auth extends AuthViewModel {
  @override
  Future<Usuario?> build() async => _usuario(7);

  void entra(Usuario? usuario) => state = AsyncData(usuario);
}

/// Como `SharedPreferences`: recuerda el valor aunque no se haya guardado.
class _Repo implements TutorialRepository {
  final enMemoria = <int, int>{};
  final guardado = <int, int>{};
  bool falla = false;
  int intentos = 0;

  @override
  int versionVista(int cuentaId) => enMemoria[cuentaId] ?? 0;

  @override
  Future<void> guardarVista(int cuentaId, int version) async {
    intentos++;
    enMemoria[cuentaId] = version;
    if (falla) throw StateError('sin espacio');
    guardado[cuentaId] = version;
  }
}

void main() {
  late _Repo repo;
  late ProviderContainer c;

  /// Abre la app: lo guardado sigue, la memoria no.
  Future<void> abrir() async {
    repo.enMemoria
      ..clear()
      ..addAll(repo.guardado);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    c = ProviderContainer(
      retry: (_, _) => null,
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        authViewModelProvider.overrideWith(_Auth.new),
        tutorialRepositoryProvider.overrideWithValue(repo),
      ],
    );
    addTearDown(c.dispose);
    c.listen(tutorialViewModelProvider, (_, _) {});
    await c.read(authViewModelProvider.future);
  }

  setUp(() async {
    repo = _Repo();
    await abrir();
  });

  TutorialState estado() => c.read(tutorialViewModelProvider);
  TutorialViewModel vm() => c.read(tutorialViewModelProvider.notifier);
  int indice() => (estado() as TutorialEnPaso).indice;
  void entra(Usuario? u) =>
      (c.read(authViewModelProvider.notifier) as _Auth).entra(u);

  test('la primera vez da la bienvenida; mostrarla no cuenta como vista', () {
    expect(estado(), isA<TutorialInactivo>());
    vm().ofrecer();
    expect(
      (estado() as TutorialBienvenida).frase,
      '¡Hola, Jairo! ¿Te muestro la app?',
    );
    expect(repo.intentos, 0);
  });

  test('«Ahora no»: no vuelve en esta apertura ni en las siguientes', () async {
    vm().ofrecer();
    await vm().ahoraNo();
    expect(repo.guardado, {7: versionTutorial});
    vm().ofrecer();
    expect(estado(), isA<TutorialInactivo>());

    await abrir();
    vm().ofrecer();
    expect(estado(), isA<TutorialInactivo>());
  });

  test(
    '«Empezar» lo da por visto: cerrar la app a mitad no lo repite',
    () async {
      vm().ofrecer();
      await vm().empezar();
      await vm().siguiente();
      expect(indice(), 1);

      await abrir();
      vm().ofrecer();
      expect(estado(), isA<TutorialInactivo>());
    },
  );

  test('cerrar la app sin responder lo vuelve a ofrecer', () async {
    vm().ofrecer();
    await abrir();
    vm().ofrecer();
    expect(estado(), isA<TutorialBienvenida>());
  });

  test('recorre los siete pasos, retrocede y termina', () async {
    vm().ofrecer();
    await vm().empezar();
    var s = estado() as TutorialEnPaso;
    expect((s.avance, s.esPrimero, s.esUltimo), ('1 de 7', true, false));
    await vm().siguiente();
    await vm().anterior();
    expect(indice(), 0);
    for (var i = 0; i < 6; i++) {
      await vm().siguiente();
    }
    s = estado() as TutorialEnPaso;
    expect((s.avance, s.esUltimo), ('7 de 7', true));
    expect(s.paso.objetivo, ObjetivoTutorial.mascotaFlotante);
    await vm().siguiente();
    expect(estado(), isA<TutorialInactivo>());
    expect(repo.intentos, 1);
  });

  test('atrás cierra la bienvenida y el primer paso', () async {
    vm().ofrecer();
    await vm().anterior();
    expect(estado(), isA<TutorialInactivo>());
    expect(repo.guardado, {7: versionTutorial});
    await vm().repetir();
    await vm().anterior();
    expect(estado(), isA<TutorialInactivo>());
  });

  test('«Ver tutorial» empieza en el primer paso, sin bienvenida', () async {
    repo.enMemoria[7] = versionTutorial;
    await vm().repetir();
    expect(indice(), 0);
    await vm().saltar();
    expect(estado(), isA<TutorialInactivo>());
    expect(repo.intentos, 0);
  });

  test('una versión nueva del tutorial se ofrece a quien vio la anterior', () {
    repo.enMemoria[7] = versionTutorial - 1;
    vm().ofrecer();
    expect(estado(), isA<TutorialBienvenida>());
  });

  test('si no se guarda, no insiste en esta apertura y reintenta al '
      'cerrar', () async {
    repo.falla = true;
    vm().ofrecer();
    await vm().empezar();
    expect(indice(), 0);
    expect(repo.guardado, isEmpty);

    repo.falla = false;
    await vm().saltar();
    expect(repo.guardado, {7: versionTutorial});
  });

  test('si nunca se guardó, solo se ofrece al abrir otra vez', () async {
    repo.falla = true;
    vm().ofrecer();
    await vm().ahoraNo();
    vm().ofrecer();
    expect(estado(), isA<TutorialInactivo>());
    await abrir();
    vm().ofrecer();
    expect(estado(), isA<TutorialBienvenida>());
  });

  test('interrumpir la bienvenida la deja para la próxima apertura', () async {
    vm().ofrecer();
    await vm().interrumpir();
    expect(repo.intentos, 0);
    vm().ofrecer();
    expect(estado(), isA<TutorialInactivo>());
    await abrir();
    vm().ofrecer();
    expect(estado(), isA<TutorialBienvenida>());
  });

  test(
    'interrumpir antes de ofrecerlo también lo deja para la próxima',
    () async {
      expect((estado() as TutorialInactivo).porOfrecer, isTrue);
      await vm().interrumpir();
      expect((estado() as TutorialInactivo).porOfrecer, isFalse);
      expect(repo.intentos, 0);
      await abrir();
      expect((estado() as TutorialInactivo).porOfrecer, isTrue);
    },
  );

  test('por ofrecer: solo con sesión y si esa cuenta no lo ha visto', () async {
    bool porOfrecer() => (estado() as TutorialInactivo).porOfrecer;
    repo.enMemoria[8] = versionTutorial;
    entra(null);
    expect(porOfrecer(), isFalse);
    entra(_usuario(8));
    expect(porOfrecer(), isFalse);
    entra(_usuario(7));
    expect(porOfrecer(), isTrue);
    vm().ofrecer();
    await vm().ahoraNo();
    expect(porOfrecer(), isFalse);
  });

  test('interrumpir el recorrido lo cierra', () async {
    vm().ofrecer();
    await vm().empezar();
    await vm().interrumpir();
    expect(estado(), isA<TutorialInactivo>());
    expect(repo.guardado, {7: versionTutorial});
  });

  test('al cerrar sesión se retira; volver a entrar no lo repite y otra '
      'cuenta sí lo ve', () async {
    vm().ofrecer();
    await vm().empezar();
    entra(null);
    expect(estado(), isA<TutorialInactivo>());
    vm().ofrecer();
    await vm().repetir();
    expect(estado(), isA<TutorialInactivo>());

    entra(_usuario(7));
    vm().ofrecer();
    expect(estado(), isA<TutorialInactivo>());

    entra(_usuario(8));
    vm().ofrecer();
    expect(estado(), isA<TutorialBienvenida>());
  });

  test('un cambio de permisos a mitad no altera el recorrido', () async {
    vm().ofrecer();
    await vm().empezar();
    await vm().siguiente();
    entra(_usuario(7, conPermisos: false));
    final s = estado() as TutorialEnPaso;
    expect((s.indice, s.guion.length), (1, 7));
    await vm().saltar();
    await vm().repetir();
    expect((estado() as TutorialEnPaso).guion, hasLength(5));
  });

  test('un toque doble o fuera de lugar no hace nada', () async {
    await vm().empezar();
    await vm().ahoraNo();
    await vm().siguiente();
    await vm().anterior();
    await vm().saltar();
    expect(estado(), isA<TutorialInactivo>());
    expect(repo.intentos, 0);

    vm().ofrecer();
    final dobles = [vm().empezar(), vm().empezar(), vm().ahoraNo()];
    await Future.wait(dobles);
    expect(indice(), 0);
    expect(repo.intentos, 1);
  });
}
