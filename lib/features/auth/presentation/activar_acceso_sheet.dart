import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/extensions/context_extensions.dart';
import '../../../core/theme/tokens/app_spacing.dart';
import '../../../core/widgets/widgets.dart';
import '../domain/acceso_biometrico.dart';
import 'acceso_biometrico_view_model.dart';
import 'widgets/textos_acceso.dart';

/// Ofrece entrar con huella o rostro. `true` si quedó activado, `false` si se
/// eligió «Ahora no» y `null` si se cerró sin decidir.
Future<bool?> showActivarAccesoSheet(BuildContext context) =>
    showAppBottomSheet<bool>(
      context,
      builder: (_) => const _ActivarAccesoSheet(),
    );

class _ActivarAccesoSheet extends ConsumerStatefulWidget {
  const _ActivarAccesoSheet();

  @override
  ConsumerState<_ActivarAccesoSheet> createState() =>
      _ActivarAccesoSheetState();
}

class _ActivarAccesoSheetState extends ConsumerState<_ActivarAccesoSheet> {
  bool _ocupado = false;
  String? _aviso;

  Future<void> _activar() async {
    setState(() {
      _ocupado = true;
      _aviso = null;
    });
    final cambio = await ref.read(accesoBiometricoProvider.notifier).activar();
    if (!mounted) return;
    if (cambio.hecho) {
      // Si ya se está cerrando, no se cierra la pantalla que hay debajo.
      if (ModalRoute.of(context)?.isCurrent ?? false) {
        Navigator.of(context).pop(true);
      }
      return;
    }
    setState(() {
      _ocupado = false;
      _aviso = cambio.aviso;
    });
  }

  @override
  Widget build(BuildContext context) {
    final tipo = ref.watch(tipoBiometriaProvider).value ?? TipoBiometria.otra;
    return BottomSheetLayout(
      title: tipo.activar,
      children: [
        Text(tipo.uso, style: context.text.bodyLarge),
        const SizedBox(height: AppSpacing.xs),
        Text(
          tipo.advertencia,
          style: context.text.bodyMedium?.copyWith(
            color: context.colors.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: AppSpacing.xl),
        FeedbackBanner(message: _aviso, type: FeedbackType.error),
        if (_aviso != null) const SizedBox(height: AppSpacing.lg),
        PrimaryButton(
          label: tipo.activar,
          loading: _ocupado,
          onPressed: _activar,
        ),
        const SizedBox(height: AppSpacing.xs),
        TextButton(
          onPressed: _ocupado ? null : () => Navigator.of(context).pop(false),
          child: const Text('Ahora no'),
        ),
      ],
    );
  }
}
