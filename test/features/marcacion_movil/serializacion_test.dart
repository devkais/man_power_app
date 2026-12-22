import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:man_power_app/features/asistencias/public/domain.dart';
import 'package:man_power_app/features/marcacion_movil/domain/contexto_marcacion.dart';
import 'package:man_power_app/features/marcacion_movil/domain/desafio_marcacion.dart';
import 'package:man_power_app/features/marcacion_movil/domain/intento_marcacion.dart';
import 'package:man_power_app/features/marcacion_movil/domain/resultado_marcacion.dart';
import 'package:man_power_app/features/marcacion_movil/domain/ubicacion_marcacion.dart';

import '../../support/fake_api_backend.dart';

const equipo = '0f8fad5b-d9cb-469f-a165-70867728950e';

PeticionMarcacion preparar({
  String nonce = 'kq9Zt0x2T1ubmJ8vQxj3VA',
  double latitud = -17.7834120004,
  double longitud = -63.182254999,
  double precision = 12.5,
  DateTime? hora,
}) => PeticionMarcacion.preparar(
  nonce: nonce,
  installationId: equipo,
  ubicacion: UbicacionMarcacion(
    latitud: latitud,
    longitud: longitud,
    precisionMetros: precision,
    recibidaEn: MomentoTelefono(
      utc: DateTime.utc(2026, 12, 11, 11, 58),
      monotonico: Duration.zero,
    ),
    edadAlRecibir: Duration.zero,
    simulada: false,
  ),
  fechaHoraDispositivo: hora ?? DateTime.utc(2026, 12, 11, 11, 58, 1, 987, 6),
  biometriaVerificada: false,
);

