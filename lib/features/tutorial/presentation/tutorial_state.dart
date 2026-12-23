import 'package:flutter/foundation.dart';

import '../domain/paso_tutorial.dart';

@immutable
sealed class TutorialState {
  const TutorialState();

  bool get activo => this is! TutorialInactivo;
}

final class TutorialInactivo extends TutorialState {
  const TutorialInactivo({this.porOfrecer = false});

  /// Esta cuenta no lo ha visto: falta el momento de ofrecerlo.
  final bool porOfrecer;
}

/// La mascota pregunta si muestra la app.
final class TutorialBienvenida extends TutorialState {
  const TutorialBienvenida(this.frase);
  final String frase;
}

final class TutorialEnPaso extends TutorialState {
  const TutorialEnPaso(this.guion, [this.indice = 0])
    : assert(indice >= 0 && indice < guion.length);

  /// Fijo desde que empieza: un cambio de permisos a mitad no lo altera.
  final List<PasoTutorial> guion;
  final int indice;

  PasoTutorial get paso => guion[indice];
  bool get esPrimero => indice == 0;
  bool get esUltimo => indice == guion.length - 1;

  /// «2 de 7».
  String get avance => '${indice + 1} de ${guion.length}';
}
