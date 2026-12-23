import '../../domain/acceso_biometrico.dart';

/// Cómo se llama la biometría de cada celular. Android no dice qué sensor
/// tiene: se nombran los dos.
extension TextosAcceso on TipoBiometria {
  String get acceso => switch (this) {
    TipoBiometria.faceId => 'Acceso con Face ID',
    TipoBiometria.touchId => 'Acceso con Touch ID',
    _ => 'Acceso biométrico',
  };

  String get activar => switch (this) {
    TipoBiometria.faceId => 'Activar Face ID',
    TipoBiometria.touchId => 'Activar Touch ID',
    _ => 'Activar acceso biométrico',
  };

  String get entrar => switch (this) {
    TipoBiometria.faceId => 'Entrar con Face ID',
    TipoBiometria.touchId => 'Entrar con Touch ID',
    _ => 'Entrar con huella o rostro',
  };

  String get uso => switch (this) {
    TipoBiometria.faceId => 'Usa Face ID para entrar a KAIS.',
    TipoBiometria.touchId => 'Usa Touch ID para entrar a KAIS.',
    _ => 'Usa tu huella o rostro para entrar a KAIS.',
  };

  String get advertencia => switch (this) {
    TipoBiometria.faceId =>
      'Cualquier rostro registrado en este celular podrá acceder.',
    TipoBiometria.touchId =>
      'Cualquier huella registrada en este celular podrá acceder.',
    _ => 'Cualquier huella o rostro registrado en este celular podrá acceder.',
  };
}