void main() {
  final fixture = jsonDecode(
    File('test/support/contrato/marcacion_movil/peticion.json')
        .readAsStringSync(),
  ) as Map<String, dynamic>;

  test('cadena canónica del ejemplo del contrato', () {
    expect(
      preparar().cadenaCanonica,
      'kq9Zt0x2T1ubmJ8vQxj3VA|-17.783412|-63.182255|2026-12-11T11:58:01Z',
    );
  });

  test('cuerpo exacto del ejemplo del contrato', () {
    final cuerpo = SolicitudMarcacion(
      peticion: preparar(),
      firma: 'MEUCIQDfirmaficticia',
      tokenIntegridad: 'token-ficticio',
    ).toJson();
    expect(jsonDecode(jsonEncode(cuerpo)), fixture);
    expect(cuerpo['latitud'], isA<double>());
    expect(cuerpo['ubicacionSimulada'], isA<bool>());
  });

  test('sin token de integridad el campo se omite', () {
    for (final token in [null, '']) {
      final cuerpo = SolicitudMarcacion(
        peticion: preparar(),
        firma: 'f',
        tokenIntegridad: token,
      ).toJson();
      expect(
        cuerpo.keys.toSet(),
        fixture.keys.toSet()..remove('tokenIntegridad'),
      );
    }
  });

  test('con el teléfono en español se usa punto decimal', () {
    final anterior = Intl.defaultLocale;
    addTearDown(() => Intl.defaultLocale = anterior);
    Intl.defaultLocale = 'es';
    expect(NumberFormat.decimalPattern().format(1.5), '1,5');
    final p = preparar(latitud: -17.5, longitud: -63);
    expect(p.cadenaCanonica, contains('|-17.500000|-63.000000|'));
    expect(
      jsonEncode(SolicitudMarcacion(peticion: p, firma: 'f').toJson()),
      contains('"latitud":-17.5,"longitud":-63.0'),
    );
  });

  test('nunca firma «-0.000000»', () {
    for (final cero in [-0.0000001, -0.0, 0.0]) {
      final p = preparar(latitud: cero, longitud: 0);
      expect(p.latitudTexto, '0.000000');
      expect(
        jsonEncode(SolicitudMarcacion(peticion: p, firma: 'f').toJson()),
        contains('"latitud":0.0,'),
      );
    }
  });

  test('el número del JSON, con 6 decimales, es el texto firmado', () {
    for (final (valor, texto) in [
      (-63.1821, '-63.182100'),
      (-17.7833, '-17.783300'),
      (-17.7834125, null),
      (0.000001, '0.000001'),
      (-0.000001, '-0.000001'),
      (0.0000014, '0.000001'),
      (89.9999996, '90.000000'),
      (-90.0, '-90.000000'),
      (12.3, '12.300000'),
    ]) {
      final p = preparar(latitud: valor, longitud: valor);
      final json = jsonEncode(
        SolicitudMarcacion(peticion: p, firma: 'f').toJson(),
      );
      // Lo que haría el servidor: leer el número y escribirlo con 6 decimales.
      final leido = jsonDecode(json) as Map<String, dynamic>;
      for (final campo in ['latitud', 'longitud']) {
        expect((leido[campo] as num).toStringAsFixed(6), p.latitudTexto);
        final crudo = RegExp('"$campo":([^,]+),').firstMatch(json)!.group(1)!;
        expect(crudo, isNot(contains(RegExp('[eE]'))), reason: '$valor');
      }
      if (texto != null) expect(p.latitudTexto, texto);
      expect(p.latitudTexto, matches(RegExp(r'^-?\d+\.\d{6}$')));
    }
  });

  test('la precisión viaja tal cual y no se firma', () {
    final p = preparar(precision: 4.7360000610351562);
    final cuerpo = SolicitudMarcacion(peticion: p, firma: 'f').toJson();
    expect(cuerpo['precisionMetros'], 4.7360000610351562);
    expect(p.cadenaCanonica, preparar().cadenaCanonica);
  });

  test('la hora se escribe en UTC aunque llegue local', () {
    final local = DateTime.utc(2026, 1, 2, 3, 4, 5).toLocal();
    expect(preparar(hora: local).fechaHoraTelefono, '2026-01-02T03:04:05Z');
  });

  test('modificar el cuerpo no altera la petición firmada', () {
    final solicitud = SolicitudMarcacion(peticion: preparar(), firma: 'f');
    solicitud.toJson()['latitud'] = 0.0;
    expect(solicitud.toJson()['latitud'], -17.783412);
  });

  test('los ejemplos del contrato se leen con los modelos', () {
    Map<String, dynamic> leer(String nombre) => jsonDecode(
      File('test/support/contrato/marcacion_movil/$nombre.json')
          .readAsStringSync(),
    ) as Map<String, dynamic>;
    final contexto = ContextoMarcacion.fromJson(leer('contexto'));
    expect(contexto.geocercas.single.nombre, 'Sucursal Centro');
    expect(contexto.ultimaMarca!.fuente, FuenteMarca.movil);
    expect(
      DesafioMarcacion.fromJson(leer('desafio')).expiraEn,
      DateTime.utc(2026, 12, 11, 11, 59, 3),
    );
    for (final (nombre, estado) in [
      ('valida', EstadoMarca.valida),
      ('pendiente', EstadoMarca.pendiente),
      ('rechazada', EstadoMarca.rechazada),
    ]) {
      final r = ResultadoMarcacion.fromJson(leer(nombre));
      expect(r.estado, estado);
      expect(r.mensaje, isNotEmpty);
      expect(r.instante, DateTime.utc(2026, 12, 11, 11, 58, 3));
    }
  });

  test('el backend falso acepta el cuerpo', () {
    final falso = FakeMarcacion(FakeServerClock(), 1);
    final desafio =
        jsonDecode(falso.desafio(equipo).body) as Map<String, dynamic>;
    final cuerpo = SolicitudMarcacion(
      peticion: preparar(
        nonce: desafio['nonce'] as String,
        hora: falso.reloj.nowUtc,
      ),
      firma: 'ZmlybWE=',
    ).toJson();
    expect(falso.registrar(equipo, {...cuerpo}).statusCode, 201);
  });
}
