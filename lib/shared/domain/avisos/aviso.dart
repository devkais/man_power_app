import 'package:flutter/foundation.dart';

import 'accion_aviso.dart';

export 'accion_aviso.dart';

/// Importancia del aviso: decide cuál habla primero. El orden del enum es
/// el orden de prioridad (el primero es el más importante).
enum NivelAviso { critico, importante, normal, informativo }

/// Intención del mensaje. Las fuentes hablan en tonos; solo la mascota los
/// traduce a una expresión, así ninguna función depende de la librería.
enum TonoAviso { exito, atencion, informacion, problema }

/// Mensaje que una función entrega a la bandeja y que la mascota puede decir.
///
/// La fuente decide la vigencia entregándolo o dejando de entregarlo; la
/// bandeja nunca crea avisos por su cuenta.
@immutable
class Aviso {
  const Aviso({
    required this.fuente,
    required this.evento,
    this.revision = 0,
    required this.nivel,
    required this.tono,
    required this.frase,
    required this.titulo,
    this.resumen,
    required this.creado,
    this.vence,
    this.puedeHablar = true,
    this.accion,
  });

  /// Función que lo produce, p. ej. `vacaciones`.
  final String fuente;

  /// Hecho concreto, p. ej. `solicitud-123-aprobada`.
  final String evento;

  /// Sube solo si el mismo evento cambia de verdad (no por redacción).
  final int revision;

  /// Identidad estable: evita repetir la nube y conserva leído/descartado.
  String get id => '$fuente:$evento:$revision';

  final NivelAviso nivel;
  final TonoAviso tono;

  /// Lo que dice la nube: corto.
  final String frase;

  /// Lo que muestra la bandeja.
  final String titulo;
  final String? resumen;

  final DateTime creado;

  /// Fin de la vigencia, en hora de negocio (campos de Bolivia, como
  /// `BusinessClock.now()`; no es un instante UTC). `null` = mientras la
  /// fuente lo siga entregando.
  final DateTime? vence;

  /// `false` = solo bandeja (informativo, sin nube).
  final bool puedeHablar;

  final AccionAviso? accion;

  @override
  bool operator ==(Object other) => other is Aviso && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

/// Orden de la bandeja: nivel, vencimiento más próximo, más reciente e id
/// (desempate estable).
int compararAvisos(Aviso a, Aviso b) {
  final nivel = a.nivel.index.compareTo(b.nivel.index);
  if (nivel != 0) return nivel;
  final va = a.vence, vb = b.vence;
  if (va != null || vb != null) {
    if (va == null) return 1;
    if (vb == null) return -1;
    final vence = va.compareTo(vb);
    if (vence != 0) return vence;
  }
  final creado = b.creado.compareTo(a.creado);
  if (creado != 0) return creado;
  return a.id.compareTo(b.id);
}
