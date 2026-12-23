import 'package:flutter/foundation.dart';

import '../../../shared/domain/tutorial/objetivo_tutorial.dart';

/// Lo que dice la mascota mientras señala [objetivo].
@immutable
class PasoTutorial {
  const PasoTutorial(this.objetivo, this.frase);

  final ObjetivoTutorial objetivo;
  final String frase;
}
