import 'dart:async';

import 'package:flutter/foundation.dart';

/// De dónde viene una referencia de hora del servidor. La prioridad es
/// numérica: menor = más precisa.
enum ServerTimeSource {
  /// `horaServidor` del contexto de marcación (precisión de milisegundos).
  context(1),

  /// Cabecera HTTP `Date` de cualquier respuesta (precisión de segundos).
  httpDate(2);

  const ServerTimeSource(this.priority);
  final int priority;
}

/// Reloj sincronizado con ManPower: una referencia UTC del servidor más el
/// tiempo transcurrido medido con un reloj monotónico.
///
/// ```text
/// nowUtc() = referencia del servidor + (monotónico ahora − monotónico al recibirla)
/// ```
///
/// Reglas:
/// - Se descartan las muestras con latencia mayor que [maxLatency]: la hora
///   estimada tendría demasiado error.
/// - Una respuesta tardía (enviada antes que la que dio la referencia
///   vigente) nunca la sustituye. El orden se mide con el reloj monotónico,
///   no con la hora del teléfono, que el usuario puede cambiar.
/// - El `Stopwatch` de Dart no avanza mientras Android duerme. En cada
///   lectura se compara cuánto avanzó el reloj de pared del teléfono con lo
///   que avanzó el monotónico: si el de pared se adelantó más que
///   [suspensionThreshold], hubo suspensión (o el usuario adelantó la hora) y
///   la referencia queda obsoleta hasta recibir otra muestra. Si el de pared
///   va por detrás (el usuario atrasó la hora) la referencia sigue siendo
///   válida: el monotónico no se ve afectado.
/// - Una referencia con más de [maxAge] también se considera obsoleta.
/// - Si la petición atravesó una suspensión (el reloj de pared avanzó durante
///   el viaje bastante más que el monotónico), la muestra se descarta: su
///   latencia monotónica parecería pequeña, pero la hora del servidor sería
///   la de antes de dormir.
/// - Cuando la referencia pasa de vigente a obsoleta (o vuelve a serlo) se
///   avisa a los oyentes en una microtarea (nunca durante un `build`): así el
///   día de negocio se revisa aunque no llegue ninguna muestra nueva.
///
/// Sin canal nativo no se distingue una suspensión de que el usuario adelante
/// la hora del teléfono: ambos casos caen a la hora provisional hasta la
/// siguiente muestra (cualquier respuesta de ManPower; al volver a la app se
/// recargan datos y, con la renovación de sesión, siempre hay una petición).
///
/// Mientras no hay referencia válida, [nowUtc] devuelve la hora del teléfono
/// (hora provisional): [synchronized] es `false` y quien la muestre debe
/// presentarla como tal.
///
/// Es técnico y no conoce zonas de negocio: `BusinessClock` es la API que
/// usan las funcionalidades.
class ServerClock extends ChangeNotifier {
  ServerClock({
    DateTime Function()? wallClock,
    Duration Function()? monotonicClock,
    this.maxLatency = const Duration(seconds: 2),
    this.suspensionThreshold = const Duration(minutes: 2),
    this.maxAge = const Duration(hours: 12),
    this.relevantCorrection = const Duration(seconds: 1),
    this.contextPreference = const Duration(minutes: 5),
  }) : _wall = wallClock ?? (() => DateTime.now().toUtc()),
       _mono = monotonicClock ?? _defaultMonotonic();

  /// Hora real del teléfono en UTC. Es la que debe enviarse como
  /// `fechaHoraTelefono`: nunca se corrige con el servidor.
  final DateTime Function() _wall;

  /// Tiempo transcurrido monotónico.
  final Duration Function() _mono;

  final Duration maxLatency;
  final Duration suspensionThreshold;
  final Duration maxAge;

  /// Cuánto debe cambiar la hora estimada para avisar a los oyentes.
  final Duration relevantCorrection;

  /// Una referencia de contexto de esta edad o menos no la reemplaza una
  /// cabecera `Date` (menos precisa).
  final Duration contextPreference;

  _Reference? _ref;
  bool _disposed = false;

  /// `servidor − teléfono` de la última vez que se avisó a los oyentes.
  Duration? _notifiedOffset;

  static Duration Function() _defaultMonotonic() {
    final sw = Stopwatch()..start();
    return () => sw.elapsed;
  }

  /// Hora del teléfono (UTC), sin corregir.
  DateTime deviceNowUtc() => _wall();

