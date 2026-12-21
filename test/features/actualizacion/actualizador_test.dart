import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:man_power_app/core/network/api_exception.dart';
import 'package:man_power_app/core/storage/preferences.dart';
import 'package:man_power_app/features/actualizacion/data/github_releases_repository.dart';
import 'package:man_power_app/features/actualizacion/domain/plataforma_actualizacion.dart';
import 'package:man_power_app/features/actualizacion/domain/version_publicada.dart';
import 'package:man_power_app/features/actualizacion/presentation/actualizacion_providers.dart';
import 'package:man_power_app/features/actualizacion/presentation/actualizacion_view_model.dart';
import 'package:man_power_app/shared/domain/avisos/aviso.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _apkUrl =
    'https://github.com/devkais/man_power_app/releases/download/v1.0.6/'
    'app-arm64-v8a-release.apk';
final _apkBytes = utf8.encode('apk-de-prueba');
// sha256 de 'apk-de-prueba' lo calcula la plataforma falsa (ver abajo).
const _shaOk =
    'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';

Map<String, dynamic> _versionJson({int build = 7, String sha = _shaOk}) => {
  'schema': 1,
  'versionName': '1.0.$build',
  'build': build,
  'notas': ['Mascota asistente'],
  'apks': {
    'arm64-v8a': {'url': _apkUrl, 'sha256': sha, 'bytes': _apkBytes.length},
  },
};

class _Plataforma implements PlataformaActualizacion {
  _Plataforma(this.dir);

  final Directory dir;
  int instalado = 2006;
  bool permiso = true;
  final instalados = <String>[];
  final urls = <String>[];

  @override
  bool get disponible => true;
  @override
  Future<int> versionCode() async => instalado;
  @override
  Future<List<String>> abis() async => ['arm64-v8a', 'armeabi-v7a'];
  @override
  Future<String> carpeta() async => dir.path;
  // "Hash" falso: el contenido correcto da _shaOk.
  @override
  Future<String> sha256(String path) async =>
      utf8.decode(await File(path).readAsBytes()) == 'apk-de-prueba'
      ? _shaOk
      : 'b' * 64;
  @override
  Future<bool> puedeInstalar() async => permiso;
  @override
  Future<void> pedirPermiso() async {}
  @override
  Future<void> instalar(String path) async => instalados.add(path);
  @override
  Future<void> abrirUrl(String url) async => urls.add(url);
}

var _fallar = false;
var _consultas = 0;

Future<(ProviderContainer, _Plataforma)> _crear({
  required Map<String, dynamic> json,
  List<int>? apk,
}) async {
  _fallar = false;
  _consultas = 0;
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final dir = await Directory.systemTemp.createTemp('kais-act');
  addTearDown(() => dir.delete(recursive: true));
  final plataforma = _Plataforma(dir);
  final cliente = MockClient((r) async {
    if (r.url.toString() == GithubReleasesRepository.versionJson) {
      _consultas++;
      if (_fallar) return http.Response('', 503);
      return http.Response(jsonEncode(json), 200);
    }
    if (r.url.toString() == _apkUrl) {
      return http.Response.bytes(apk ?? _apkBytes, 200);
    }
    return http.Response('', 404);
  });
  final c = ProviderContainer(
    retry: reintentoLectura,
    overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
      plataformaActualizacionProvider.overrideWithValue(plataforma),
      releasesRepositoryProvider.overrideWithValue(
        GithubReleasesRepository(cliente),
      ),
      reintentosActualizacionProvider.overrideWithValue(const [
        Duration(milliseconds: 20),
      ]),
    ],
  );
  addTearDown(c.dispose);
  return (c, plataforma);
}

