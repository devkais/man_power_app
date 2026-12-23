import 'package:flutter/foundation.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/utils/business_clock.dart';
import '../../../core/utils/json_reader.dart';
import '../../asistencias/public/domain.dart' show EstadoMarca;
import 'evaluacion_geocerca.dart';
import 'ubicacion_marcacion.dart';

/// Respuesta `201` de `POST /movil/marcaciones`. La marca quedó guardada,
/// **también si es `RECHAZADA`**: se interpreta [estado] y se muestra
/// [mensaje].
@immutable
class ResultadoMarcacion {
  const ResultadoMarcacion({
    required this.id,
    required this.estado,
    required this.estadoCodigo,
    required this.instante,
    required this.mensaje,
    this.motivos = const [],
    this.sucursal,
    this.sucursalId,
    this.distanciaMetros,
    this.radioMetros,
  });

  factory ResultadoMarcacion.fromJson(Map<String, dynamic> j) {
    final estado = j['estado'] as String;
    return ResultadoMarcacion(
      id: j.str('id'),
      estado: EstadoMarca.fromCodigo(estado),
      estadoCodigo: estado,
      instante: BusinessClock.parseInstant(j['fechaMarcacion'] as String),
      mensaje: j.strOrNull('mensaje') ?? '',
      motivos: List.unmodifiable(j.strings('motivos')),
      sucursal: j.strOrNull('sucursal'),
      sucursalId: j.intOrNull('sucursalId'),
      distanciaMetros: j.numberOrNull('distanciaMetros'),
      radioMetros: j.numberOrNull('radioMetros'),
    );
  }

  final String id;
  final EstadoMarca estado;

  /// Texto original (para estados que la app no conoce).
  final String estadoCodigo;

  /// `fechaMarcacion`: hora del servidor, la que cuenta.
  final DateTime instante;

  /// Mensaje de negocio listo para mostrar.
  final String mensaje;

  /// Códigos tal cual llegan; ver `textoMotivoMarca`.
  final List<String> motivos;
  final String? sucursal;
  final int? sucursalId;
  final double? distanciaMetros;
  final double? radioMetros;
}

/// Por qué no hay resultado de una marca. [message] se puede mostrar.
sealed class ErrorMarcacion extends AppException {
  const ErrorMarcacion(super.message);

  /// Traduce un error HTTP del flujo de marcación (`data/` lo usa al recibir
  /// la respuesta; [mensaje] es el `message` del servidor).
  factory ErrorMarcacion.desdeRespuesta({
    required int estadoHttp,
    String? codigo,
    String? mensaje,
  }) => switch (codigo) {
    'NONCE_USADO_O_VENCIDO' => NonceUsadoOVencido(mensaje),
    // Texto fijo del contrato: `ApiException` sustituye el de todo 429 por el
    // de demasiados intentos.
    'MARCA_MUY_SEGUIDA' => const MarcaMuySeguida(),
    'MARCACION_DESHABILITADA' => MarcacionDeshabilitada(mensaje),
    'FIRMA_INVALIDA' => FirmaInvalida(mensaje),
    'EQUIPO_BLOQUEADO' => EquipoNoAutorizado(MotivoEquipo.bloqueado, mensaje),
    'EQUIPO_REQUERIDO' => EquipoNoAutorizado(MotivoEquipo.requerido, mensaje),
    'EQUIPO_NO_COINCIDE' => EquipoNoAutorizado(
      MotivoEquipo.noCoincide,
      mensaje,
    ),
    // Un 5xx o un 408 (p. ej. de un proxy) no dice si la marca se guardó.
    _ when estadoHttp >= 500 || estadoHttp == 408 =>
      const SinRespuestaConcluyente(),
    // Error de programación del cliente: mensaje genérico.
    _ when estadoHttp == 400 => const MarcacionRechazadaPorServidor(
      'No pudimos registrar tu marca.',
      estadoHttp: 400,
    ),
    _ => MarcacionRechazadaPorServidor(
      mensaje ?? 'No se pudo completar la marcación.',
      estadoHttp: estadoHttp,
      codigo: codigo,
    ),
  };
}

// ── Respuestas del servidor (no se guardó ninguna marca) ─────────────────

final class NonceUsadoOVencido extends ErrorMarcacion {
  const NonceUsadoOVencido([String? mensaje])
    : super(
        mensaje ?? 'El desafío venció o ya se usó. Intenta marcar otra vez.',
      );
}

final class MarcaMuySeguida extends ErrorMarcacion {
  const MarcaMuySeguida() : super('Ya registraste una marca hace un momento.');
}

final class MarcacionDeshabilitada extends ErrorMarcacion {
  const MarcacionDeshabilitada([String? mensaje])
    : super(mensaje ?? 'La marcación desde el celular no está habilitada.');
}

final class FirmaInvalida extends ErrorMarcacion {
  const FirmaInvalida([String? mensaje])
    : super(
        mensaje ?? 'No se pudo verificar tu celular. Vuelve a iniciar sesión.',
      );
}

enum MotivoEquipo { bloqueado, requerido, noCoincide }

