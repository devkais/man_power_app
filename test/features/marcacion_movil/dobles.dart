import 'package:man_power_app/core/utils/dates.dart';
import 'package:man_power_app/features/asistencias/public/domain.dart';
import 'package:man_power_app/features/marcacion_movil/domain/contexto_marcacion.dart';
import 'package:man_power_app/features/marcacion_movil/domain/desafio_marcacion.dart';
import 'package:man_power_app/features/marcacion_movil/domain/geocerca.dart';
import 'package:man_power_app/features/marcacion_movil/domain/intento_marcacion.dart';
import 'package:man_power_app/features/marcacion_movil/domain/marcacion_repository.dart';
import 'package:man_power_app/features/marcacion_movil/domain/resultado_marcacion.dart';
import 'package:man_power_app/features/marcacion_movil/domain/servicios_marcacion.dart';
import 'package:man_power_app/features/marcacion_movil/domain/ubicacion_marcacion.dart';

/// Viernes 11 de diciembre de 2026, 07:58 en Bolivia.
final inicio = DateTime.utc(2026, 12, 11, 11, 58);

const centro = Geocerca(
  nombre: 'Centro',
  latitud: -17.7833,
  longitud: -63.1821,
  radioMetros: 50,
  precisionMaximaMetros: 50,
);

ContextoMarcacion contexto({
  bool habilitada = true,
  List<Geocerca> geocercas = const [centro],
  BiometriaRequerida biometria = BiometriaRequerida.ninguna,
  Marcacion? ultima,
  DateTime? hora,
}) => ContextoMarcacion(
  horaServidor: hora ?? inicio,
  habilitada: habilitada,
  geocercas: geocercas,
  biometria: biometria,
  ultimaMarca: ultima,
);

Marcacion marca(
  DateTime instante, {
  FuenteMarca fuente = FuenteMarca.movil,
  EstadoMarca? estado = EstadoMarca.valida,
}) => Marcacion(
  instante: instante,
  fuente: fuente,
  fuenteCodigo: fuente.codigo,
  estado: fuente == FuenteMarca.movil ? estado : null,
);

RegistrosPeriodo registros(
  PeriodoAsistencia periodo,
  List<Marcacion> marcas, {
  bool completo = true,
}) => RegistrosPeriodo(
  periodo: periodo,
  marcas: [
    for (final m in marcas)
      if (!Dates.dateOnly(m.fecha).isBefore(periodo.inicio) &&
          !Dates.dateOnly(m.fecha).isAfter(periodo.fin))
        m,
  ],
  total: marcas.length,
  inconsistencias: completo ? const [] : const ['Faltan páginas.'],
);

ResultadoMarcacion resultado(EstadoMarca estado) => ResultadoMarcacion(
  id: 'id',
  estado: estado,
  estadoCodigo: estado.codigo,
  instante: inicio,
  mensaje: 'mensaje del servidor',
);

/// Repositorio con respuestas programadas. [respuestas] del registro:
/// un [ResultadoMarcacion] o el objeto a lanzar.
class RepositorioDoble implements MarcacionRepository {
  RepositorioDoble({ContextoMarcacion? actual, List<Object>? respuestas})
    : actual = actual ?? contexto(),
      respuestas = respuestas ?? [resultado(EstadoMarca.valida)];

  ContextoMarcacion actual;
  Object? falloContexto;
  final List<Object> respuestas;
  final llamadas = <String>[];
  final enviadas = <SolicitudMarcacion>[];
  int _desafios = 0;
  void Function()? alEnviar;
  void Function()? alDesafiar;

  @override
  Future<ContextoMarcacion> obtenerContexto() async {
    llamadas.add('contexto');
    if (falloContexto case final fallo?) throw fallo;
    return actual;
  }

  @override
  Future<DesafioMarcacion> solicitarDesafio() async {
    llamadas.add('desafio');
    alDesafiar?.call();
    return DesafioMarcacion(
      nonce: 'nonce-${++_desafios}',
      expiraEn: inicio.add(DesafioMarcacion.vigencia),
    );
  }

  @override
  Future<ResultadoMarcacion> registrar(SolicitudMarcacion solicitud) async {
    llamadas.add('registrar');
    enviadas.add(solicitud);
    alEnviar?.call();
    final r = respuestas.removeAt(0);
    if (r is ResultadoMarcacion) return r;
    throw r;
  }
}

class TelefonoDoble
    implements
        ServicioFirma,
        ServicioIntegridad,
        ServicioBiometria,
        ServicioUbicacion,
        RelojMarcacion {
  DateTime dispositivo = inicio;
  DateTime servidor = inicio;
  @override
  bool sincronizado = true;

  /// Cuánto se adelanta el cronómetro respecto a [dispositivo].
  Duration monotonico = Duration.zero;
  Duration edadPosicion = Duration.zero;
  ResultadoBiometria biometriaDa = ResultadoBiometria.verificada;
  Object? falloBiometria;
  int biometrias = 0;
  int posiciones = 0;
  final firmadas = <String>[];
  Object? falloFirma;
  Object? falloToken;
  void Function()? alFirmar;
  void Function()? alVerificar;
  void Function()? alPedirToken;
  double latitud = centro.latitud;

  UbicacionMarcacion posicion() => UbicacionMarcacion(
    latitud: latitud,
    longitud: centro.longitud,
    precisionMetros: 10,
    recibidaEn: momento(),
    edadAlRecibir: edadPosicion,
    simulada: false,
  );

  @override
  Future<String> installationId() async =>
      '0f8fad5b-d9cb-469f-a165-70867728950e';

  @override
  Future<String> firmar(String cadena) async {
    if (falloFirma case final fallo?) throw fallo;
    firmadas.add(cadena);
    alFirmar?.call();
    // Base64, como la firma real: `firma001`, `firma002`…
    return 'firma${'${firmadas.length}'.padLeft(3, '0')}';
  }

  @override
  Future<String?> token(String cadenaFirmada) async {
    alPedirToken?.call();
    if (falloToken case final fallo?) throw fallo;
    return 'token-${firmadas.length}';
  }

  @override
  Future<void> preparar() async {}

  @override
  Future<ResultadoBiometria> verificar() async {
    biometrias++;
    alVerificar?.call();
    if (falloBiometria case final fallo?) throw fallo;
    return biometriaDa;
  }

  @override
  Future<CausaUbicacion?> estadoPermiso() async => null;

  @override
  Future<CausaUbicacion?> pedirPermiso() async => null;

  @override
  Stream<UbicacionMarcacion> observar() => Stream.value(posicion());

  @override
  Future<UbicacionMarcacion> obtenerPosicion() async {
    posiciones++;
    return posicion();
  }

  @override
  MomentoTelefono momento() =>
      MomentoTelefono(utc: dispositivo, monotonico: monotonico);

  @override
  DateTime servidorUtc() => servidor;
}
