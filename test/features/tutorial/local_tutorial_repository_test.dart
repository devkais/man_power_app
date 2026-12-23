import 'package:flutter_test/flutter_test.dart';
import 'package:man_power_app/features/tutorial/data/local_tutorial_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  Future<LocalTutorialRepository> con(Map<String, Object> guardado) async {
    SharedPreferences.setMockInitialValues(guardado);
    return LocalTutorialRepository(await SharedPreferences.getInstance());
  }

  test('sin nada guardado es 0, también en quien actualiza la app', () async {
    final repo = await con({'mascota-visible': true});
    expect(repo.versionVista(7), 0);
  });

  test('guarda por cuenta y sigue al abrir la app de nuevo', () async {
    final repo = await con({});
    await repo.guardarVista(7, 1);
    expect(repo.versionVista(7), 1);
    expect(repo.versionVista(8), 0);

    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    expect(LocalTutorialRepository(prefs).versionVista(7), 1);
  });

  test('un valor dañado cuenta como no visto y se puede reemplazar', () async {
    for (final danado in <Object>['uno', true, -3]) {
      final repo = await con({LocalTutorialRepository.clave(7): danado});
      expect(repo.versionVista(7), 0, reason: '$danado');
      await repo.guardarVista(7, 1);
      expect(repo.versionVista(7), 1, reason: '$danado');
    }
  });
}
