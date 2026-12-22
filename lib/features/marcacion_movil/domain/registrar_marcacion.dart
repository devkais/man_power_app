import 'package:flutter/foundation.dart';

import 'contexto_marcacion.dart';
import 'desafio_marcacion.dart';
import 'evaluacion_geocerca.dart';
import 'intento_marcacion.dart';
import 'marcacion_repository.dart';
import 'resultado_marcacion.dart';
import 'servicios_marcacion.dart';
import 'ubicacion_marcacion.dart';

/// Cómo terminó una pulsación de «Marcar».
@immutable
sealed class DesenlaceMarcacion {
  const DesenlaceMarcacion();
}

/// El servidor guardó la marca (válida, pendiente o rechazada).
final class MarcacionRegistrada extends DesenlaceMarcacion {
  const MarcacionRegistrada(this.resultado);
  final ResultadoMarcacion resultado;
}

/// Se envió y no llegó respuesta: comprobar con `ComprobarMarcacion`.
final class MarcacionPorConfirmar extends DesenlaceMarcacion {
  const MarcacionPorConfirmar(this.intento);
  final IntentoMarcacion intento;
}

/// No se guardó ninguna marca.
final class MarcacionNoRealizada extends DesenlaceMarcacion {
  const MarcacionNoRealizada(this.error);
  final ErrorMarcacion error;
}

/// La sesión cambió: el resultado no pertenece a la cuenta actual.
final class MarcacionDescartada extends DesenlaceMarcacion {
  const MarcacionDescartada();
}

/// Lo que impide marcar con este contexto y posición; `null` si se puede
/// (incluso con advertencia).
ErrorMarcacion? impedimentoDeMarcacion(
  ContextoMarcacion contexto,
  UbicacionMarcacion ubicacion,
) {
  if (!contexto.habilitada) return const MarcacionDeshabilitada();
  if (contexto.geocercas.isEmpty) return const SinGeocercas();
  final defectos = ubicacion.defectos;
  if (defectos.isNotEmpty) {
    return UbicacionNoDisponible(
      CausaUbicacion.sinPosicion,
      problemas: defectos,
    );
  }
  final evaluacion = evaluarGeocercas(contexto.geocercas, ubicacion);
  if (evaluacion == null) return const SinGeocercas();
  return evaluacion.decision == DecisionGeocerca.bloquear
      ? FueraDeRadio(evaluacion)
      : null;
}

class _SesionCambio implements Exception {
  const _SesionCambio();
}

/// Coordina una marca: requisitos, contexto vigente, biometría, desafío,
/// firma, integridad y envío. No guarda estado entre marcas.
class RegistrarMarcacion {
  RegistrarMarcacion({
    required this.repositorio,
    required this.firma,
    required this.integridad,
    required this.biometria,
    required this.ubicacion,
    required this.reloj,
    required this.sesionActual,
  });

  final MarcacionRepository repositorio;
  final ServicioFirma firma;
  final ServicioIntegridad integridad;
  final ServicioBiometria biometria;
  final ServicioUbicacion ubicacion;
  final RelojMarcacion reloj;
  final SesionActual sesionActual;

  bool _enCurso = false;

  /// [contexto] y [posicion] son los que la pantalla está mostrando.
  Future<DesenlaceMarcacion> call({
    required ContextoMarcacion contexto,
    UbicacionMarcacion? posicion,
  }) async {
    if (_enCurso) return const MarcacionNoRealizada(MarcacionEnCurso());
    final sesion = sesionActual();
    if (sesion == null) return const MarcacionDescartada();
    _enCurso = true;
    try {
      return await _registrar(sesion, contexto, posicion);
    } on _SesionCambio {
      return const MarcacionDescartada();
    } on Object catch (e) {
      if (sesionActual() != sesion) return const MarcacionDescartada();
      return MarcacionNoRealizada(
        e is ErrorMarcacion ? e : FalloPreparacion(e),
      );
    } finally {
      _enCurso = false;
    }
  }

