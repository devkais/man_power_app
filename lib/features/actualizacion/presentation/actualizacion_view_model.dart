import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/storage/preferences.dart';
import '../../../shared/domain/avisos/aviso.dart';
import '../domain/plataforma_actualizacion.dart';
import '../domain/version_publicada.dart';
import 'actualizacion_providers.dart';

enum FaseActualizacion {
  /// Sin descarga en curso.
  inactiva,
  descargando,
  verificando,

  /// Falta "Instalar apps desconocidas" para KAIS.
  necesitaPermiso,

  /// Se abrió el instalador del sistema.
  instalando,
  error,
}

@immutable
class EstadoActualizacion {
  const EstadoActualizacion({
    this.disponible,
    this.apk,
    this.detectada,
    this.fase = FaseActualizacion.inactiva,
    this.progreso = 0,
    this.error,
    this.sinRevisar = false,
  });

  /// La última revisión falló (sin red o sin `version.json` publicado).
  final bool sinRevisar;

  /// Versión nueva publicada (`null` si estás al día o no se pudo revisar).
  final VersionPublicada? disponible;

  /// El APK que corresponde a este teléfono.
  final ApkPublicado? apk;

  /// Cuándo se vio por primera vez (orden en la bandeja).
  final DateTime? detectada;
  final FaseActualizacion fase;
  final double progreso;
  final String? error;

  EstadoActualizacion copyWith({
    FaseActualizacion? fase,
    double? progreso,
    String? error,
  }) => EstadoActualizacion(
    disponible: disponible,
    apk: apk,
    detectada: detectada,
    fase: fase ?? this.fase,
    progreso: progreso ?? this.progreso,
    error: error,
  );
}

/// Revisa si hay una versión nueva en GitHub y la descarga, verifica e
/// instala. Solo Android; en otras plataformas no hace nada.
class ActualizacionViewModel extends Notifier<EstadoActualizacion> {
  /// Al volver del segundo plano se consulta si pasó al menos esto desde la
  /// última consulta correcta. Al abrir la app se consulta siempre.
  static const intervalo = Duration(minutes: 30);

  static const _claveRevision = 'actualizacion-revisada';

  PlataformaActualizacion get _plataforma =>
      ref.read(plataformaActualizacionProvider);

  Timer? _reintento;
  int _fallos = 0;
  Future<void>? _enCurso;

  @override
  EstadoActualizacion build() {
    ref.onDispose(() => _reintento?.cancel());
    return const EstadoActualizacion();
  }

