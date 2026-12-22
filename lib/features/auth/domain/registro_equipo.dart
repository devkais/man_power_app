import 'package:flutter/foundation.dart';

import '../../../core/errors/app_exception.dart';

/// Plataforma del celular (`plataforma` del login).
enum PlataformaMovil { android, ios }

/// `atestacionIntegridad` del login (solo iOS, App Attest).
@immutable
class AtestacionEquipo {
  const AtestacionEquipo({required this.keyId, required this.attestation});

  final String keyId;
  final String attestation;
}

/// Datos del celular que acompañan al login. Los opcionales ausentes no se
/// envían; `fid` (avisos push) está pospuesto y no existe aquí.
@immutable
class RegistroEquipo {
  const RegistroEquipo({
    required this.installationId,
    required this.plataforma,
    required this.appVersion,
    required this.clavePublica,
    this.nombre,
    this.fabricante,
    this.modelo,
    this.sistemaVersion,
    this.atestacion,
  });

  final String installationId;
  final PlataformaMovil plataforma;
  final String appVersion;
  final String clavePublica;
  final String? nombre;
  final String? fabricante;
  final String? modelo;
  final String? sistemaVersion;
  final AtestacionEquipo? atestacion;
}

/// Por qué no se pudo preparar la identidad del celular.
enum FalloEquipo {
  /// El almacén seguro no responde ahora: reintentar más tarde.
  temporal,

  /// No se puede leer lo guardado. No se regenera solo.
  ilegible,

  /// El celular no puede guardar una identidad válida.
  noCompatible,
}

class ErrorRegistroEquipo extends AppException {
  const ErrorRegistroEquipo._(this.fallo, super.message);

  factory ErrorRegistroEquipo(FalloEquipo fallo) =>
      ErrorRegistroEquipo._(fallo, switch (fallo) {
        FalloEquipo.temporal =>
          'El almacenamiento seguro del celular no responde ahora. '
              'Desbloquea el celular y vuelve a intentarlo.',
        FalloEquipo.ilegible =>
          'No pudimos leer la identidad de este celular. Reinícialo e '
              'inténtalo de nuevo. Si continúa, reinstala la app: RRHH tendrá '
              'que aprobar el celular otra vez.',
        FalloEquipo.noCompatible =>
          'Este celular no permite crear la llave de seguridad que KAIS '
              'necesita. Comunícate con Recursos Humanos.',
      });

  final FalloEquipo fallo;
}

/// Obtiene los datos del celular para el login.
abstract interface class EquipoRepository {
  /// Lanza [ErrorRegistroEquipo] si la identidad no está disponible.
  Future<RegistroEquipo> obtenerRegistro();
}
