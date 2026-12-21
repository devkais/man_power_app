import 'package:flutter_test/flutter_test.dart';
import 'package:man_power_app/features/vacaciones/domain/borrador_solicitud.dart';
import 'package:man_power_app/features/vacaciones/domain/vacaciones.dart';

DiaSolicitud _dia(
  int mes,
  int dia, [
  JornadaVacacion jornada = JornadaVacacion.completa,
]) => DiaSolicitud(fecha: DateTime(2027, mes, dia), jornada: jornada);

SolicitudVacaciones _solicitud({
  int id = 7,
  EstadoSolicitud estado = EstadoSolicitud.pendiente,
  List<DiaSolicitud>? dias,
  String? motivo,
  int? reprogramadaDesdeId,
}) {
  final d = dias ?? [_dia(1, 11), _dia(1, 13, JornadaVacacion.tarde)];
  return SolicitudVacaciones(
    id: id,
    cuentaId: 1,
    empleadoId: 1042,
    empleadoNombre: 'Mariana García',
    tipoVacacionId: 1,
    tipoVacacionCodigo: 'VA',
    tipoVacacionNombre: 'Vacación anual',
    descuentaSaldo: true,
    origen: OrigenSolicitud.solicitada,
    estado: estado,
    cantidadDias: totalDias(d),
    fechaDesde: d.first.fecha,
    fechaHasta: d.last.fecha,
    fechaCreacion: DateTime(2026, 12, 1),
    motivoSolicitud: motivo,
    reprogramadaDesdeId: reprogramadaDesdeId,
    dias: d,
  );
}

SaldoVacaciones _saldo(double saldo, {double pendientes = 0}) =>
    SaldoVacaciones(
      cuenta: CuentaVacaciones(
        cuentaId: 1,
        empleadoId: 1042,
        empleadoNombre: 'Mariana García',
        saldo: saldo,
        saldoNegativo: saldo < 0,
        deudaAnticipada: 0,
        totalAdquirido: 15,
        totalAjustes: 0,
      ),
      pendientes: pendientes,
    );

