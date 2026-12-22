import 'package:flutter/foundation.dart';

/// Carga de un recordatorio de asistencia (entrada o almuerzo): la cuenta para
/// la que se programó. La produce Perfil al programar y la lee `app/` al
/// pulsar la notificación, para no abrir nada de una cuenta anterior.
@immutable
class CargaRecordatorio {
  const CargaRecordatorio(this.usuarioId);

  final int usuarioId;

  static const _prefijo = 'asistencia:';

  String codificar() => '$_prefijo$usuarioId';

  /// `null` si [carga] no es de un recordatorio de asistencia.
  static CargaRecordatorio? leer(String carga) {
    if (!carga.startsWith(_prefijo)) return null;
    final id = int.tryParse(carga.substring(_prefijo.length));
    return id == null ? null : CargaRecordatorio(id);
  }
}
