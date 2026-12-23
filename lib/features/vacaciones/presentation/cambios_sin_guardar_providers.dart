import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Los formularios abiertos y si cada uno tiene cambios sin guardar. El texto
/// del motivo vive en la hoja, así que es ella quien responde.
class CambiosSinGuardar {
  final _formularios = <Object, bool Function()>{};

  void registrar(Object formulario, bool Function() cambiado) =>
      _formularios[formulario] = cambiado;

  void retirar(Object formulario) => _formularios.remove(formulario);

  /// Se perdería algo al terminar la sesión.
  bool get hay => _formularios.values.any((cambiado) => cambiado());
}

final cambiosSinGuardarProvider = Provider<CambiosSinGuardar>(
  (ref) => CambiosSinGuardar(),
);