  /// Consulta `version.json`. Con [forzar] (al abrir la app o a mano) siempre;
  /// si no, solo si la última consulta correcta tiene más de [intervalo].
  /// Si falla, se reintenta sola (ver [reintentosActualizacionProvider]).
  Future<void> revisar({bool forzar = false}) {
    if (!_plataforma.disponible) return Future.value();
    if (_enCurso case final enCurso?) return enCurso;
    final ultima = ref.read(sharedPreferencesProvider).getInt(_claveRevision);
    if (!forzar &&
        ultima != null &&
        DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(ultima)) <
            intervalo) {
      return Future.value();
    }
    return _enCurso = _consultar().whenComplete(() => _enCurso = null);
  }

  Future<void> _consultar() async {
    _reintento?.cancel();
    final ahora = DateTime.now();
    try {
      final version = await ref.read(releasesRepositoryProvider).ultima();
      final instalada = await _plataforma.versionCode();
      final apk = version.apkPara(await _plataforma.abis());
      await ref
          .read(sharedPreferencesProvider)
          .setInt(_claveRevision, ahora.millisecondsSinceEpoch);
      _fallos = 0;
      if (!ref.mounted) return;
      if (apk == null || !version.esMasNuevaQue(instalada)) {
        state = const EstadoActualizacion();
        return;
      }
      if (state.disponible?.build == version.build) return;
      state = EstadoActualizacion(
        disponible: version,
        apk: apk,
        detectada: ahora,
      );
    } on Object {
      if (!ref.mounted) return;
      if (state.disponible == null) {
        state = const EstadoActualizacion(sinRevisar: true);
      }
      final reintentos = ref.read(reintentosActualizacionProvider);
      if (_fallos < reintentos.length) {
        _reintento = Timer(reintentos[_fallos++], () {
          if (ref.mounted) revisar(forzar: true);
        });
      }
    }
  }

  /// Descarga (si no está ya), verifica el sha256 e instala.
  Future<void> actualizar() async {
    final version = state.disponible;
    final apk = state.apk;
    if (version == null || apk == null) return;
    if (state.fase == FaseActualizacion.descargando ||
        state.fase == FaseActualizacion.verificando) {
      return;
    }
    try {
      final carpeta = await _plataforma.carpeta();
      final archivo = File('$carpeta/kais-${version.build}.apk');

      if (!await _valido(archivo, apk)) {
        state = state.copyWith(
          fase: FaseActualizacion.descargando,
          progreso: 0,
        );
        await ref
            .read(releasesRepositoryProvider)
            .descargar(
              apk,
              archivo.path,
              onProgreso: (p) {
                if (ref.mounted) state = state.copyWith(progreso: p);
              },
            );
        if (!ref.mounted) return;
        state = state.copyWith(fase: FaseActualizacion.verificando);
        if (!await _valido(archivo, apk)) {
          await archivo.delete();
          throw const _ArchivoInvalido();
        }
      }
      if (!ref.mounted) return;
      if (!await _plataforma.puedeInstalar()) {
        state = state.copyWith(fase: FaseActualizacion.necesitaPermiso);
        return;
      }
      await _plataforma.instalar(archivo.path);
      if (ref.mounted) {
        state = state.copyWith(fase: FaseActualizacion.instalando);
      }
    } on _ArchivoInvalido {
      _fallo('El archivo descargado no es válido. Intenta de nuevo.');
    } on Object {
      _fallo('No se pudo descargar. Revisa tu conexión e intenta de nuevo.');
    }
  }

  Future<bool> _valido(File archivo, ApkPublicado apk) async =>
      await archivo.exists() &&
      await _plataforma.sha256(archivo.path) == apk.sha256;

  void _fallo(String mensaje) {
    if (ref.mounted) {
      state = state.copyWith(fase: FaseActualizacion.error, error: mensaje);
    }
  }

  /// Abre el ajuste "Instalar apps desconocidas" de KAIS.
  Future<void> pedirPermiso() => _plataforma.pedirPermiso();

  /// Respaldo: abre la página de descargas en el navegador.
  Future<void> abrirPagina() => _plataforma.abrirUrl(
    ref.read(releasesRepositoryProvider).paginaDescargas,
  );
}

class _ArchivoInvalido implements Exception {
  const _ArchivoInvalido();
}

final actualizacionViewModelProvider =
    NotifierProvider<ActualizacionViewModel, EstadoActualizacion>(
      ActualizacionViewModel.new,
    );

/// Fuente de avisos: "Hay una versión nueva".
final avisosActualizacionProvider = Provider.autoDispose<List<Aviso>>((ref) {
  final estado = ref.watch(actualizacionViewModelProvider);
  final version = estado.disponible;
  if (version == null) return const [];
  return [
    Aviso(
      fuente: 'app',
      evento: 'version-${version.build}',
      // Importante: la mascota lo dice aunque ya haya hablado en la visita.
      nivel: NivelAviso.importante,
      tono: TonoAviso.informacion,
      frase: '¡Hay una versión nueva de KAIS!',
      titulo: 'Versión ${version.versionName} disponible',
      resumen: version.notas.isEmpty
          ? 'Toca para actualizar'
          : version.notas.join(' · '),
      creado: estado.detectada ?? DateTime.now(),
      accion: VerActualizacion(version.build),
    ),
  ];
});
