import 'dart:io';

import 'package:flutter/services.dart';

/// Carga Roboto desde el SDK. La letra de las pruebas es casi el doble de
/// ancha: sirve para lo demás, no para saber si algo cabe en la pantalla.
Future<void> cargarLetraReal() async {
  final sdk = Platform.environment['FLUTTER_ROOT'];
  if (sdk == null) throw StateError('Falta FLUTTER_ROOT: usa «flutter test»');
  final carpeta = Directory('$sdk/bin/cache/artifacts/material_fonts');
  final roboto = FontLoader('Roboto');
  for (final f in carpeta.listSync().whereType<File>()) {
    final nombre = f.uri.pathSegments.last.toLowerCase();
    if (RegExp(r'^roboto-(regular|medium|bold)\.ttf$').hasMatch(nombre)) {
      roboto.addFont(f.readAsBytes().then(ByteData.sublistView));
    }
  }
  await roboto.load();
}
