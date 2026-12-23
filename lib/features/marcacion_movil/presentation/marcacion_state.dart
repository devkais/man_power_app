import 'package:flutter/foundation.dart';

import '../../asistencias/public/domain.dart' show Marcacion;
import '../domain/contexto_marcacion.dart';
import '../domain/evaluacion_geocerca.dart';
import '../domain/intento_marcacion.dart';
import '../domain/resultado_marcacion.dart';
import '../domain/ubicacion_marcacion.dart';

/// Por dónde va una pulsación de «Marcar» (ver [EnvioMarcacion]).
@immutable
sealed class EnvioMarcacion {
  const EnvioMarcacion();

  /// Hay una pulsación sin terminar: no se admite otra.
  bool get enCurso =>
      this is Preparando || this is VerificandoBiometria || this is Enviando;

  /// Se puede pulsar «Marcar». Con una comprobación pendiente, no.
  bool get permiteMarcar =>
      !enCurso && this is! PorConfirmar && this is! Comprobando;

  /// Se envió y todavía no consta si llegó: se perdería el rastro al terminar
  /// la sesión.
  bool get sinResolver =>
      this is Enviando || this is PorConfirmar || this is Comprobando;

  /// Terminó con algo que contar una sola vez (ver
  /// `EnvioMarcacionViewModel.olvidarSiVisto`).
  bool get esDesenlace => switch (this) {
    Registrada() || EnvioFallido() => true,
    SinEnviar(:final aviso) => aviso != null,
    _ => false,
  };
}

final class SinEnviar extends EnvioMarcacion {
  const SinEnviar([this.aviso]);

  /// Qué dijo la última comprobación (p. ej. que no hay ninguna marca nueva).
  final String? aviso;
}

/// Revisando los requisitos, pidiendo el desafío, firmando…
final class Preparando extends EnvioMarcacion {
  const Preparando();
}

final class VerificandoBiometria extends EnvioMarcacion {
  const VerificandoBiometria();
}

final class Enviando extends EnvioMarcacion {
  const Enviando();
}

/// Se envió y no llegó respuesta. Solo se guarda lo mínimo del intento.
final class PorConfirmar extends EnvioMarcacion {
  const PorConfirmar(this.intento, {this.aviso, this.puedeDescartar = false});

  final IntentoMarcacion intento;

  /// Por qué la última comprobación no concluyó; `null` si aún no se comprobó.
  final String? aviso;

  /// La última comprobación respondió con el historial completo y sigue sin
  /// saberse, el empleado ya vio sus registros completos y pasó
  /// [esperaDescarte]: puede declarar que su marca no aparece para volver a
  /// marcar. Nunca ocurre solo.
  final bool puedeDescartar;

  /// Decisión de la app: cubre una petición que llegue tarde al servidor y el
  /// minuto que este exige entre marcas.
  static const esperaDescarte = Duration(minutes: 2);
}

final class Comprobando extends EnvioMarcacion {
  const Comprobando(this.intento);
  final IntentoMarcacion intento;
}

/// El servidor tiene la marca: con la respuesta del envío ([resultado]) o
/// encontrada al comprobar ([recuperada]).
final class Registrada extends EnvioMarcacion {
  const Registrada(ResultadoMarcacion this.resultado) : recuperada = null;
  const Registrada.recuperada(Marcacion this.recuperada) : resultado = null;

  final ResultadoMarcacion? resultado;
  final Marcacion? recuperada;
}

/// No se guardó ninguna marca.
final class EnvioFallido extends EnvioMarcacion {
  const EnvioFallido(this.error);
  final ErrorMarcacion error;
}

/// Qué se sabe de la posición del teléfono.
@immutable
sealed class EstadoUbicacion {
  const EstadoUbicacion();
}

/// Aún no se consultó el permiso.
final class UbicacionSinComprobar extends EstadoUbicacion {
  const UbicacionSinComprobar();
}

/// Falta el permiso y se puede pedir: se explica antes para qué.
final class PermisoPendiente extends EstadoUbicacion {
  const PermisoPendiente();
}

/// El empleado negó el permiso, está bloqueado o falta el GPS: [causa] dice qué
/// acción ofrecer.
final class UbicacionBloqueada extends EstadoUbicacion {
  const UbicacionBloqueada(this.causa);
  final CausaUbicacion causa;
}

final class BuscandoUbicacion extends EstadoUbicacion {
  const BuscandoUbicacion();
}

/// No llegó una posición utilizable.
final class UbicacionSinSenal extends EstadoUbicacion {
  const UbicacionSinSenal();
}

final class UbicacionLista extends EstadoUbicacion {
  const UbicacionLista(this.posicion, this.evaluacion);
  final UbicacionMarcacion posicion;
  final EvaluacionGeocerca evaluacion;

  /// Peor que la máxima de la sucursal: la marca puede quedar en revisión.
  bool get precisionBaja =>
      posicion.precisionMetros > evaluacion.geocerca.precisionMaximaMetros;
}

/// Lo que dibuja la hoja Marcar.
@immutable
class MarcacionState {
  const MarcacionState({
    this.contexto,
    this.errorContexto,
    this.cargando = true,
    this.ubicacion = const UbicacionSinComprobar(),
    this.envio = const SinEnviar(),
    this.sinEmpleado = false,
  });

  /// La cuenta no tiene empleado vinculado: no puede marcar.
  final bool sinEmpleado;

  /// El último contexto recibido; `null` mientras no llega el primero.
  final ContextoMarcacion? contexto;
  final Object? errorContexto;
  final bool cargando;
  final EstadoUbicacion ubicacion;
  final EnvioMarcacion envio;

  /// El botón «Marcar» está activo. Solo orienta: decide el servidor.
  bool get puedeMarcar {
    final c = contexto;
    final u = ubicacion;
    return envio.permiteMarcar &&
        c != null &&
        c.habilitada &&
        c.geocercas.isNotEmpty &&
        errorContexto == null &&
        u is UbicacionLista &&
        u.evaluacion.decision != DecisionGeocerca.bloquear;
  }
}