void main() {
  test(
    'compara por build aunque cambie el ABI (versionCode 1000×ABI+build)',
    () {
      final v = VersionPublicada.fromJson(_versionJson());
      expect(v.esMasNuevaQue(2006), isTrue);
      expect(v.esMasNuevaQue(1006), isTrue);
      expect(v.esMasNuevaQue(2007), isFalse);
      expect(v.apkPara(['x86_64', 'arm64-v8a'])!.url, _apkUrl);
      expect(v.apkPara(['x86']), isNull);
    },
  );

  test('rechaza URLs fuera de GitHub o sin https', () {
    final json = _versionJson();
    (json['apks'] as Map)['arm64-v8a']['url'] = 'http://evil.test/a.apk';
    expect(() => VersionPublicada.fromJson(json), throwsFormatException);
  });

  test(
    'hay versión nueva: aviso, descarga, verificación e instalación',
    () async {
      final (c, plataforma) = await _crear(json: _versionJson());
      await c.read(actualizacionViewModelProvider.notifier).revisar();
      final aviso = c.read(avisosActualizacionProvider).single;
      expect(aviso.titulo, 'Versión 1.0.7 disponible');

      await c.read(actualizacionViewModelProvider.notifier).actualizar();
      expect(
        c.read(actualizacionViewModelProvider).fase,
        FaseActualizacion.instalando,
      );
      expect(plataforma.instalados.single, endsWith('kais-7.apk'));
    },
  );

  test('al día: sin aviso', () async {
    final (c, plataforma) = await _crear(json: _versionJson());
    plataforma.instalado = 2007;
    await c.read(actualizacionViewModelProvider.notifier).revisar();
    expect(c.read(avisosActualizacionProvider), isEmpty);
  });

  test('archivo que no coincide con el sha256: no se instala', () async {
    final (c, plataforma) = await _crear(
      json: _versionJson(),
      apk: utf8.encode('alterado'),
    );
    await c.read(actualizacionViewModelProvider.notifier).revisar();
    await c.read(actualizacionViewModelProvider.notifier).actualizar();
    final estado = c.read(actualizacionViewModelProvider);
    expect(estado.fase, FaseActualizacion.error);
    expect(estado.error, contains('no es válido'));
    expect(plataforma.instalados, isEmpty);
    expect(File('${plataforma.dir.path}/kais-7.apk').existsSync(), isFalse);
  });

  test('sin permiso de instalar: lo pide y luego instala', () async {
    final (c, plataforma) = await _crear(json: _versionJson());
    plataforma.permiso = false;
    final ctrl = c.read(actualizacionViewModelProvider.notifier);
    await ctrl.revisar();
    await ctrl.actualizar();
    expect(
      c.read(actualizacionViewModelProvider).fase,
      FaseActualizacion.necesitaPermiso,
    );
    plataforma.permiso = true;
    await ctrl.actualizar();
    // Ya descargado y válido: no se vuelve a bajar.
    expect(plataforma.instalados, hasLength(1));
  });

  test('respaldo: abre la página de descargas', () async {
    final (c, plataforma) = await _crear(json: _versionJson());
    await c.read(actualizacionViewModelProvider.notifier).abrirPagina();
    expect(plataforma.urls.single, GithubReleasesRepository.pagina);
  });

  test('al abrir consulta siempre; al volver, solo tras media hora', () async {
    final (c, _) = await _crear(json: _versionJson(build: 6));
    final ctrl = c.read(actualizacionViewModelProvider.notifier);
    await ctrl.revisar(forzar: true);
    await ctrl.revisar(forzar: true);
    expect(_consultas, 2);
    await ctrl.revisar();
    expect(_consultas, 2);
  });

  test('si falla, reintenta sola y encuentra la versión nueva', () async {
    final (c, _) = await _crear(json: _versionJson());
    _fallar = true;
    await c.read(actualizacionViewModelProvider.notifier).revisar(forzar: true);
    expect(c.read(actualizacionViewModelProvider).sinRevisar, isTrue);

    _fallar = false;
    await Future<void>.delayed(const Duration(milliseconds: 120));
    expect(c.read(avisosActualizacionProvider), hasLength(1));
    expect(_consultas, 2);
  });

  test('el aviso es importante: la mascota lo dice aunque ya habló', () async {
    final (c, _) = await _crear(json: _versionJson());
    await c.read(actualizacionViewModelProvider.notifier).revisar(forzar: true);
    expect(
      c.read(avisosActualizacionProvider).single.nivel,
      NivelAviso.importante,
    );
  });
}