  Future<DesenlaceMarcacion> _registrar(
    Object sesion,
    ContextoMarcacion pantalla,
    UbicacionMarcacion? inicial,
  ) async {
    void vigilar() {
      if (sesionActual() != sesion) throw const _SesionCambio();
    }

    var verificada = false;
    var consultada = false;
    Future<void> verificar(ContextoMarcacion contexto) async {
      if (consultada || !contexto.requiereBiometria) return;
      consultada = true;
      final biometrico = await biometria.verificar();
      vigilar();
      verificada = switch (biometrico) {
        ResultadoBiometria.verificada => true,
        // Sin huella ni rostro en el teléfono se envía `NINGUNA`: a revisión.
        ResultadoBiometria.noDisponible => false,
        ResultadoBiometria.cancelada => throw const BiometriaNoVerificada(),
        ResultadoBiometria.temporalmenteIndisponible =>
          throw const BiometriaOcupada(),
      };
    }

    void exigir(ContextoMarcacion contexto, UbicacionMarcacion posicion) {
      final impedimento = impedimentoDeMarcacion(contexto, posicion);
      if (impedimento != null) throw impedimento;
    }

    // Antes de molestar al empleado o usar la red.
    if (!pantalla.habilitada) throw const MarcacionDeshabilitada();
    if (pantalla.geocercas.isEmpty) throw const SinGeocercas();
    var posicion = await _reciente(inicial);
    vigilar();
    exigir(pantalla, posicion);
    await verificar(pantalla);

    // Contexto vigente justo antes del desafío. El intervalo del intento se
    // mide desde aquí, igual que su `horaServidor`: lo que tarden después los
    // diálogos o el GPS también cuenta.
    final inicio = reloj.momento();
    final contexto = await repositorio.obtenerContexto();
    vigilar();
    exigir(contexto, posicion);
    await verificar(contexto);

    final installationId = await firma.installationId();
    vigilar();

    // Un envío: posición reciente, desafío propio, firma e integridad. `null`
    // si el desafío ya venció ([ultimo]: se envía igual y decide el servidor).
    Future<SolicitudMarcacion?> preparar({required bool ultimo}) async {
      // Los diálogos o el envío anterior pueden haberla envejecido.
      posicion = await _reciente(posicion);
      vigilar();
      exigir(contexto, posicion);
      final desafio = await repositorio.solicitarDesafio();
      vigilar();
      final peticion = PeticionMarcacion.preparar(
        nonce: desafio.nonce,
        installationId: installationId,
        ubicacion: posicion,
        fechaHoraDispositivo: reloj.momento().utc,
        biometriaVerificada: verificada,
      );
      final firmada = await firma.firmar(peticion.cadenaCanonica);
      vigilar();
      final token = await _token(peticion.cadenaCanonica);
      vigilar();
      if (!ultimo && _vencido(desafio)) return null;
      return SolicitudMarcacion(
        peticion: peticion,
        firma: firmada,
        tokenIntegridad: token,
      );
    }

    // Como mucho dos desafíos por pulsación: el segundo solo si el primero
    // venció, lo diga el servidor o se sepa antes de enviarlo.
    for (var ultimo = false; ; ultimo = true) {
      final solicitud = await preparar(ultimo: ultimo);
      if (solicitud == null) continue;
      final ResultadoMarcacion resultado;
      try {
        resultado = await repositorio.registrar(solicitud);
      } on NonceUsadoOVencido {
        vigilar();
        if (ultimo) rethrow;
        continue;
      } on Object catch (e) {
        vigilar();
        // Una respuesta concluyente del servidor: no se guardó nada.
        if (e is ErrorMarcacion && e is! SinRespuestaConcluyente) rethrow;
        // Cualquier otro fallo tras enviar: pudo guardarse.
        return MarcacionPorConfirmar(
          IntentoMarcacion(
            sesion: sesion,
            referenciaServidor: contexto.horaServidor,
            duracion: inicio.tiempoHasta(reloj.momento()),
            ultimaMarcaConocida: contexto.ultimaMarca,
          ),
        );
      }
      vigilar();
      return MarcacionRegistrada(resultado);
    }
  }

  /// [actual] si sigue reciente; si no, una nueva. Lanza si no sirve.
  Future<UbicacionMarcacion> _reciente(UbicacionMarcacion? actual) async {
    if (actual != null && actual.problemas(reloj.momento()).isEmpty) {
      return actual;
    }
    final nueva = await ubicacion.obtenerPosicion();
    final problemas = nueva.problemas(reloj.momento());
    if (problemas.isNotEmpty) {
      throw UbicacionNoDisponible(
        CausaUbicacion.sinPosicion,
        problemas: problemas,
      );
    }
    return nueva;
  }

  /// Un fallo de la integridad nunca impide marcar: sin token el servidor deja
  /// la marca en revisión.
  Future<String?> _token(String cadena) async {
    try {
      return await integridad.token(cadena);
    } on Exception {
      return null;
    }
  }

  /// Solo con hora del servidor: con la del teléfono no se puede saber.
  bool _vencido(DesafioMarcacion desafio) =>
      reloj.sincronizado && desafio.vencido(reloj.servidorUtc());
}
