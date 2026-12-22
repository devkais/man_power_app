import 'package:flutter/foundation.dart';

import '../../../core/utils/business_clock.dart';
import '../../../core/utils/json_reader.dart';

/// `POST /movil/marcacion/desafio`: nonce de un solo uso, ligado al celular.
@immutable
class DesafioMarcacion {
  const DesafioMarcacion({required this.nonce, required this.expiraEn});

  factory DesafioMarcacion.fromJson(Map<String, dynamic> j) => DesafioMarcacion(
    nonce: j.str('nonce'),
    expiraEn: BusinessClock.parseInstant(j.str('expiraEn')),
  );

  /// Vigencia que fija el contrato (el servidor la informa en [expiraEn]).
  static const vigencia = Duration(seconds: 60);

  final String nonce;

  /// Instante UTC del servidor.
  final DateTime expiraEn;

  /// [horaServidor] debe ser la del servidor, nunca la del teléfono.
  bool vencido(DateTime horaServidor) => !horaServidor.isBefore(expiraEn);
}
