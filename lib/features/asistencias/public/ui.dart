/// API pública de `asistencias`: widgets y hojas reutilizables. Solo para Views: un ViewModel no los importa.
/// Los demás módulos importan solo desde `public/` (README → 5.1);
/// para exponer algo nuevo, agrégalo a `show`.
library;

export '../presentation/widgets/detalle_jornada_sheet.dart'
    show showDetalleJornadaSheet;
export '../presentation/widgets/estado_asistencia_label.dart'
    show EstadoAsistenciaLabel;
export '../presentation/widgets/marca_fila.dart'
    show
        EstadoMarcaLabel,
        FuenteMarcaIcon,
        MarcaFila,
        NotaOrigenJornada,
        iconoEstadoMarca,
        iconoFuenteMarca;
export '../presentation/widgets/tramos_del_dia.dart'
    show MarcasEnPildoras, TramosCompactos;
