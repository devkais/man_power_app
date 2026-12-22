import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/network/network_providers.dart';
import '../../../core/utils/business_day.dart';
import '../../auth/public/domain.dart';
import '../../auth/public/providers.dart';
import '../domain/vacaciones.dart';
import '../domain/vacaciones_repository.dart';
import 'solicitud_vacaciones_view_model.dart';
import 'vacaciones_providers.dart';
import 'vacaciones_view_model.dart';

/// Anulación de una solicitud. El motivo escrito se queda en la hoja; aquí se
/// valida, se envía y, si se pierde la respuesta, se comprueba en el
/// historial.
class AnulacionSolicitudViewModel extends Notifier<EnvioSolicitud> {
  AnulacionSolicitudViewModel(this.solicitud);

  /// La solicitud tal como estaba al abrir la hoja.
  final SolicitudVacaciones solicitud;

  /// Sesión que hizo el envío: solo ella puede comprobarlo.
  int? _sesionEnvio;

  /// La solicitud según la última comprobación (más reciente que la pantalla).
  SolicitudVacaciones? _consultada;

  @override
  EnvioSolicitud build() => const SinEnviar();

  /// El usuario editó el motivo: se descarta un rechazo anterior.
  void descartarRechazo() {
    if (state is EnvioRechazado) state = const SinEnviar();
  }

  /// Anula con [motivo] (ya validado por la View).
  Future<void> anular(String motivo) async {
    if (state.ocupado) return;
    final anterior = state;
    // Cómo queda la hoja si no se llega a un resultado.
    EnvioSolicitud sinResultado = anterior;
    // Desde aquí un segundo toque no hace nada, aunque haya que esperar.
    state = const Enviando();
    final sesion = ref.read(sesionIdProvider);
    try {
      // Una renovación en curso puede cambiar los permisos.
      final espera = ref.read(esperarRenovacionProvider)();
      if (espera != null) {
        await espera;
        if (!ref.mounted) return;
        if (ref.read(sesionIdProvider) != sesion) {
          sinResultado = const SinEnviar();
          return;
        }
      }
      // El envío anterior pudo guardarse después de comprobarlo: no se repite
      // sin conocer el estado de ahora.
      if (anterior is PorConfirmar) {
        final actual = await _buscarEnHistorial();
        if (!ref.mounted) return;
        final sigueSinAnular =
            actual is PorConfirmar && actual.motivo == SinConfirmar.sinCambios;
        if (!sigueSinAnular) {
          _publicar(actual);
          return;
        }
      }
      final bloqueo = _motivoNoAnulable();
      if (bloqueo != null) {
        state = EnvioRechazado(bloqueo);
        return;
      }

      _sesionEnvio = sesion;
      // Desde que sale la petición, un fallo imprevisto no descarta que se
      // haya guardado.
      sinResultado = const PorConfirmar(
        comprobando: false,
        motivo: SinConfirmar.sinConexion,
      );
      final anulada = await ref
          .read(vacacionesViewModelProvider.notifier)
          .anularSolicitud(solicitud.id, motivo: motivo);
      if (!ref.mounted) return;
      state = Confirmada(anulada);
    } on SessionChangedException {
      sinResultado = const SinEnviar();
    } on EscrituraSinConfirmar {
      if (!ref.mounted) return;
      state = const PorConfirmar(comprobando: false);
      await comprobar();
    } on AppException catch (e) {
      if (!ref.mounted) return;
      state = EnvioRechazado(e.message);
    } finally {
      if (ref.mounted && state is Enviando) state = sinResultado;
    }
  }

  /// Consulta si la anulación se guardó. Nunca la reenvía.
  Future<void> comprobar() async {
    final envio = state;
    if (envio is! PorConfirmar || envio.comprobando) return;
    state = PorConfirmar(comprobando: true, motivo: envio.motivo);
    final resultado = await _buscarEnHistorial();
    if (ref.mounted) _publicar(resultado);
  }

  void _publicar(EnvioSolicitud resultado) {
    state = resultado;
    if (resultado is Confirmada) ref.invalidate(vacacionesViewModelProvider);
  }

  /// Revalida con los permisos, el día y el estado de ahora (la hoja pudo
  /// quedar abierta a medianoche o la solicitud cambiar): `null` si todavía se
  /// puede anular; si no, el mensaje para el empleado.
  String? _motivoNoAnulable() {
    if (!ref.read(usuarioActualProvider).puede(PermisoVacaciones.anular)) {
      return 'No tienes permiso para anular.';
    }
    ref.read(businessDayProvider.notifier).check();
    final hoy = ref.read(businessDayProvider);
    final actual =
        _consultada ??
        ref.read(vacacionesViewModelProvider).value?.porId(solicitud.id) ??
        solicitud;
    if (!actual.noIniciada(hoy)) return 'Estas vacaciones ya empezaron.';
    if (!actual.puedeAnularse(hoy)) {
      return 'Esta solicitud ya no se puede anular.';
    }
    return null;
  }

  /// Solo la confirma el mismo ID en ANULADA. No lanza: lo que no se pueda
  /// consultar sigue por confirmar.
  Future<EnvioSolicitud> _buscarEnHistorial() async {
    PorConfirmar sin(SinConfirmar motivo) =>
        PorConfirmar(comprobando: false, motivo: motivo);
    bool otraSesion() => ref.read(sesionIdProvider) != _sesionEnvio;

    if (otraSesion()) return const SinEnviar();
    if (!ref.read(usuarioActualProvider).puede(PermisoVacaciones.ver)) {
      return sin(SinConfirmar.sinHistorial);
    }
    EnvioSolicitud resultado;
    try {
      final historial = await ref
          .read(vacacionesRepositoryProvider)
          .obtenerSolicitudes();
      final actual = historial.where((s) => s.id == solicitud.id).firstOrNull;
      _consultada = actual;
      resultado = switch (actual) {
        null => sin(SinConfirmar.noAparece),
        SolicitudVacaciones(estado: EstadoSolicitud.anulada) => Confirmada(
          actual,
        ),
        // No se sabe si ya está anulada: no se ofrece repetirla.
        SolicitudVacaciones(estado: EstadoSolicitud.desconocido) => sin(
          SinConfirmar.sinConexion,
        ),
        _ => sin(SinConfirmar.sinCambios),
      };
    } on Object catch (e) {
      // Sin permiso según el servidor, o no se pudo consultar.
      resultado = sin(
        e is ApiException && e.statusCode == 403
            ? SinConfirmar.sinHistorial
            : SinConfirmar.sinConexion,
      );
    }
    // Con otra sesión, ni el envío ni lo encontrado son de esta cuenta.
    return ref.mounted && otraSesion() ? const SinEnviar() : resultado;
  }
}

/// Vive mientras la hoja esté abierta.
final anulacionSolicitudViewModelProvider = NotifierProvider.autoDispose
    .family<AnulacionSolicitudViewModel, EnvioSolicitud, SolicitudVacaciones>(
      AnulacionSolicitudViewModel.new,
    );
