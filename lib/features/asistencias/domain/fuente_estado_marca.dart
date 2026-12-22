import '../../../shared/domain/tono_estado.dart';

/// Origen de una marca o de la entrada/salida de un tramo (`fuente`,
/// `entradaFuente`, `salidaFuente`).
///
/// El contrato original no informa la fuente: esas marcas solo traen fecha y
/// dispositivo y se interpretan como [biometrico]. Una fuente que la app aún
/// no conoce es [desconocida] (conserva su texto en `fuenteCodigo`).
enum FuenteMarca {
  /// Reloj biométrico (ZKTeco). La app solo se ocupa del celular: en pantalla
  /// no se nombra el equipo.
  biometrico('BIOMETRICO', 'En la empresa'),

  /// Celular del empleado.
  movil('MOVIL', 'Celular'),

  /// Corrección o regularización hecha por RRHH.
  manual('MANUAL', 'Corrección de RRHH'),

  /// Valor que la app aún no conoce.
  desconocida('', 'Otra fuente');

  const FuenteMarca(this.codigo, this.etiqueta);

  final String codigo;
  final String etiqueta;

  /// `null` (campo ausente) es el contrato original: biométrico.
  static FuenteMarca deMarcacion(String? codigo) =>
      codigo == null ? biometrico : fromCodigo(codigo);

  static FuenteMarca fromCodigo(String codigo) =>
      values.firstWhere((f) => f.codigo == codigo, orElse: () => desconocida);
}

/// Estado de una marca del celular (`estado` de las marcaciones).
///
/// Las del reloj no tienen estado (`null`). Un estado nuevo es [desconocido]
/// y la marca conserva el texto original en `estadoCodigo`.
enum EstadoMarca {
  valida('VALIDA', 'Válida', TonoEstado.positivo),
  pendiente('PENDIENTE', 'En revisión', TonoEstado.advertencia),
  aprobada('APROBADA', 'Aprobada por RRHH', TonoEstado.informativo),
  rechazada('RECHAZADA', 'Rechazada', TonoEstado.negativo),
  desconocido('', 'Desconocido', TonoEstado.neutro);

  const EstadoMarca(this.codigo, this.etiqueta, this.tono);

  final String codigo;
  final String etiqueta;
  final TonoEstado tono;

  static EstadoMarca fromCodigo(String codigo) =>
      values.firstWhere((e) => e.codigo == codigo, orElse: () => desconocido);
}

/// Texto legible de un motivo de revisión o rechazo (`motivos[]`). Un código
/// que la app no conoce se muestra tal cual llega.
String textoMotivoMarca(String codigo) => switch (codigo) {
  'FUERA_DE_RADIO' => 'Fuera del radio permitido',
  'UBICACION_SIMULADA' => 'Ubicación simulada detectada',
  'INTEGRIDAD_FALLIDA' => 'El celular no pasó la verificación de seguridad',
  'SUCURSAL_SIN_GEOCERCA' => 'No hay sucursales habilitadas para marcar',
  'PRECISION_BAJA' => 'Precisión GPS insuficiente',
  'INTEGRIDAD_NO_DISPONIBLE' => 'No se pudo verificar la seguridad del celular',
  'HORA_TELEFONO_DESFASADA' => 'La hora del celular está desfasada',
  'BIOMETRIA_FALTANTE' => 'Falta la verificación con huella o rostro',
  _ => codigo,
};
