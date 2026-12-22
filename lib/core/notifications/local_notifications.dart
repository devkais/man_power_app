import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:timezone/data/latest_10y.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import '../utils/business_clock.dart';
import '../utils/clock_time.dart';

/// Notificaciones locales del dispositivo (recordatorios). Las horas se
/// interpretan en la zona del negocio ([BusinessClock.zona]), sin importar la
/// zona configurada en el teléfono.
abstract interface class LocalNotifications {
  /// Pide permiso al sistema (Android 13+ / iOS). `true` si se concedió.
  Future<bool> pedirPermiso();

  /// `true` si los avisos pueden sonar a la hora exacta. En Android 14+ hace
  /// falta el permiso "Alarmas y recordatorios"; sin él, Android puede
  /// retrasarlos hasta una hora.
  Future<bool> avisosExactos();

  /// Abre el ajuste del sistema "Alarmas y recordatorios" de la app.
  Future<void> pedirAvisosExactos();

  /// Carga de cada notificación que la persona pulsa, también la que abrió la
  /// app cerrada (una sola vez). Es texto opaco: aquí no se conocen rutas ni
  /// módulos. Admite un único oyente.
  Stream<String> get pulsaciones;

  /// Repite cada semana el [diaSemana] (1 = lunes) a la [hora] indicada.
  /// [carga] vuelve por [pulsaciones] al pulsar el aviso.
  Future<void> programarSemanal({
    required int id,
    required int diaSemana,
    required ClockTime hora,
    required String titulo,
    required String cuerpo,
    String? carga,
  });

  /// Muestra una notificación ahora. Con [privada], en la pantalla
  /// bloqueada el sistema oculta el contenido (según los ajustes del
  /// teléfono).
  Future<void> mostrar({
    required int id,
    required String titulo,
    required String cuerpo,
    bool privada = false,
  });

  Future<void> cancelar(int id);
}

/// Implementación con `flutter_local_notifications`.
class PluginLocalNotifications implements LocalNotifications {
  PluginLocalNotifications([FlutterLocalNotificationsPlugin? plugin])
    : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  final FlutterLocalNotificationsPlugin _plugin;
  Future<void>? _inicio;
  late tz.Location _zona;
  late final _pulsadas = StreamController<String>(
    onListen: () => unawaited(_leerArranque()),
  );

  static const _canal = AndroidNotificationDetails(
    'recordatorios',
    'Recordatorios',
    channelDescription: 'Entrada, almuerzo y estado de tus vacaciones.',
    importance: Importance.high,
    priority: Priority.high,
    icon: 'ic_notification',
    color: Color(0xFF003527),
  );
  static const _detalles = NotificationDetails(
    android: _canal,
    iOS: DarwinNotificationDetails(),
  );
  static const _detallesPrivados = NotificationDetails(
    android: AndroidNotificationDetails(
      'recordatorios',
      'Recordatorios',
      channelDescription: 'Entrada, almuerzo y estado de tus vacaciones.',
      importance: Importance.high,
      priority: Priority.high,
      icon: 'ic_notification',
      color: Color(0xFF003527),
      visibility: NotificationVisibility.private,
    ),
    iOS: DarwinNotificationDetails(),
  );