/// El celular no puede marcar con esta sesión: hay que volver al login.
final class EquipoNoAutorizado extends ErrorMarcacion {
  const EquipoNoAutorizado(this.motivo, [String? mensaje])
    : super(
        mensaje ??
            (motivo == MotivoEquipo.bloqueado
                ? 'Este celular ya no está habilitado. Contacta a RRHH.'
                : 'Vuelve a iniciar sesión.'),
      );

  final MotivoEquipo motivo;
}

final class MarcacionRechazadaPorServidor extends ErrorMarcacion {
  const MarcacionRechazadaPorServidor(
    super.message, {
    required this.estadoHttp,
    this.codigo,
  });

  final int estadoHttp;
  final String? codigo;
}

/// Sin respuesta concluyente (red, tiempo agotado, 5xx o respuesta ilegible).
/// Al registrar significa que la marca **pudo** guardarse.
final class SinRespuestaConcluyente extends ErrorMarcacion {
  const SinRespuestaConcluyente()
    : sinRed = false,
      super('No pudimos conectar con el servidor.');

  /// Fallo de red, no una respuesta 5xx.
  const SinRespuestaConcluyente.sinRed()
    : sinRed = true,
      super('Necesitas conexión para marcar.');

  final bool sinRed;
}

// ── Requisitos que no se cumplen antes de enviar ─────────────────────────

final class SinGeocercas extends ErrorMarcacion {
  const SinGeocercas() : super('No hay sucursales habilitadas para marcar.');
}

final class FueraDeRadio extends ErrorMarcacion {
  FueraDeRadio(this.evaluacion)
    : super(
        'Estás a ${evaluacion.distancia.round()} m de '
        '${evaluacion.geocerca.nombre}. Acércate para marcar.',
      );

  final EvaluacionGeocerca evaluacion;
}

/// Qué falta para tener una posición: la pantalla ofrece una acción distinta.
enum CausaUbicacion {
  permisoDenegado,

  /// El sistema ya no volverá a preguntar: solo se cambia en Ajustes.
  permisoBloqueado,
  gpsApagado,

  /// Permiso concedido solo para la ubicación aproximada.
  soloAproximada,

  /// Hay permiso y GPS, pero no una posición reciente y utilizable.
  sinPosicion,
}

final class UbicacionNoDisponible extends ErrorMarcacion {
  const UbicacionNoDisponible(this.causa, {this.problemas = const []})
    : super(
        causa == CausaUbicacion.sinPosicion
            ? 'No encontramos tu ubicación.'
            : 'Activa la ubicación precisa para marcar.',
      );

  final CausaUbicacion causa;

  /// Con [CausaUbicacion.sinPosicion], qué tenía de malo la recibida.
  final List<ProblemaUbicacion> problemas;
}

/// El empleado cerró el diálogo: la hoja vuelve a como estaba, sin avisos.
final class BiometriaCancelada extends ErrorMarcacion {
  const BiometriaCancelada() : super('Cancelaste la verificación.');
}

/// La huella o el rostro no coincidió, o la verificación ya no es reciente.
final class BiometriaNoVerificada extends ErrorMarcacion {
  const BiometriaNoVerificada()
    : super('Confirma tu huella o rostro para marcar.');
}

/// Un solo mensaje para sin sensor, sin registro o permiso negado: iOS no los
/// distingue.
final class BiometriaNoDisponible extends ErrorMarcacion {
  const BiometriaNoDisponible()
    : super('Activa la huella o el rostro en Ajustes para marcar.');
}

final class BiometriaOcupada extends ErrorMarcacion {
  const BiometriaOcupada() : super('Sensor ocupado. Inténtalo de nuevo.');
}

final class BiometriaBloqueada extends ErrorMarcacion {
  const BiometriaBloqueada()
    : super('Biometría bloqueada. Desbloquea el celular e inténtalo de nuevo.');
}

/// Fallo técnico: el diálogo de huella o rostro no se pudo abrir.
final class FalloBiometria extends ErrorMarcacion {
  const FalloBiometria([this.causa])
    : super('No pudimos iniciar la verificación.');

  final Object? causa;
}

/// La llave o el identificador de este celular ya no existen. El siguiente
/// login crea una identidad nueva y el contrato la trata como **otro celular**:
/// queda pendiente hasta que RRHH lo apruebe. No es [FirmaInvalida], que
/// responde el servidor y no demuestra que la llave se perdiera.
final class IdentidadPerdida extends ErrorMarcacion {
  const IdentidadPerdida()
    : super(
        'Este celular perdió su registro de seguridad. Cierra sesión y vuelve '
        'a entrar: RRHH tendrá que aprobarlo de nuevo.',
      );
}

/// Falló la firma u otro paso en el teléfono: no se envió nada.
final class FalloPreparacion extends ErrorMarcacion {
  const FalloPreparacion([this.causa]) : super('No pudimos preparar tu marca.');

  final Object? causa;
}

/// Ya hay una marcación en curso (doble pulsación).
final class MarcacionEnCurso extends ErrorMarcacion {
  const MarcacionEnCurso() : super('Ya se está registrando tu marca.');
}
