import 'package:flutter_test/flutter_test.dart';
import 'package:man_power_app/features/auth/domain/politica_sesion.dart';

void main() {
  MotivoCierreSesion? evaluar(int estado, [String? code]) =>
      PoliticaSesion.evaluar(statusCode: estado, code: code);

  group('finalizan la sesión', () {
    test('401 de una petición autenticada', () {
      expect(evaluar(401), MotivoCierreSesion.sesionVencida);
      expect(evaluar(401, 'OTRO_CODIGO'), MotivoCierreSesion.sesionVencida);
    });

    test('401 EQUIPO_BLOQUEADO explica el bloqueo', () {
      expect(
        evaluar(401, 'EQUIPO_BLOQUEADO'),
        MotivoCierreSesion.equipoBloqueado,
      );
    });

    test('403 EQUIPO_REQUERIDO pide un nuevo login', () {
      expect(
        evaluar(403, 'EQUIPO_REQUERIDO'),
        MotivoCierreSesion.equipoRequerido,
      );
    });

    test('409 EQUIPO_NO_COINCIDE', () {
      expect(
        evaluar(409, 'EQUIPO_NO_COINCIDE'),
        MotivoCierreSesion.equipoNoCoincide,
      );
    });
  });

  group('no cierran la sesión', () {
    test('403 de permiso insuficiente y códigos de marcación', () {
      expect(evaluar(403), isNull);
      expect(evaluar(403, 'EMPLEADO_NO_VINCULADO'), isNull);
      expect(evaluar(403, 'FIRMA_INVALIDA'), isNull);
      expect(evaluar(403, 'MARCACION_DESHABILITADA'), isNull);
      expect(evaluar(403, 'EQUIPO_PENDIENTE'), isNull);
    });

    test('el código solo cuenta con su HTTP exacto del contrato', () {
      // 403 EQUIPO_BLOQUEADO es del login; con sesión abierta llega como 401.
      expect(evaluar(403, 'EQUIPO_BLOQUEADO'), isNull);
      expect(evaluar(403, 'EQUIPO_NO_COINCIDE'), isNull);
      expect(evaluar(400, 'EQUIPO_REQUERIDO'), isNull);
    });

    test('409 de vacaciones o de nonce', () {
      expect(evaluar(409), isNull);
      expect(evaluar(409, 'NONCE_USADO_O_VENCIDO'), isNull);
      expect(evaluar(409, 'EQUIPO_REQUERIDO'), isNull);
    });

    test('429, 5xx y otros', () {
      expect(evaluar(429, 'MARCA_MUY_SEGUIDA'), isNull);
      expect(evaluar(429), isNull);
      expect(evaluar(500), isNull);
      expect(evaluar(404), isNull);
    });

    test('sin comodín EQUIPO_*: un código futuro conserva la sesión', () {
      expect(evaluar(403, 'EQUIPO_FUTURO'), isNull);
      expect(evaluar(409, 'EQUIPO_FUTURO'), isNull);
      expect(evaluar(401, 'EQUIPO_FUTURO'), MotivoCierreSesion.sesionVencida);
    });
  });

  test('cada motivo tiene un mensaje para la persona', () {
    for (final m in MotivoCierreSesion.values) {
      expect(m.mensaje, isNotEmpty);
    }
  });
}
