import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/extensions/context_extensions.dart';
import '../../../core/theme/tokens/app_spacing.dart';
import '../../../core/widgets/widgets.dart';
import 'actualizacion_view_model.dart';

/// Hoja para instalar la versión nueva: novedades, descarga con avance,
/// verificación y, si algo falla, la descarga desde el navegador.
Future<void> showActualizarSheet(BuildContext context) =>
    showAppBottomSheet<void>(context, builder: (_) => const ActualizarSheet());

class ActualizarSheet extends ConsumerStatefulWidget {
  const ActualizarSheet({super.key});

  @override
  ConsumerState<ActualizarSheet> createState() => _ActualizarSheetState();
}

class _ActualizarSheetState extends ConsumerState<ActualizarSheet>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // Al volver del ajuste de permisos, se sigue con la instalación.
  @override
  void didChangeAppLifecycleState(AppLifecycleState estado) {
    if (estado == AppLifecycleState.resumed &&
        ref.read(actualizacionViewModelProvider).fase ==
            FaseActualizacion.necesitaPermiso) {
      ref.read(actualizacionViewModelProvider.notifier).actualizar();
    }
  }

  @override
  Widget build(BuildContext context) {
    final estado = ref.watch(actualizacionViewModelProvider);
    final controller = ref.read(actualizacionViewModelProvider.notifier);
    final version = estado.disponible;
    final variant = context.colors.onSurfaceVariant;

    if (version == null) {
      return BottomSheetLayout(
        title: 'Actualización',
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.lg),
            child: Text(
              estado.sinRevisar
                  ? 'No se pudo revisar si hay una versión nueva. Revisa tu '
                        'conexión o mira la página de descargas.'
                  : 'Ya tienes la última versión de KAIS.',
              textAlign: TextAlign.center,
              style: context.text.bodyMedium?.copyWith(color: variant),
            ),
          ),
          if (estado.sinRevisar)
            Center(
              child: LinkButton(
                label: 'Abrir página de descargas',
                onPressed: controller.abrirPagina,
                small: true,
              ),
            ),
        ],
      );
    }

    final mb = ((estado.apk?.bytes ?? 0) / (1024 * 1024)).toStringAsFixed(1);
    final ocupado =
        estado.fase == FaseActualizacion.descargando ||
        estado.fase == FaseActualizacion.verificando;

    return BottomSheetLayout(
      title: 'Versión ${version.versionName}',
      subtitle: Text(
        'Descarga de $mb MB desde GitHub',
        style: context.text.bodyMedium?.copyWith(color: variant),
      ),
      children: [
        if (version.notas.isNotEmpty)
          GroupedList(
            header: 'Novedades',
            children: [
              for (final n in version.notas)
                GroupedTile(icon: Icons.auto_awesome_outlined, title: n),
            ],
          ),
        const SizedBox(height: AppSpacing.lg),
        switch (estado.fase) {
          FaseActualizacion.descargando => _Avance(
            texto: 'Descargando… ${(estado.progreso * 100).round()}%',
            valor: estado.progreso,
          ),
          FaseActualizacion.verificando => const _Avance(
            texto: 'Verificando el archivo…',
          ),
          FaseActualizacion.necesitaPermiso => const FeedbackBanner(
            message:
                'Para instalar, permite «Instalar apps desconocidas» para '
                'KAIS en el ajuste que se abrirá y vuelve a la app.',
            type: FeedbackType.warning,
          ),
          FaseActualizacion.instalando => const FeedbackBanner(
            message: 'Confirma la instalación en la ventana de Android.',
            type: FeedbackType.success,
          ),
          FaseActualizacion.error => FeedbackBanner(
            message: estado.error ?? 'No se pudo actualizar.',
            type: FeedbackType.error,
          ),
          FaseActualizacion.inactiva => const SizedBox.shrink(),
        },
        const SizedBox(height: AppSpacing.lg),
        if (estado.fase == FaseActualizacion.necesitaPermiso)
          PrimaryButton(
            label: 'Abrir ajuste',
            icon: Icons.settings_outlined,
            onPressed: controller.pedirPermiso,
          )
        else
          PrimaryButton(
            label: switch (estado.fase) {
              FaseActualizacion.error => 'Intentar de nuevo',
              FaseActualizacion.instalando => 'Abrir instalador otra vez',
              _ => 'Actualizar ahora',
            },
            icon: Icons.system_update_rounded,
            loading: ocupado,
            onPressed: ocupado ? null : controller.actualizar,
          ),
        const SizedBox(height: AppSpacing.sm),
        Center(
          child: LinkButton(
            label: 'Descargar desde el navegador',
            onPressed: controller.abrirPagina,
            small: true,
          ),
        ),
      ],
    );
  }
}

class _Avance extends StatelessWidget {
  const _Avance({required this.texto, this.valor});

  final String texto;
  final double? valor;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(texto, style: context.text.bodyMedium),
        const SizedBox(height: AppSpacing.sm),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(value: valor, minHeight: 6),
        ),
      ],
    );
  }
}
