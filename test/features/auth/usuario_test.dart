import 'package:flutter_test/flutter_test.dart';
import 'package:man_power_app/features/auth/domain/usuario.dart';

Map<String, dynamic> _json({
  Object? estado = 'activo',
  Object? empleadoId = 1042,
  Object? equipoMovilId,
}) => {
  'id': 3,
  'nombre': 'Mariana',
  'apellido': 'García',
  'username': 'mgarcia',
  'rol': 'USUARIO',
  'estado': estado,
  'empleadoId': empleadoId,
  'equipoMovilId': equipoMovilId,
  'roles': [
    {'id': 12, 'nombre': 'Empleado móvil'},
  ],
  'permisos': ['vacaciones.personales.ver'],
};

void main() {
  test('normaliza activo/ACTIVO y conserva el valor original', () {
    expect(Usuario.fromJson(_json(estado: 'activo')).activo, isTrue);
    final mayusculas = Usuario.fromJson(_json(estado: 'ACTIVO'));
    expect(mayusculas.activo, isTrue);
    expect(mayusculas.estado, 'ACTIVO');
    expect(mayusculas.estadoNormalizado, 'activo');
  });

  test('un estado desconocido se conserva y no es activo', () {
    final u = Usuario.fromJson(_json(estado: 'SUSPENDIDO_TEMPORAL'));
    expect(u.activo, isFalse);
    expect(u.estado, 'SUSPENDIDO_TEMPORAL');
    expect(Usuario.fromJson(_json(estado: 'BLOQUEADO')).activo, isFalse);
  });

  test('equipoMovilId es opcional', () {
    expect(Usuario.fromJson(_json()).equipoMovilId, isNull);
    expect(Usuario.fromJson(_json(equipoMovilId: 7)).equipoMovilId, 7);
  });

  test('usuario sin empleado vinculado', () {
    final u = Usuario.fromJson(_json(empleadoId: null));
    expect(u.empleadoId, isNull);
    expect(u.tieneEmpleado, isFalse);
    expect(Usuario.fromJson(_json()).tieneEmpleado, isTrue);
  });

  group('fromRespuesta', () {
    test('acepta user, usuario y el objeto directo', () {
      expect(
        Usuario.fromRespuesta({'accessToken': 'x', 'user': _json()}).username,
        'mgarcia',
      );
      expect(Usuario.fromRespuesta({'usuario': _json()}).username, 'mgarcia');
      expect(Usuario.fromRespuesta(_json()).username, 'mgarcia');
    });

    test('con user y usuario a la vez usa user', () {
      final u = Usuario.fromRespuesta({
        'user': _json(),
        'usuario': {..._json(), 'username': 'otro'},
      });
      expect(u.username, 'mgarcia');
    });
  });
}
