import 'package:flutter/material.dart';

import '../../../core/extensions/context_extensions.dart';
import '../../../core/theme/tokens/app_spacing.dart';
import '../../../core/widgets/widgets.dart';

enum OpcionSalir { bloquear, cerrarSesion }

/// Con el acceso biométrico activo: salir sin perder la sesión o cerrarla del
/// todo. `null` si se canceló.
Future<OpcionSalir?> showSalirSheet(BuildContext context) =>
    showAppBottomSheet<OpcionSalir>(
      context,
      builder: (context) => BottomSheetLayout(
        title: '¿Quieres salir?',
        children: [
          Text(
            'Si cierras sesión, tendrás que volver a ingresar tu contraseña.',
            style: context.text.bodyMedium?.copyWith(
              color: context.colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: AppSpacing.xl),
          PrimaryButton(
            label: 'Bloquear KAIS',
            icon: Icons.lock_outline_rounded,
            onPressed: () => Navigator.pop(context, OpcionSalir.bloquear),
          ),
          const SizedBox(height: AppSpacing.xs),
          TextButton(
            onPressed: () => Navigator.pop(context, OpcionSalir.cerrarSesion),
            style: TextButton.styleFrom(foregroundColor: context.colors.error),
            child: const Text('Cerrar sesión'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancelar'),
          ),
        ],
      ),
    );
