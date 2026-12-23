import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/widgets/widgets.dart';
import '../../domain/acceso_biometrico.dart';
import '../acceso_biometrico_view_model.dart';
import '../activar_acceso_sheet.dart';
import 'textos_acceso.dart';

/// Preferencia «Acceso biométrico» de Perfil. Activar y desactivar piden la
/// huella o el rostro; la sesión no cambia.
class FilaAccesoBiometrico extends ConsumerStatefulWidget {
  const FilaAccesoBiometrico({super.key});

  @override
  ConsumerState<FilaAccesoBiometrico> createState() =>
      _FilaAccesoBiometricoState();
}

class _FilaAccesoBiometricoState extends ConsumerState<FilaAccesoBiometrico> {
  String? _aviso;

  Future<void> _cambiar(bool activar) async {
    setState(() => _aviso = null);
    if (activar) {
      await showActivarAccesoSheet(context);
      return;
    }
    final cambio = await ref
        .read(accesoBiometricoProvider.notifier)
        .desactivar();
    if (mounted) setState(() => _aviso = cambio.aviso);
  }

  @override
  Widget build(BuildContext context) {
    final activo = ref.watch(accesoBiometricoProvider.select((s) => s.activo));
    final tipo = ref.watch(tipoBiometriaProvider).value ?? TipoBiometria.otra;
    return GroupedTile(
      icon: tipo == TipoBiometria.faceId
          ? Icons.face_rounded
          : Icons.fingerprint_rounded,
      title: tipo.acceso,
      subtitle: _aviso,
      trailing: AppToggle(
        value: activo,
        semanticLabel: tipo.acceso,
        onChanged: _cambiar,
      ),
    );
  }
}
