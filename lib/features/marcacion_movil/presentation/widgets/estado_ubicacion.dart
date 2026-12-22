import 'package:flutter/material.dart';

import '../../../../core/extensions/context_extensions.dart';
import '../../../../core/theme/tokens/app_spacing.dart';
import '../../../../core/widgets/widgets.dart';
import '../../domain/evaluacion_geocerca.dart';
import '../../domain/resultado_marcacion.dart';
import '../marcacion_state.dart';
import '../marcacion_view_model.dart';
import 'indicador_progreso.dart';
import 'tarjeta_sucursal.dart';

/// Fila de la ubicación: la sucursal más cercana o que se está buscando. Si
/// falta un permiso o el GPS no hay fila: lo dice [AccionMarcar]. Con
/// [enCurso] se conserva para que la hoja no salte.
Widget? filaUbicacion(EstadoUbicacion estado, {required bool enCurso}) =>
    switch (estado) {
      final UbicacionLista lista => TarjetaSucursal(ubicacion: lista),
      UbicacionSinComprobar() ||
      BuscandoUbicacion() => const FilaProgreso('Buscando ubicación…'),
      _ when enCurso => const FilaProgreso('Buscando ubicación…'),
      PermisoPendiente() || UbicacionSinSenal() || UbicacionBloqueada() => null,
    };

/// Un único mensaje (o ninguno) y el botón que corresponde a cada estado.
class AccionMarcar extends StatelessWidget {
  const AccionMarcar({super.key, required this.estado, required this.vm});

  final MarcacionState estado;
  final MarcacionViewModel vm;

  @override
  Widget build(BuildContext context) {
    final paso = _paso();
    final enCurso = estado.envio.enCurso;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (paso.mensaje case final mensaje?) ...[
          if (paso.advierte)
            FeedbackBanner(message: mensaje, type: FeedbackType.warning)
          else
            Semantics(
              // Nodo propio: si no, se anunciaría la hoja entera.
              container: true,
              liveRegion: true,
              child: Text(
                mensaje,
                textAlign: TextAlign.center,
                style: context.text.bodyLarge?.copyWith(
                  color: context.colors.onSurfaceVariant,
                ),
              ),
            ),
          const SizedBox(height: AppSpacing.lg),
        ],
        Semantics(
          liveRegion: enCurso,
          child: PrimaryButton(
            label: paso.boton,
            icon: paso.icono,
            loading: enCurso && !MediaQuery.disableAnimationsOf(context),
            onPressed: paso.accion,
          ),
        ),
        if (paso.otra case (final texto, final accion)?) ...[
          const SizedBox(height: AppSpacing.md),
          Center(
            child: LinkButton(
              label: texto,
              trailingIcon: null,
              onPressed: accion,
            ),
          ),
        ],
      ],
    );
  }

  _Paso _paso() {
    final contexto = estado.contexto;
    final ubicacion = estado.ubicacion;
    if (estado.envio.enCurso) {
      return _Paso(
        // La advertencia ya leída se queda: quitarla movería la hoja.
        mensaje: ubicacion is UbicacionLista ? _advertencia(ubicacion) : null,
        advierte: true,
        icono: Icons.hourglass_top_rounded,
        boton: switch (estado.envio) {
          VerificandoBiometria() => 'Confirma tu huella o rostro',
          Enviando() => 'Registrando…',
          _ => 'Preparando…',
        },
      );
    }
    if (contexto == null) return const _Paso();
    if (estado.errorContexto case final error?) {
      return _Paso(
        mensaje: textoSinContexto(error),
        boton: 'Reintentar',
        icono: Icons.refresh_rounded,
        accion: vm.reintentar,
      );
    }
    if (!contexto.habilitada) {
      return const _Paso(
        mensaje: 'La marcación desde el celular no está habilitada.',
      );
    }
    if (contexto.geocercas.isEmpty) {
      return const _Paso(mensaje: 'No hay sucursales habilitadas para marcar.');
    }
    final permitir = _Paso(
      mensaje: 'Solo usamos tu ubicación precisa mientras marcas.',
      boton: 'Permitir ubicación',
      icono: Icons.my_location_rounded,
      accion: vm.permitirUbicacion,
    );
    return switch (ubicacion) {
      UbicacionSinComprobar() || BuscandoUbicacion() => const _Paso(),
      PermisoPendiente() ||
      UbicacionBloqueada(causa: CausaUbicacion.permisoDenegado) => permitir,
      UbicacionSinSenal() ||
      UbicacionBloqueada(causa: CausaUbicacion.sinPosicion) => _Paso(
        mensaje: 'No encontramos tu ubicación.',
        boton: 'Reintentar',
        icono: Icons.refresh_rounded,
        accion: vm.reintentarUbicacion,
      ),
      UbicacionBloqueada(causa: CausaUbicacion.permisoBloqueado) => _Paso(
        mensaje: 'Permite la ubicación precisa en Ajustes.',
        boton: 'Abrir Ajustes',
        icono: Icons.settings_outlined,
        accion: () => vm.abrirAjustes(CausaUbicacion.permisoBloqueado),
      ),
      UbicacionBloqueada(causa: CausaUbicacion.gpsApagado) => _Paso(
        mensaje: 'Activa la ubicación precisa para marcar.',
        boton: 'Activar ubicación',
        icono: Icons.location_on_outlined,
        accion: () => vm.abrirAjustes(CausaUbicacion.gpsApagado),
        // Encender el GPS desde el panel rápido no avisa a la app.
        otra: ('Reintentar', vm.reintentarUbicacion),
      ),
      UbicacionBloqueada(causa: CausaUbicacion.soloAproximada) => _Paso(
        mensaje: 'Activa la ubicación precisa para marcar.',
        boton: 'Abrir Ajustes',
        icono: Icons.settings_outlined,
        accion: () => vm.abrirAjustes(CausaUbicacion.soloAproximada),
        otra: ('Permitir precisa', vm.permitirUbicacion),
      ),
      final UbicacionLista lista => _Paso(
        mensaje: _advertencia(lista),
        // Fuera del área no hay nada que decidir: basta decir qué hacer.
        advierte: lista.evaluacion.decision != DecisionGeocerca.bloquear,
        accion: estado.puedeMarcar ? vm.marcar : null,
      ),
    };
  }

  static String? _advertencia(UbicacionLista u) =>
      switch (u.evaluacion.decision) {
        DecisionGeocerca.bloquear => 'Acércate para marcar.',
        _ when u.posicion.simulada =>
          'Ubicación simulada: tu marca será rechazada.',
        DecisionGeocerca.advertir when u.precisionBaja =>
          'Señal GPS débil. Tu marca podría quedar en revisión.',
        DecisionGeocerca.advertir =>
          'Estás en el límite del área. Tu marca podría quedar en revisión.',
        DecisionGeocerca.permitir => null,
      };
}

/// Por qué no se pudo pedir el contexto.
String textoSinContexto(Object error) => switch (error) {
  SinRespuestaConcluyente(sinRed: false) => 'No pudimos actualizar.',
  ErrorMarcacion(:final message) => message,
  _ => 'No pudimos actualizar.',
};

/// Sin [accion] el botón «Marcar asistencia» se ve deshabilitado.
@immutable
class _Paso {
  const _Paso({
    this.mensaje,
    this.advierte = false,
    this.boton = 'Marcar asistencia',
    this.icono = Icons.smartphone_rounded,
    this.accion,
    this.otra,
  });

  final String? mensaje;
  final bool advierte;
  final String boton;
  final IconData icono;
  final VoidCallback? accion;
  final (String, VoidCallback)? otra;
}