  /// `true` si hay una referencia del servidor vigente (no obsoleta).
  bool get synchronized => _current() != null;

  /// Origen de la referencia vigente (`null` si no está sincronizado).
  ServerTimeSource? get source => _current()?.source;

  /// Hora oficial estimada (UTC); la del teléfono si no hay referencia vigente.
  DateTime nowUtc() {
    final r = _current();
    if (r == null) return _wall();
    return r.serverUtc.add(_mono() - r.mono);
  }

  /// `servidor − teléfono` con la referencia vigente; `null` si no hay.
  Duration? get offset {
    final r = _current();
    if (r == null) return null;
    return r.serverUtc.add(_mono() - r.mono).difference(_wall());
  }

  bool _isValid(_Reference r) {
    final monoDelta = _mono() - r.mono;
    if (monoDelta > maxAge) return false;
    final wallDelta = _wall().difference(r.wall);
    return wallDelta - monoDelta <= suspensionThreshold;
  }

  /// La referencia si sigue vigente. La vigencia se deriva en cada lectura
  /// (no se guarda); si cambió desde la última lectura, se avisa después.
  _Reference? _current() {
    final r = _ref;
    if (r == null) return null;
    final valid = _isValid(r);
    if (valid != r.lastValidity) {
      r.lastValidity = valid;
      scheduleMicrotask(() {
        if (!_disposed && identical(_ref, r)) notifyListeners();
      });
    }
    return valid ? r : null;
  }

  /// Ofrece una muestra de hora. Devuelve `true` si pasó a ser la referencia.
  ///
  /// [serverUtc] es el instante del servidor, [latency] lo que tardó la
  /// petición (medido con reloj monotónico). La muestra se considera recibida
  /// en este momento y se estima que el servidor la generó a mitad del viaje.
  ///
  /// [wallLatency] es lo que tardó según el reloj de pared del teléfono
  /// (`receivedAt − sentAt`). Si difiere de [latency] más que [maxLatency],
  /// la petición atravesó una suspensión o un cambio manual de hora y la
  /// muestra se descarta.
  bool acceptSample({
    required DateTime serverUtc,
    required Duration latency,
    required ServerTimeSource source,
    Duration? wallLatency,
  }) {
    if (latency.isNegative || latency > maxLatency) return false;
    if (wallLatency != null && (wallLatency - latency).abs() > maxLatency) {
      return false;
    }
    final now = _mono();
    final sentMono = now - latency;
    final current = _current();
    final currentValid = current != null;
    if (currentValid) {
      // Respuesta tardía: se envió antes que la que dio la referencia.
      if (sentMono < current.sentMono) return false;
      // Una cabecera `Date` no pisa una referencia reciente de contexto.
      if (source.priority > current.source.priority &&
          now - current.mono < contextPreference) {
        return false;
      }
    }
    final before = currentValid
        ? current.serverUtc.add(now - current.mono)
        : null;
    final wasSynchronized = currentValid;
    final next = _Reference(
      serverUtc: serverUtc.toUtc().add(latency ~/ 2),
      mono: now,
      wall: _wall(),
      sentMono: sentMono,
      source: source,
    );
    _ref = next;
    // Se avisa si la hora oficial se corrigió o si cambió la diferencia con
    // el teléfono (p. ej. el usuario le movió la hora) respecto a la última
    // vez que se avisó.
    final offsetNow = next.serverUtc.difference(next.wall);
    final previous = _notifiedOffset;
    final corrected =
        before != null &&
        next.serverUtc.difference(before).abs() >= relevantCorrection;
    final offsetChanged =
        previous == null || (offsetNow - previous).abs() >= relevantCorrection;
    if (!wasSynchronized || corrected || offsetChanged) {
      _notifiedOffset = offsetNow;
      notifyListeners();
    }
    return true;
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

class _Reference {
  _Reference({
    required this.serverUtc,
    required this.mono,
    required this.wall,
    required this.sentMono,
    required this.source,
  });

  /// Instante del servidor en el momento [mono].
  final DateTime serverUtc;
  final Duration mono;
  final DateTime wall;

  /// Cuándo (monotónico) se envió la petición que la originó.
  final Duration sentMono;
  final ServerTimeSource source;

  /// Vigencia observada en la última lectura (para avisar solo al cambiar).
  bool lastValidity = true;
}
