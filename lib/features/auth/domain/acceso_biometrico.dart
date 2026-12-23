import 'package:flutter/foundation.dart';

import '../../../core/utils/momento_telefono.dart';

/// Tiempo en segundo plano tras el que se vuelve a pedir la huella o el rostro.
/// Es solo del acceso: no depende de las visitas de la mascota.
const tiempoBloqueoBiometrico = Duration(minutes: 15);

/// Si al volver en [regreso] hay que desbloquear. Una hora atrasada a mano no
/// permite saber cuánto pasó: se pide.
bool requiereDesbloqueo(MomentoTelefono salida, MomentoTelefono regreso) =>
    salida.horaAtrasadaHasta(regreso) ||
    salida.tiempoHasta(regreso) >= tiempoBloqueoBiometrico;

/// Sensor del celular, solo para los textos. [otra]: el sistema no dice cuál.
enum TipoBiometria { faceId, touchId, otra, ninguna }

enum ResultadoVerificacion {
  verificada,

  /// La persona cerró el diálogo: no es un fallo.
  cancelada,
  noReconocida('No te reconocimos. Inténtalo de nuevo.'),
  noDisponible('Activa la huella o el rostro en Ajustes.'),
  ocupada('Sensor ocupado. Inténtalo de nuevo.'),
  bloqueada('Biometría bloqueada. Desbloquea el celular e inténtalo de nuevo.'),
  fallo('No pudimos iniciar la verificación.');

  const ResultadoVerificacion([this.mensaje]);
  final String? mensaje;
}

/// Huella o rostro para el acceso. Nunca lanza.
abstract interface class VerificadorAcceso {
  Future<ResultadoVerificacion> verificar(String motivo);

  Future<TipoBiometria> tipo();

  /// Hay un diálogo de verificación abierto, también el de una marca.
  bool get enCurso;
}

/// Con quién y en qué instalación se activó el acceso biométrico.
@immutable
class AsociacionAcceso {
  const AsociacionAcceso({
    required this.usuarioId,
    required this.installationId,
  });

  final int usuarioId;
  final String installationId;
}

/// Preferencia del acceso biométrico. No guarda el token, la contraseña ni
/// ningún dato biométrico, y nunca que la app esté desbloqueada.
abstract interface class AccesoBiometricoRepository {
  /// `null`: desactivado.
  AsociacionAcceso? get asociacion;

  /// Lo activa para [usuarioId] en esta instalación. Lanza si no se guardó.
  Future<void> activar(int usuarioId);

  /// Lanza si no se borró.
  Future<void> desactivar();

  /// `true` si consta que lo guardado en el celular es de otra instalación, o
  /// si la preferencia está dañada: no se sabe si la sesión estaba protegida.
  /// Lanza si está desactivado y no se pudo averiguar.
  Future<bool> esDeOtraInstalacion();

  bool ofertaRechazada(int usuarioId);
  Future<void> rechazarOferta(int usuarioId);
}
