import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';

import '../../../core/utils/business_day.dart';
import 'asistencias_providers.dart';
import 'frescura_providers.dart';
import 'marcaciones_mes_view_model.dart';

/// Al volver a la pestaña Asistencias: si lo que muestra está vencido o falló,
/// recarga las consultas de asistencia en uso (también las de Inicio, para que
/// no se contradigan). Así se ve lo que RRHH resolvió: no hay aviso push. Si lo
/// visible está al día, solo repite las que fallaron o llegaron incompletas.
///
/// No repite una consulta en curso, así que no duplica la recarga que
/// `renovacionSesionSyncProvider` pide al volver del segundo plano.
final actualizarAlMostrarProvider = Provider<void Function()>(
  (ref) => () {
    ref.read(businessDayProvider.notifier).check();
    final hoy = ref.read(businessDayProvider);
    final frescura = ref.read(frescuraConsultasProvider);
    final periodo = ref.read(periodoMesActualProvider);
    final reciente = ref.read(periodoRecienteProvider);

    bool enReposo(ProviderBase<AsyncValue<Object?>> p) =>
        ref.read(p.exists) && !ref.read(p).isLoading;

    final pagina = ref.read(marcacionesMesViewModelProvider.exists)
        ? ConsultaMarcaciones(
            periodo,
            ref.read(marcacionesMesViewModelProvider).pagina,
          )
        : null;
    final visibles = [
      (reporteAsistenciasProvider(periodo), claveReporte(periodo)),
      if (pagina != null)
        (marcacionesProvider(pagina), claveMarcaciones(pagina)),
    ];
    final recargar = visibles.any(
      (c) => enReposo(c.$1) && frescura.vencida(c.$2),
    );

    final dia = periodoDelDia(hoy);
    for (final (consulta, clave) in [
      ...visibles,
      if (reciente != periodo)
        (reporteAsistenciasProvider(reciente), claveReporte(reciente)),
      (registrosPeriodoProvider(dia), claveRegistros(dia)),
    ]) {
      if (enReposo(consulta) &&
          !frescura.enEspera(clave) &&
          (recargar || frescura.fallida(clave))) {
        ref.invalidate(consulta);
      }
    }
  },
);