void main() {
  // Martes 8 de diciembre de 2026.
  final martes = DateTime(2026, 12, 8);
  // Sábado 12 de diciembre de 2026.
  final sabado = DateTime(2026, 12, 12);

  group('BorradorSolicitud', () {
    test('nueva: hoy y el siguiente día hábil, jornada completa', () {
      final b = BorradorSolicitud.inicial(hoy: martes);
      expect(b.inicio, DateTime(2026, 12, 8));
      expect(b.fin, DateTime(2026, 12, 9));
      expect(b.dias, hasLength(2));
      expect(b.total, 2);
    });

    test('en fin de semana empieza el lunes y el fin salta el sábado', () {
      final b = BorradorSolicitud.inicial(hoy: sabado);
      expect(b.inicio, DateTime(2026, 12, 14));
      expect(b.fin, DateTime(2026, 12, 15));
      expect(b.primerDia, DateTime(2026, 12, 14));
    });

    test('media jornada solo con un día; con varios queda completa', () {
      var b = BorradorSolicitud.inicial(hoy: martes)
          .conRango(DateTime(2027, 1, 4), DateTime(2027, 1, 4));
      b = b.conJornada(JornadaVacacion.manana);
      expect(b.total, 0.5);

      b = b.conFin(DateTime(2027, 1, 6));
      expect(b.jornada, JornadaVacacion.completa);
      expect(b.total, 3);
      // Con varios días la jornada no se puede cambiar.
      expect(b.conJornada(JornadaVacacion.tarde).total, 3);
    });

    test('elegir el inicio después del fin mueve el fin con él', () {
      final b = BorradorSolicitud.inicial(hoy: martes)
          .conInicio(DateTime(2027, 2, 1));
      expect(b.fin, DateTime(2027, 2, 1));
    });

    test('al editar sin tocar fechas se conservan los días registrados', () {
      final original = _solicitud();
      final b = BorradorSolicitud.inicial(hoy: martes, original: original);
      expect(b.conservaDias, isTrue);
      expect(b.dias, same(original.dias));
      expect(b.total, 1.5);
      expect(b.fechaDesde, DateTime(2027, 1, 11));

      final cambiado = b.conRango(DateTime(2027, 1, 11), DateTime(2027, 1, 12));
      expect(cambiado.conservaDias, isFalse);
      expect(cambiado.total, 2);
    });

    test('la última fecha se amplía si la solicitud llega más lejos', () {
      expect(
        BorradorSolicitud.inicial(hoy: martes).ultimaFecha,
        DateTime(2027, 12, 31),
      );
      final lejana = _solicitud(dias: [_dia(1, 11)]);
      final b = BorradorSolicitud.inicial(
        hoy: martes,
        original: lejana,
      ).conFin(DateTime(2028, 3, 1));
      expect(b.ultimaFecha, DateTime(2028, 3, 1));
    });
  });

  group('ProyeccionSaldo', () {
    test('resta los pendientes y lo pedido; avisa si excede', () {
      final p = ProyeccionSaldo.calcular(
        saldo: _saldo(5, pendientes: 2),
        total: 4,
      );
      expect(p.saldoActual, 5);
      expect(p.otrosPendientes, 2);
      expect(p.trasAprobar, -1);
      expect(p.excede, isTrue);
    });

    test('al editar una pendiente, deja de contar entre los pendientes', () {
      final original = _solicitud();
      final p = ProyeccionSaldo.calcular(
        saldo: _saldo(5, pendientes: 1.5),
        total: 1.5,
        original: original,
      );
      expect(p.otrosPendientes, 0);
      expect(p.trasAprobar, 3.5);
    });

    test('al reprogramar una aprobada, su consumo vuelve al saldo', () {
      final original = _solicitud(estado: EstadoSolicitud.aprobada);
      final p = ProyeccionSaldo.calcular(
        saldo: _saldo(5),
        total: 2,
        original: original,
      );
      expect(p.saldoActual, 6.5);
      expect(p.excede, isFalse);
    });
  });

  group('solicitudRegistrada', () {
    final dias = [_dia(1, 11), _dia(1, 12)];

    test('nueva: solo una que no existía, pendiente y con los mismos días', () {
      final previa = _solicitud(id: 1, dias: dias);
      final nueva = _solicitud(id: 2, dias: dias);
      SolicitudVacaciones? buscar(List<SolicitudVacaciones> h) =>
          solicitudRegistrada(
            h,
            modo: ModoSolicitud.nueva,
            dias: dias,
            motivo: '',
            idsPrevios: {1},
          );
      expect(buscar([previa]), isNull);
      expect(buscar([nueva, previa]), same(nueva));
      expect(
        buscar([
          _solicitud(id: 3, dias: [_dia(1, 11)]),
        ]),
        isNull,
      );
    });

    test('editar: exige los mismos días y el mismo motivo', () {
      final original = _solicitud(dias: dias, motivo: 'Antes');
      SolicitudVacaciones? buscar(SolicitudVacaciones s) => solicitudRegistrada(
        [s],
        modo: ModoSolicitud.editar,
        dias: dias,
        motivo: 'Viaje familiar',
        idsPrevios: {original.id},
        original: original,
      );
      expect(buscar(original), isNull);
      final guardada = _solicitud(dias: dias, motivo: ' Viaje familiar ');
      expect(buscar(guardada), same(guardada));
    });

    test('reprogramar: la nueva que viene de la original', () {
      final original = _solicitud(dias: dias);
      final nueva = _solicitud(id: 9, dias: dias, reprogramadaDesdeId: 7);
      expect(
        solicitudRegistrada(
          [nueva, original],
          modo: ModoSolicitud.reprogramar,
          dias: dias,
          motivo: 'Cambio',
          idsPrevios: {7},
          original: original,
        ),
        same(nueva),
      );
    });
  });
}