  Future<void> _iniciar() => _inicio ??= () async {
    tz_data.initializeTimeZones();
    _zona = tz.getLocation(BusinessClock.zona);
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('ic_notification'),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
      ),
      onDidReceiveNotificationResponse: _entregar,
    );
  }();

  @override
  Stream<String> get pulsaciones => _pulsadas.stream;

  void _entregar(NotificationResponse? respuesta) {
    final carga = respuesta?.payload;
    if (carga != null && carga.isNotEmpty) _pulsadas.add(carga);
  }

  /// La notificación con la que se abrió la app cerrada no pasa por el
  /// callback: se pregunta al sistema.
  Future<void> _leerArranque() async {
    try {
      await _iniciar();
      final arranque = await _plugin.getNotificationAppLaunchDetails();
      if (arranque?.didNotificationLaunchApp ?? false) {
        _entregar(arranque!.notificationResponse);
      }
    } on Object {
      // Sin notificaciones en esta plataforma no hay nada que abrir.
    }
  }

  @override
  Future<bool> pedirPermiso() async {
    await _iniciar();
    final android = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    if (android != null) {
      return await android.requestNotificationsPermission() ?? true;
    }
    final ios = _plugin
        .resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin
        >();
    return await ios?.requestPermissions(
          alert: true,
          badge: true,
          sound: true,
        ) ??
        false;
  }

  @override
  Future<void> programarSemanal({
    required int id,
    required int diaSemana,
    required ClockTime hora,
    required String titulo,
    required String cuerpo,
    String? carga,
  }) async {
    await _iniciar();
    // Reloj real del teléfono (no `BusinessClock`): el sistema dispara según
    // su propia hora. Quien llama ya compensó el desfase con el servidor
    // (`momentoSemanal`), y [diaSemana]/[hora] son la hora de pared en
    // Bolivia en que debe sonar.
    final ahora = tz.TZDateTime.now(_zona);
    var fecha = tz.TZDateTime(
      _zona,
      ahora.year,
      ahora.month,
      ahora.day,
      hora.hour,
      hora.minute,
    );
    while (fecha.weekday != diaSemana || !fecha.isAfter(ahora)) {
      fecha = fecha.add(const Duration(days: 1));
    }
    await _plugin.zonedSchedule(
      id: id,
      scheduledDate: fecha,
      notificationDetails: _detalles,
      androidScheduleMode: await _modoAndroid(),
      title: titulo,
      body: cuerpo,
      payload: carga,
      matchDateTimeComponents: DateTimeComponents.dayOfWeekAndTime,
    );
  }

  AndroidFlutterLocalNotificationsPlugin? get _android => _plugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();

  @override
  Future<bool> avisosExactos() async =>
      await _android?.canScheduleExactNotifications() ?? true;

  @override
  Future<void> pedirAvisosExactos() async {
    await _android?.requestExactAlarmsPermission();
  }

  /// Exacto si el sistema lo permite (un aviso de entrada no sirve con horas
  /// de retraso); si no, inexacto (Android 14+ sin permiso de alarmas).
  Future<AndroidScheduleMode> _modoAndroid() async {
    return await avisosExactos()
        ? AndroidScheduleMode.exactAllowWhileIdle
        : AndroidScheduleMode.inexactAllowWhileIdle;
  }

  @override
  Future<void> mostrar({
    required int id,
    required String titulo,
    required String cuerpo,
    bool privada = false,
  }) async {
    await _iniciar();
    await _plugin.show(
      id: id,
      title: titulo,
      body: cuerpo,
      notificationDetails: privada ? _detallesPrivados : _detalles,
    );
  }

  @override
  Future<void> cancelar(int id) async {
    await _iniciar();
    await _plugin.cancel(id: id);
  }
}

/// No hace nada (pruebas y plataformas sin notificaciones).
class SilentLocalNotifications implements LocalNotifications {
  const SilentLocalNotifications();

  @override
  Future<bool> pedirPermiso() async => true;

  @override
  Future<bool> avisosExactos() async => true;

  @override
  Future<void> pedirAvisosExactos() async {}

  @override
  Stream<String> get pulsaciones => const Stream.empty();

  @override
  Future<void> programarSemanal({
    required int id,
    required int diaSemana,
    required ClockTime hora,
    required String titulo,
    required String cuerpo,
    String? carga,
  }) async {}

  @override
  Future<void> mostrar({
    required int id,
    required String titulo,
    required String cuerpo,
    bool privada = false,
  }) async {}

  @override
  Future<void> cancelar(int id) async {}
}

final localNotificationsProvider = Provider<LocalNotifications>(
  (ref) => PluginLocalNotifications(),
);

/// Si los avisos pueden sonar a la hora exacta. Se vuelve a consultar al
/// regresar a la app (p. ej. desde el ajuste del sistema).
final avisosExactosProvider = FutureProvider.autoDispose<bool>(
  (ref) => ref.watch(localNotificationsProvider).avisosExactos(),
);
