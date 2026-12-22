import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:man_power_app/core/theme/app_theme.dart';
import 'package:man_power_app/core/utils/business_clock.dart';
import 'package:man_power_app/features/asistencias/domain/asistencia.dart';
import 'package:man_power_app/features/asistencias/domain/jornada_en_vivo.dart';
import 'package:man_power_app/features/asistencias/presentation/widgets/marca_fila.dart';
import 'package:man_power_app/features/asistencias/presentation/widgets/trabajado_en_vivo.dart';

Widget _app(Widget hijo) => MaterialApp(
  theme: AppTheme.light,
  home: Scaffold(body: SingleChildScrollView(child: hijo)),
);

Marcacion _movil(
  EstadoMarca? estado, {
  String? codigo,
  List<String> motivos = const [],
}) => Marcacion(
  instante: DateTime.utc(2026, 12, 8, 21, 5),
  fuente: FuenteMarca.movil,
  fuenteCodigo: 'MOVIL',
  estado: estado,
  estadoCodigo: codigo ?? estado?.codigo,
  sucursal: 'Sucursal Centro',
  motivos: motivos,
);

void main() {
  testWidgets(
    'una marca del celular muestra icono, sucursal, estado y motivo',
    (tester) async {
      await tester.pumpWidget(
        _app(
          MarcaFila(
            marca: _movil(EstadoMarca.pendiente, motivos: ['PRECISION_BAJA']),
          ),
        ),
      );
      expect(find.byIcon(Icons.smartphone_rounded), findsOneWidget);
      expect(find.text('17:05'), findsOneWidget);
      expect(find.textContaining('Sucursal Centro'), findsOneWidget);
      expect(find.text('En revisión'), findsOneWidget);
      expect(find.text('Precisión GPS insuficiente'), findsOneWidget);
    },
  );

  testWidgets('estados: válida, aprobada, rechazada y desconocida', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        Column(
          children: [
            MarcaFila(marca: _movil(EstadoMarca.valida)),
            MarcaFila(marca: _movil(EstadoMarca.aprobada)),
            MarcaFila(
              marca: _movil(
                EstadoMarca.rechazada,
                motivos: ['FUERA_DE_RADIO', 'CODIGO_NUEVO'],
              ),
            ),
            MarcaFila(
              marca: _movil(EstadoMarca.desconocido, codigo: 'EN_AUDITORIA'),
            ),
          ],
        ),
      ),
    );
    expect(find.text('Válida'), findsOneWidget);
    expect(find.text('Aprobada por RRHH'), findsOneWidget);
    expect(find.text('Rechazada'), findsOneWidget);
    expect(find.text('Fuera del radio permitido'), findsOneWidget);
    expect(find.text('CODIGO_NUEVO'), findsOneWidget);
    expect(find.text('EN_AUDITORIA'), findsOneWidget);
  });

  testWidgets('una marca del reloj muestra el reloj y no tiene estado', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        MarcaFila(
          marca: Marcacion(
            instante: DateTime.utc(2026, 12, 8, 17, 3),
            dispositivo: 'Recepción',
          ),
        ),
      ),
    );
    expect(find.byIcon(Icons.access_time_rounded), findsOneWidget);
    expect(find.textContaining('Recepción'), findsOneWidget);
    expect(find.text('Válida'), findsNothing);
  });

  testWidgets('la nota identifica estimaciones, provisionales y revisión', (
    tester,
  ) async {
    Future<void> mostrar(JornadaEnVivo j) =>
        tester.pumpWidget(_app(NotaOrigenJornada(jornada: j)));

    await mostrar(
      const JornadaEnVivo(
        origen: OrigenJornada.estimacion,
        marcas: [450, null],
        marcasEnRevision: 2,
      ),
    );
    expect(find.textContaining('Estimado con tus marcas'), findsOneWidget);
    expect(find.text('2 marcas en revisión no suman tiempo.'), findsOneWidget);

    // Sin marcas que sumar no hay nada estimado.
    await mostrar(
      const JornadaEnVivo(
        origen: OrigenJornada.estimacion,
        marcas: [null, null],
        marcasEnRevision: 1,
      ),
    );
    expect(find.textContaining('Estimado'), findsNothing);
    expect(find.text('1 marca en revisión no suma tiempo.'), findsOneWidget);

    await mostrar(const JornadaEnVivo(origen: OrigenJornada.insuficiente));
    expect(find.textContaining('información suficiente'), findsOneWidget);

    await mostrar(
      const JornadaEnVivo(
        origen: OrigenJornada.oficial,
        inicioTramoAbierto: 450,
      ),
    );
    expect(find.textContaining('tramo en curso'), findsOneWidget);

    await mostrar(const JornadaEnVivo(origen: OrigenJornada.oficial));
    expect(find.byType(Text), findsNothing);
  });

  testWidgets('el contador avanza al cambiar el minuto, no cada segundo', (
    tester,
  ) async {
    var ahora = DateTime.utc(2026, 12, 8, 13, 0, 30); // 09:00:30 en Bolivia
    BusinessClock.nowUtc = () => ahora;
    addTearDown(BusinessClock.reset);
    await tester.pumpWidget(
      _app(
        const TrabajadoEnVivo(
          jornada: JornadaEnVivo(
            origen: OrigenJornada.estimacion,
            marcas: [450, null],
            inicioTramoAbierto: 450,
          ),
        ),
      ),
    );
    expect(find.textContaining('1h 30m'), findsOneWidget);
    expect(find.bySemanticsLabel('1h 30m estimadas hoy'), findsOneWidget);

    ahora = ahora.add(const Duration(seconds: 29));
    await tester.pump(const Duration(seconds: 29));
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(find.textContaining('1h 30m'), findsOneWidget);

    ahora = ahora.add(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('1h 31m'), findsOneWidget);
  });
}
