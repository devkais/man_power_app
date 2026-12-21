import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/notifications/ids_notificaciones.dart';
import '../../core/notifications/local_notifications.dart';
import '../../core/storage/preferences.dart';
import '../../features/actualizacion/presentation/actualizacion_view_model.dart';
import '../../features/avisos/presentation/avisos_providers.dart';

/// Con la mascota apagada, una versión nueva se anuncia con una notificación
/// del teléfono (una vez por versión). Con la mascota encendida lo dice ella.
final anunciarActualizacionProvider = Provider.autoDispose<void>((ref) {
  final version = ref.watch(
    actualizacionViewModelProvider.select((e) => e.disponible),
  );
  if (version == null || ref.watch(mostrarMascotaProvider)) return;

  const clave = 'actualizacion-notificada';
  final prefs = ref.read(sharedPreferencesProvider);
  if (prefs.getInt(clave) == version.build) return;
  unawaited(prefs.setInt(clave, version.build));
  unawaited(
    ref
        .read(localNotificationsProvider)
        .mostrar(
          id: IdsNotificaciones.actualizacion,
          titulo: 'Hay una versión nueva de KAIS',
          cuerpo:
              'Versión ${version.versionName}. Ábrela desde la campana de '
              'avisos para instalarla.',
        ),
  );
});
