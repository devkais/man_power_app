import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../utils/clock_time.dart';
import 'ids_notificaciones.dart';
import 'local_notifications.dart';

/// Día y hora (zona de negocio) en que debe programarse un aviso semanal.
typedef MomentoSemanal = ({int diaSemana, ClockTime hora});

const _minutosPorDia = 24 * 60;
const _minutosPorSemana = 7 * _minutosPorDia;

/// Calcula cuándo programar un aviso que en Bolivia corresponde al
/// [diaSemana] (1 = lunes) a las [hora], con [anticipacion] y compensando el
/// [desfase] `horaServidor − horaTelefono`:
///
/// ```text
/// instanteProgramado = instanteObjetivo − anticipación − desfase
/// ```
///
/// Se trabaja con minutos de la semana (sin `DateTime`), así que restar la
/// anticipación o el desfase puede retroceder de día: la entrada del lunes
/// 00:03 con 5 minutos de anticipación se programa el domingo 23:58. La
/// notificación semanal se repite en ese mismo día y hora.
MomentoSemanal momentoSemanal({
  required int diaSemana,
  required ClockTime hora,
  Duration anticipacion = Duration.zero,
  Duration desfase = Duration.zero,
}) {
  final base = (diaSemana - 1) * _minutosPorDia + hora.minutesOfDay;
  // Las notificaciones se programan al minuto: el desfase se redondea.
  final desfaseMinutos = (desfase.inSeconds / 60).round();
  final total =
      ((base - anticipacion.inMinutes - desfaseMinutos) % _minutosPorSemana +
          _minutosPorSemana) %
      _minutosPorSemana;
  return (
    diaSemana: total ~/ _minutosPorDia + 1,
    hora: ClockTime.fromMinutes(total % _minutosPorDia),
  );
}

/// Un aviso semanal ya calculado (día y hora de programación).
@immutable
class RecordatorioSemanal {
  const RecordatorioSemanal({
    required this.diaSemana,
    required this.hora,
    required this.titulo,
    required this.cuerpo,
    this.carga,
  });

  final int diaSemana;
  final ClockTime hora;
  final String titulo;
  final String cuerpo;

  /// Texto opaco que vuelve al pulsar el aviso.
  final String? carga;

  @override
  bool operator ==(Object other) =>
      other is RecordatorioSemanal &&
      other.diaSemana == diaSemana &&
      other.hora == hora &&
      other.titulo == titulo &&
      other.cuerpo == cuerpo &&
      other.carga == carga;

  @override
  int get hashCode => Object.hash(diaSemana, hora, titulo, cuerpo, carga);
}

/// Único punto que programa y cancela los recordatorios de jornada.
///
/// Serializa las operaciones: cada una espera a la anterior, y una
/// programación en curso se abandona en cuanto llega una cancelación o una
/// programación más reciente. Así, tras cerrar sesión no reaparece ningún
/// recordatorio de la cuenta anterior aunque su programación siguiera a
/// medias. No repite lo que ya programó (los ids son estables, el sistema
/// reemplaza el aviso con el mismo id).
class ProgramadorRecordatorios {
  ProgramadorRecordatorios(this._notificaciones);

  final LocalNotifications _notificaciones;
  Future<void> _cola = Future<void>.value();
  int _epoca = 0;
  final _aplicados = <int, RecordatorioSemanal>{};
  String _variante = '';

  /// Programa los recordatorios de [deseados] (id → aviso; `null` cancela
  /// ese id). Con [pedirPermiso] pide antes el permiso de notificaciones.
  /// [variante] identifica algo que cambia cómo se programa sin cambiar el
  /// aviso (p. ej. si las alarmas son exactas): al cambiar, se reprograma todo.
  Future<void> aplicar(
    Map<int, RecordatorioSemanal?> deseados, {
    bool pedirPermiso = false,
    String variante = '',
  }) {
    final epoca = ++_epoca;
    return _encolar(() async {
      if (epoca != _epoca) return;
      if (variante != _variante) {
        _variante = variante;
        _aplicados.clear();
      }
      if (pedirPermiso) {
        await _notificaciones.pedirPermiso();
      }
      for (final MapEntry(:key, :value) in deseados.entries) {
        if (epoca != _epoca) return;
        if (value == null) {
          // Se cancela siempre: puede haber uno de una ejecución anterior.
          _aplicados.remove(key);
          await _notificaciones.cancelar(key);
        } else if (_aplicados[key] != value) {
          await _notificaciones.programarSemanal(
            id: key,
            diaSemana: value.diaSemana,
            hora: value.hora,
            titulo: value.titulo,
            cuerpo: value.cuerpo,
            carga: value.carga,
          );
          // Solo cuenta como programado si nadie lo canceló mientras tanto.
          if (epoca == _epoca) _aplicados[key] = value;
        }
      }
    });
  }

  /// Cancela todos los recordatorios de jornada (p. ej. al cerrar sesión) y
  /// descarta cualquier programación pendiente.
  Future<void> cancelarTodo() {
    _epoca++;
    return _encolar(() async {
      _aplicados.clear();
      for (final d in IdsNotificaciones.diasLaborables) {
        await _notificaciones.cancelar(IdsNotificaciones.entrada(d));
        await _notificaciones.cancelar(IdsNotificaciones.almuerzo(d));
      }
    });
  }

  Future<void> _encolar(Future<void> Function() tarea) {
    final siguiente = _cola.then((_) => tarea());
    // Un fallo de una tarea no bloquea las siguientes.
    _cola = siguiente.catchError((Object _) {});
    return siguiente;
  }
}

final programadorRecordatoriosProvider = Provider<ProgramadorRecordatorios>(
  (ref) => ProgramadorRecordatorios(ref.watch(localNotificationsProvider)),
);
