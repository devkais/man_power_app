/// API pública de `asistencias`: modelos y reglas de `domain/` que otros módulos pueden usar.
/// Los demás módulos importan solo desde `public/` (README → 5.1);
/// para exponer algo nuevo, agrégalo a `show`.
library;

export '../domain/asistencia.dart'
    show DiaAsistencia, Marcacion, TramoJornada, pausaEntreTramos;
export '../domain/jornada_en_vivo.dart'
    show
        EstadoJornadaHoy,
        horasMinutos,
        marcasEsperadas,
        minutoDeHora,
        minutoDelDia,
        minutosRequeridos,
        minutosTrabajados,
        tonosDeMarcas;
