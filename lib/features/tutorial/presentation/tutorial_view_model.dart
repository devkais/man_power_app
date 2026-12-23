import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/public/providers.dart';
import '../domain/guion_tutorial.dart';
import 'tutorial_providers.dart';
import 'tutorial_state.dart';

/// Lo que se recuerda hasta cerrar la app. Vive fuera del ViewModel, que
/// empieza de cero con cada cuenta.
class _Memoria {
  /// Cuentas a las que ya no se les ofrece: respondieron (aunque no se haya
  /// podido guardar) o se les interrumpió la bienvenida.
  final atendidas = <int>{};

  /// Cuentas que lo vieron y aún no consta en el celular. No basta con volver
  /// a leer: `SharedPreferences` recuerda el valor aunque falle al guardarlo.
  final sinGuardar = <int>{};
}

final _memoriaProvider = Provider<_Memoria>((ref) => _Memoria());

/// En qué va el tutorial. No sabe de pantallas: `app/` decide cuándo ofrecerlo
/// y lleva a la persona hasta lo que señala cada paso.
class TutorialViewModel extends Notifier<TutorialState> {
  @override
  TutorialState build() {
    // Al salir o entrar otra cuenta se retira.
    final id = ref.watch(authViewModelProvider.select((s) => s.value?.id));
    return TutorialInactivo(
      porOfrecer:
          id != null &&
          !ref.read(_memoriaProvider).atendidas.contains(id) &&
          _porVer(id),
    );
  }

  int? get _cuentaId => ref.read(authViewModelProvider).value?.id;

  /// Muestra la bienvenida si esta cuenta no ha visto esta versión.
  void ofrecer() {
    final usuario = ref.read(authViewModelProvider).value;
    if (usuario == null) return;
    if (state case TutorialInactivo(porOfrecer: true)) {
      state = TutorialBienvenida(bienvenidaTutorial(usuario.nombre));
    }
  }

  /// «Empezar». Se da por visto ya: cerrar la app a mitad no lo repite.
  Future<void> empezar() async {
    if (state is TutorialBienvenida) await _iniciar();
  }

  /// «Ahora no».
  Future<void> ahoraNo() async {
    if (state is TutorialBienvenida) await _cerrar();
  }

  /// «Ver tutorial» en Perfil: directo al primer paso.
  Future<void> repetir() async {
    if (state is TutorialInactivo) await _iniciar();
  }

  /// «Siguiente», o «Listo» en el último paso.
  Future<void> siguiente() async {
    if (state case final TutorialEnPaso s) {
      if (s.esUltimo) return _cerrar();
      state = TutorialEnPaso(s.guion, s.indice + 1);
    }
  }

  /// Atrás de Android: paso anterior o, si no hay, cerrar.
  Future<void> anterior() async {
    switch (state) {
      case TutorialInactivo():
        return;
      case TutorialEnPaso(:final guion, :final indice) when indice > 0:
        state = TutorialEnPaso(guion, indice - 1);
      case TutorialBienvenida() || TutorialEnPaso():
        await _cerrar();
    }
  }

  /// «Saltar».
  Future<void> saltar() async {
    if (state is TutorialEnPaso) await _cerrar();
  }

  /// Algo más urgente ocupa la pantalla, como un recordatorio de marcar. Sin
  /// responder la bienvenida, o si aún no se ofrecía, no cuenta como visto: se
  /// ofrece en la próxima apertura de la app.
  Future<void> interrumpir() async {
    if (state is TutorialEnPaso) return saltar();
    if (_cuentaId case final id?) ref.read(_memoriaProvider).atendidas.add(id);
    state = const TutorialInactivo();
  }

  Future<void> _iniciar() async {
    final guion = ref.read(guionTutorialProvider);
    if (guion.isEmpty) return;
    state = TutorialEnPaso(guion);
    await _darPorVisto();
  }

  Future<void> _cerrar() async {
    state = const TutorialInactivo();
    await _darPorVisto();
  }

  bool _porVer(int cuentaId) =>
      ref.read(tutorialRepositoryProvider).versionVista(cuentaId) <
      versionTutorial;

  /// Si no se puede guardar, el tutorial sigue y se reintenta al cerrarlo.
  Future<void> _darPorVisto() async {
    final id = _cuentaId;
    if (id == null) return;
    final _Memoria(:atendidas, :sinGuardar) = ref.read(_memoriaProvider);
    atendidas.add(id);
    if (!_porVer(id) && !sinGuardar.contains(id)) return;
    sinGuardar.add(id);
    try {
      await ref
          .read(tutorialRepositoryProvider)
          .guardarVista(id, versionTutorial);
      sinGuardar.remove(id);
    } on Object {
      // Queda pendiente; como mucho se vuelve a ofrecer en otra apertura.
    }
  }
}

final tutorialViewModelProvider =
    NotifierProvider<TutorialViewModel, TutorialState>(TutorialViewModel.new);
