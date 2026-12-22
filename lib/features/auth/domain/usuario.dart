import 'package:flutter/foundation.dart';

import '../../../core/utils/json_reader.dart';

/// Rol con el que se agrupan permisos (`roles[]`).
@immutable
class RolUsuario {
  const RolUsuario({required this.id, required this.nombre});

  factory RolUsuario.fromJson(Map<String, dynamic> j) =>
      RolUsuario(id: j.integer('id'), nombre: j.str('nombre'));

  final int id;
  final String nombre;

  @override
  bool operator ==(Object other) =>
      other is RolUsuario && other.id == id && other.nombre == nombre;

  @override
  int get hashCode => Object.hash(id, nombre);
}

/// Permisos personales de vacaciones (`vacaciones.personales.*`).
enum PermisoVacaciones {
  ver('vacaciones.personales.ver'),
  crear('vacaciones.personales.crear'),
  editar('vacaciones.personales.editar'),
  anular('vacaciones.personales.anular'),
  programar('vacaciones.personales.programar');

  const PermisoVacaciones(this.clave);
  final String clave;
}

/// Usuario de la sesión (`GET /auth/me`, `user` del login).
@immutable
class Usuario {
  const Usuario({
    required this.id,
    required this.nombre,
    required this.username,
    required this.rol,
    required this.estado,
    this.apellido,
    this.email,
    this.empleadoId,
    this.equipoMovilId,
    this.roles = const [],
    this.permisos = const [],
  });

  /// Usuario de una respuesta de la API: acepta el objeto directo (`/auth/me`)
  /// o envuelto en `user` / `usuario` (login y refresh).
  factory Usuario.fromRespuesta(Map<String, dynamic> j) {
    final envuelto = j['user'] ?? j['usuario'];
    return Usuario.fromJson(envuelto is Map<String, dynamic> ? envuelto : j);
  }

  factory Usuario.fromJson(Map<String, dynamic> j) => Usuario(
    id: j.integer('id'),
    nombre: j.str('nombre'),
    apellido: j.strOrNull('apellido'),
    username: j.str('username'),
    email: j.strOrNull('email'),
    rol: j.str('rol'),
    estado: j.str('estado'),
    empleadoId: j.intOrNull('empleadoId'),
    equipoMovilId: j.intOrNull('equipoMovilId'),
    roles: j.objects('roles').map(RolUsuario.fromJson).toList(),
    permisos: j.strings('permisos'),
  );

  /// ID del usuario (no es el del empleado).
  final int id;
  final String nombre;
  final String? apellido;
  final String username;
  final String? email;

  /// `ADMIN`, `USUARIO` o `VERIFICADOR`.
  final String rol;

  /// Estado tal como lo envía la API (`activo`/`ACTIVO`, `inactivo`,
  /// `bloqueado`, `pendiente`…). Un valor desconocido se conserva; para
  /// compararlo usa [estadoNormalizado].
  final String estado;

  /// Empleado vinculado; `null` impide consultar datos personales.
  final int? empleadoId;

  /// Celular aprobado con el que se inició sesión; `null` en un login sin
  /// identidad de equipo (contrato anterior).
  final int? equipoMovilId;
  final List<RolUsuario> roles;
  final List<String> permisos;

  /// Por valor: renovar la sesión sin cambios no notifica a quien observa al
  /// usuario (formularios y consultas abiertas no se recalculan).
  @override
  bool operator ==(Object other) =>
      other is Usuario &&
      other.id == id &&
      other.nombre == nombre &&
      other.apellido == apellido &&
      other.username == username &&
      other.email == email &&
      other.rol == rol &&
      other.estado == estado &&
      other.empleadoId == empleadoId &&
      other.equipoMovilId == equipoMovilId &&
      listEquals(other.roles, roles) &&
      listEquals(other.permisos, permisos);

  @override
  int get hashCode => Object.hash(
    id,
    nombre,
    apellido,
    username,
    email,
    rol,
    estado,
    empleadoId,
    equipoMovilId,
    Object.hashAll(roles),
    Object.hashAll(permisos),
  );

  String get nombreCompleto => [
    nombre,
    apellido,
  ].whereType<String>().where((s) => s.isNotEmpty).join(' ');

  String get iniciales {
    final partes = nombreCompleto.split(' ').where((s) => s.isNotEmpty);
    return partes.take(2).map((s) => s[0]).join().toUpperCase();
  }

  /// [estado] sin espacios y en minúsculas (`ACTIVO` ≡ `activo`).
  String get estadoNormalizado => estado.trim().toLowerCase();

  bool get activo => estadoNormalizado == 'activo';

  /// `false` = usuario sin empleado vinculado (no tiene datos personales).
  bool get tieneEmpleado => empleadoId != null;

  bool puede(PermisoVacaciones permiso) => permisos.contains(permiso.clave);

  /// `vacaciones.personales.*` si tiene todos; si no, la lista abreviada.
  String get resumenPermisos {
    final propios = PermisoVacaciones.values.where(puede).toList();
    if (propios.isEmpty) return 'Sin permisos de vacaciones';
    if (propios.length == PermisoVacaciones.values.length) {
      return 'vacaciones.personales.*';
    }
    return propios.map((p) => p.name).join(' · ');
  }

  /// Nombres de rol visibles ("Empleado móvil").
  String get nombreRoles =>
      roles.isEmpty ? rol : roles.map((r) => r.nombre).join(', ');
}
