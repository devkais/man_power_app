import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Reglas de arquitectura (README → "5. Reglas de dependencias").
///
/// Cada regla revisa los imports de `lib/`. Las violaciones que ya existían
/// están en [_excepciones], una por una (origen → destino): una violación
/// nueva hace fallar la prueba, y también una excepción que ya no ocurre
/// (para que la lista no se quede vieja). **Las excepciones no son
/// precedente**: no agregues una nueva sin una decisión explícita.
void main() {
  final lib = Directory('lib').absolute.path.replaceAll(r'\', '/');

  /// Todos los archivos de `lib/` con sus imports, como rutas relativas a
  /// `lib/` (o `package:` / `dart:` para los externos).
  final proyecto = <String, List<String>>{
    for (final f in Directory(lib).listSync(recursive: true).whereType<File>())
      if (f.path.endsWith('.dart'))
        _relativa(lib, f.path): leerImports(
          f.readAsStringSync(),
          desde: _relativa(lib, f.path),
        ),
  };
  String codigoDe(String rel) =>
      _sinComentarios(File('$lib/$rel').readAsStringSync());

  group('lector de imports', () {
    test('entiende comillas simples, dobles, export y varias líneas', () {
      const codigo = '''
import 'package:flutter/material.dart';
import "../domain/a.dart";
export 'b.dart' show B;
import 'package:man_power_app/core/c.dart'
    as c;
import
    'd.dart';
''';
      expect(leerImports(codigo, desde: 'features/x/presentation/p.dart'), [
        'package:flutter/material.dart',
        'features/x/domain/a.dart',
        'features/x/presentation/b.dart',
        'core/c.dart',
        'features/x/presentation/d.dart',
      ]);
    });

    test('falla ante directivas que no sabe leer', () {
      expect(
        () => leerImports(
          "import 'a.dart' if (dart.library.io) 'b.dart';",
          desde: 'core/x.dart',
        ),
        throwsA(isA<UnsupportedError>()),
      );
      expect(
        () => leerImports("part 'x.g.dart';", desde: 'core/x.dart'),
        throwsA(isA<UnsupportedError>()),
      );
    });

    test('lee los imports reales del proyecto', () {
      expect(
        proyecto['features/avisos/presentation/widgets/mascota_flotante.dart'],
        contains('shared/presentation/mascota/mascota_avatar.dart'),
      );
    });

    test('quita comentarios sin tocar las URLs', () {
      expect(
        _sinComentarios("final u = 'https://x.y'; // WidgetRef\n/// Navigator"),
        isNot(contains('WidgetRef')),
      );
      expect(_sinComentarios("final u = 'https://x.y';"), contains('https://'));
    });
  });

  test('reglas de dependencias', () {
    final violaciones = <_Violacion>{};
    for (final MapEntry(key: origen, value: imports) in proyecto.entries) {
      final o = _Ubicacion(origen);
      for (final destino in imports) {
        for (final regla in _reglas) {
          if (regla.prohibe(o, destino)) {
            violaciones.add(_Violacion(regla.nombre, origen, destino));
          }
        }
      }
      // La lógica de presentación no usa piezas de la View.
      if (o.rol == _Rol.logica) {
        final codigo = codigoDe(origen);
        for (final simbolo in const [
          'BuildContext',
          'WidgetRef',
          'Navigator',
        ]) {
          if (RegExp('\\b$simbolo\\b').hasMatch(codigo)) {
            violaciones.add(_Violacion(_logicaSinVista, origen, simbolo));
          }
        }
      }
      // public/ solo tiene domain.dart, providers.dart y ui.dart, y sus
      // exports delimitan los símbolos con `show`.
      if (o.capa == _Capa.publica) {
        if (o.publico == null) {
          violaciones.add(_Violacion(_publicoNombres, origen, '(nombre)'));
        }
        for (final e in exportsSinShow(codigoDe(origen))) {
          violaciones.add(_Violacion(_exportsConShow, origen, e));
        }
      }
      // Convención de nombres en features/<x>/presentation/.
      if (o.capa == _Capa.presentation && o.rol != _Rol.vista) {
        if (o.rol == null || origen.endsWith('_controller.dart')) {
          violaciones.add(_Violacion(_nombres, origen, '(nombre del archivo)'));
        }
      }
    }
    _comprobar(violaciones);
  });

  group('las reglas detectan una infracción (casos negativos en memoria)', () {
    bool infringe(String regla, String origen, String destino) => _reglas
        .firstWhere((r) => r.nombre == regla)
        .prohibe(_Ubicacion(origen), destino);

    test('core/ y shared/ no importan funcionalidades; features/ no importa '
        'app/', () {
      for (final (origen, destino) in [
        ('core/network/a.dart', 'features/auth/public/providers.dart'),
        ('shared/presentation/a.dart', 'features/auth/public/ui.dart'),
        ('features/x/presentation/x_page.dart', 'app/router/app_routes.dart'),
      ]) {
        expect(infringe(_direccion, origen, destino), isTrue, reason: origen);
      }
      expect(
        infringe(_direccion, 'app/app.dart', 'features/auth/public/ui.dart'),
        isFalse,
      );
    });

    test('el dominio no importa Riverpod, Flutter UI ni datos', () {
      const d = 'features/x/domain/a.dart';
      for (final destino in [
        'package:flutter_riverpod/flutter_riverpod.dart',
        'package:flutter/material.dart',
        'features/x/data/api_x_repository.dart',
        'features/x/presentation/x_view_model.dart',
      ]) {
        expect(infringe(_dominioPuro, d, destino), isTrue, reason: destino);
      }
      expect(
        infringe(_dominioPuro, d, 'package:flutter/foundation.dart'),
        isFalse,
      );
    });

    test('Views, ViewModels y data/ respetan su dirección', () {
      expect(
        infringe(
          _vistaSinData,
          'features/x/presentation/widgets/w.dart',
          'features/x/data/api_x_repository.dart',
        ),
        isTrue,
      );
      expect(
        infringe(
          _logicaSinVista,
          'features/x/presentation/x_view_model.dart',
          'features/x/presentation/x_page.dart',
        ),
        isTrue,
      );
      expect(
        infringe(
          _dataSinPresentation,
          'features/x/data/x_store.dart',
          'features/x/presentation/x_providers.dart',
        ),
        isTrue,
      );
    });

    test('Marcación usa Asistencias solo por su API pública', () {
      const vm = 'features/marcacion_movil/presentation/x_view_model.dart';
      for (final destino in [
        'features/asistencias/domain/asistencia.dart',
        'features/asistencias/presentation/asistencias_providers.dart',
      ]) {
        expect(infringe(_soloPublico, vm, destino), isTrue, reason: destino);
      }
      expect(
        infringe(_soloPublico, vm, 'features/asistencias/public/domain.dart'),
        isFalse,
      );
      expect(
        infringe(
          _entreModulos,
          vm,
          'features/asistencias/data/api_asistencias_repository.dart',
        ),
        isTrue,
      );
    });

    test('lib/ no importa código de pruebas', () {
      for (final destino in [
        leerImports(
          "import '../../test/support/fake_api_backend.dart';",
          desde: 'app/bootstrap.dart',
        ).single,
        'package:flutter_test/flutter_test.dart',
        'package:integration_test/integration_test.dart',
      ]) {
        expect(
          infringe(_sinPruebas, 'app/bootstrap.dart', destino),
          isTrue,
          reason: destino,
        );
      }
      expect(
        infringe(_sinPruebas, 'app/bootstrap.dart', 'core/config/a.dart'),
        isFalse,
      );
    });

    test('detecta ciclos entre carpetas', () {
      expect(
        _ciclos({
          'features/a': {'features/b'},
          'features/b': {'shared'},
          'shared': {'features/a'},
        }),
        hasLength(1),
      );
      expect(
        _ciclos({
          'app': {'shared'},
          'shared': {'core'},
        }),
        isEmpty,
      );
    });

    test('el dominio no importa infraestructura ni plugins', () {
      const d = 'features/x/domain/a.dart';
      for (final destino in [
        'core/platform/device_channel.dart',
        'core/network/api_client.dart',
        'core/storage/token_storage.dart',
        'package:geolocator/geolocator.dart',
        'package:local_auth/local_auth.dart',
        'package:permission_handler/permission_handler.dart',
        'package:flutter/services.dart',
      ]) {
        expect(infringe(_dominioSinInfra, d, destino), isTrue, reason: destino);
      }
      expect(
        infringe(_dominioSinInfra, d, 'core/utils/json_reader.dart'),
        isFalse,
      );
    });

    test('el dominio no importa public/providers.dart ni public/ui.dart', () {
      const d = 'features/x/domain/a.dart';
      expect(
        infringe(
          _dominioSinPublicoDeVista,
          d,
          'features/auth/public/providers.dart',
        ),
        isTrue,
      );
      expect(
        infringe(_dominioSinPublicoDeVista, d, 'features/auth/public/ui.dart'),
        isTrue,
      );
      expect(
        infringe(
          _dominioSinPublicoDeVista,
          d,
          'features/auth/public/domain.dart',
        ),
        isFalse,
      );
    });

    test('un ViewModel no importa public/ui.dart', () {
      const vm = 'features/x/presentation/x_view_model.dart';
      expect(
        infringe(_viewModelSinUi, vm, 'features/auth/public/ui.dart'),
        isTrue,
      );
      expect(
        infringe(_viewModelSinUi, vm, 'features/auth/public/providers.dart'),
        isFalse,
      );
    });

    test('public/ no expone data/', () {
      expect(
        infringe(
          _publicoSinData,
          'features/auth/public/providers.dart',
          'features/auth/data/api_auth_repository.dart',
        ),
        isTrue,
      );
    });

    test('cada archivo de public/ expone solo su capa', () {
      const dominio = 'features/auth/public/domain.dart';
      const providers = 'features/auth/public/providers.dart';
      const vm = 'features/auth/presentation/auth_view_model.dart';
      const vista = 'features/auth/presentation/login_page.dart';
      expect(infringe(_publicoPorCapa, dominio, vm), isTrue);
      expect(infringe(_publicoPorCapa, dominio, vista), isTrue);
      expect(infringe(_publicoPorCapa, providers, vista), isTrue);
      expect(infringe(_publicoPorCapa, providers, vm), isFalse);
      expect(
        infringe(_publicoPorCapa, dominio, 'features/auth/domain/usuario.dart'),
        isFalse,
      );
    });

    test('la biometría del sistema se usa solo desde core/platform', () {
      const plugin = 'package:local_auth/local_auth.dart';
      for (final origen in [
        'features/x/data/a.dart',
        'core/platform/device_channel.dart',
      ]) {
        expect(infringe(_biometriaCentralizada, origen, plugin), isTrue);
      }
      expect(
        infringe(
          _biometriaCentralizada,
          'core/platform/local_biometrics.dart',
          plugin,
        ),
        isFalse,
      );
    });

    test('una View no importa servicios nativos', () {
      const v = 'features/x/presentation/x_page.dart';
      expect(
        infringe(_vistaSinNativos, v, 'core/platform/device_channel.dart'),
        isTrue,
      );
      expect(
        infringe(_vistaSinNativos, v, 'package:geolocator/geolocator.dart'),
        isTrue,
      );
      expect(
        infringe(_vistaSinNativos, v, 'package:local_auth/local_auth.dart'),
        isTrue,
      );
      expect(
        infringe(_vistaSinNativos, v, 'core/widgets/widgets.dart'),
        isFalse,
      );
    });

    test('Auth solo se importa desde su public/ (también desde el router)', () {
      const router = 'app/router/app_router.dart';
      expect(
        infringe(
          _authSoloPublica,
          router,
          'features/auth/presentation/login_page.dart',
        ),
        isTrue,
      );
      expect(
        infringe(
          _authSoloPublica,
          'features/vacaciones/presentation/v.dart',
          'features/auth/domain/usuario.dart',
        ),
        isTrue,
      );
      expect(
        infringe(_authSoloPublica, router, 'features/auth/public/ui.dart'),
        isFalse,
      );
      expect(
        infringe(
          _authSoloPublica,
          'features/auth/presentation/login_page.dart',
          'features/auth/domain/usuario.dart',
        ),
        isFalse,
      );
    });

    test('los exports de public/ deben usar show', () {
      expect(
        exportsSinShow("export '../domain/a.dart';\nexport 'b.dart' show B;"),
        ['../domain/a.dart'],
      );
      expect(exportsSinShow("export 'b.dart'\n    show B, C;"), isEmpty);
      expect(exportsSinShow("export 'b.dart' hide B;"), ['b.dart']);
    });

    test('los archivos de public/ se clasifican por nombre', () {
      expect(
        _Ubicacion('features/auth/public/domain.dart').publico,
        _Publico.domain,
      );
      expect(
        _Ubicacion('features/auth/public/providers.dart').publico,
        _Publico.providers,
      );
      expect(_Ubicacion('features/auth/public/ui.dart').publico, _Publico.ui);
      expect(_Ubicacion('features/auth/public/otro.dart').publico, isNull);
    });
  });

  test('sin ciclos entre carpetas (core, shared, app y cada módulo)', () {
    final excepcion = {for (final e in _excepciones) (e.origen, e.destino)};
    final grafo = <String, Set<String>>{};
    for (final MapEntry(key: origen, value: imports) in proyecto.entries) {
      final a = _Ubicacion(origen).nodo;
      if (a == null) continue;
      for (final destino in imports) {
        // Las dependencias de ida y vuelta conocidas ya están registradas
        // como excepciones de otras reglas.
        if (excepcion.contains((origen, destino))) continue;
        final b = _Ubicacion(destino).nodo;
        if (b == null || b == a) continue;
        (grafo[a] ??= {}).add(b);
      }
    }
    expect(
      _ciclos(grafo),
      isEmpty,
      reason:
          'Hay carpetas que dependen unas de otras en ambos sentidos. Una '
          'dependencia nueva cerró un ciclo: sepárala con un contrato en '
          'shared/ o compón desde app/ (README → 5.1).',
    );
  });

  test('las pruebas definen su política de reintentos', () {
    // Sin `retry`, Riverpod reintenta hasta 10 veces y la prueba no usa la
    // política de la app (README → 6.3).
    final sinRetry = <String>[];
    final inicio = RegExp(r'\b(ProviderScope|ProviderContainer)\(');
    for (final f in Directory('test').listSync(recursive: true)) {
      if (f is! File || !f.path.endsWith('.dart')) continue;
      if (f.path.endsWith('arquitectura_test.dart')) continue;
      final codigo = _sinComentarios(f.readAsStringSync());
      for (final m in inicio.allMatches(codigo)) {
        var nivel = 0, fin = m.end - 1;
        do {
          final c = codigo[fin++];
          if (c == '(') nivel++;
          if (c == ')') nivel--;
        } while (nivel > 0 && fin < codigo.length);
        if (!codigo.substring(m.start, fin).contains('retry:')) {
          final linea =
              '\n'.allMatches(codigo.substring(0, m.start)).length + 1;
          sinRetry.add('${f.path.replaceAll(r'\', '/')}:$linea');
        }
      }
    }
    expect(
      sinRetry,
      isEmpty,
      reason: 'Agrega `retry: reintentoLectura` (o `retry: (_, _) => null`).',
    );
  });

  // ── Reglas específicas de avisos, mascota y tutorial ────────────────────

  List<String> violacionesEn(String carpeta, bool Function(String) prohibido) =>
      [
        for (final MapEntry(key: origen, value: imports) in proyecto.entries)
          if (origen.startsWith('$carpeta/'))
            for (final i in imports)
              if (prohibido(i)) '$origen → $i',
      ];

  test('shared/ de avisos, mascota y tutorial no depende de features/ ni de '
      'app/', () {
    for (final c in [
      'shared/domain/avisos',
      'shared/domain/tutorial',
      'shared/presentation/mascota',
      'shared/presentation/tutorial',
    ]) {
      expect(
        violacionesEn(
          c,
          (i) => i.startsWith('features/') || i.startsWith('app/'),
        ),
        isEmpty,
      );
    }
  });

  test('la bandeja no conoce app/ ni otras funciones', () {
    expect(
      violacionesEn(
        'features/avisos',
        (i) =>
            i.startsWith('app/') ||
            (i.startsWith('features/') && !i.startsWith('features/avisos/')),
      ),
      isEmpty,
    );
  });

  test('el tutorial no conoce las pantallas que señala', () {
    expect(
      violacionesEn(
        'features/tutorial',
        (i) =>
            i.startsWith('app/') ||
            (i.startsWith('features/') &&
                !i.startsWith('features/tutorial/') &&
                !i.startsWith('features/auth/public/') &&
                !i.startsWith('features/avisos/')),
      ),
      isEmpty,
    );
  });

  test('solo foco_tutorial.dart importa showcaseview', () {
    expect(
      [
        for (final MapEntry(key: origen, value: imports) in proyecto.entries)
          if (imports.any((i) => i.startsWith('package:showcaseview/'))) origen,
      ],
      ['features/tutorial/presentation/widgets/foco_tutorial.dart'],
    );
  });

  test('solo mascota_avatar.dart importa Blobatar', () {
    expect(
      [
        for (final MapEntry(key: origen, value: imports) in proyecto.entries)
          if (imports.any((i) => i.startsWith('package:blobatar/'))) origen,
      ],
      ['shared/presentation/mascota/mascota_avatar.dart'],
    );
  });
}

// ── Lector de imports ──────────────────────────────────────────────────────

final _directiva = RegExp(
  r'''^[ \t]*(import|export)\s+(['"])(.+?)\2([^;]*);''',
  multiLine: true,
);
final _inicioDeDirectiva = RegExp(
  r'^[ \t]*(import|export|part)\b',
  multiLine: true,
);

/// Imports y exports de [codigo] (archivo en [desde], relativo a `lib/`).
///
/// Lanza [UnsupportedError] ante una directiva que no sabe leer (imports
/// condicionales, `part`), para que la prueba no apruebe sin revisarla.
List<String> leerImports(String codigo, {required String desde}) {
  final directivas = _directiva.allMatches(codigo).toList();
  final inicios = _inicioDeDirectiva.allMatches(codigo).length;
  if (inicios != directivas.length) {
    throw UnsupportedError(
      '$desde: hay directivas import/export/part que la prueba de '
      'arquitectura no sabe leer. Amplía leerImports().',
    );
  }
  final carpeta = Uri.parse('file:///lib/$desde');
  return [
    for (final d in directivas)
      if (RegExp(r'\bif\s*\(').hasMatch(d.group(4)!))
        throw UnsupportedError('$desde: import condicional no soportado')
      else
        _normalizar(d.group(3)!, carpeta),
  ];
}

/// `export` de [codigo] que no delimita sus símbolos con `show`.
List<String> exportsSinShow(String codigo) => [
  for (final d in _directiva.allMatches(codigo))
    if (d.group(1) == 'export' && !RegExp(r'\bshow\b').hasMatch(d.group(4)!))
      d.group(3)!,
];

String _normalizar(String uri, Uri carpeta) {
  if (uri.startsWith('package:man_power_app/')) {
    return uri.substring('package:man_power_app/'.length);
  }
  if (uri.contains(':')) return uri;
  final ruta = carpeta.resolve(uri).path;
  return ruta.startsWith('/lib/') ? ruta.substring(5) : ruta;
}

String _relativa(String lib, String ruta) =>
    ruta.replaceAll(r'\', '/').substring(lib.length + 1);

/// Quita los comentarios `//` (y `///`) sin cortar URLs como `https://`.
String _sinComentarios(String codigo) =>
    codigo.replaceAll(RegExp(r'(^|[ \t])//.*$', multiLine: true), '');

// ── Ubicación de un archivo en la arquitectura ─────────────────────────────

enum _Capa {
  core,
  sharedDomain,
  sharedPresentation,
  app,
  domain,
  data,
  presentation,

  /// `features/<x>/public/*.dart`: la API que un módulo ofrece a los demás.
  publica,
  otra,
}

/// Archivo de `public/`: `domain.dart`, `providers.dart` o `ui.dart`.
enum _Publico { domain, providers, ui }

/// Papel de un archivo de `presentation/`: View o lógica (ViewModel,
/// providers, coordinador, estado).
enum _Rol { vista, logica }

class _Ubicacion {
  _Ubicacion(this.ruta)
    : partes = ruta.split('/'),
      externo = ruta.contains(':');

  final String ruta;
  final List<String> partes;
  final bool externo;

  String? get modulo => !externo && partes.length > 2 && partes[0] == 'features'
      ? partes[1]
      : null;

  _Capa get capa {
    if (externo) return _Capa.otra;
    switch (partes[0]) {
      case 'core':
        return _Capa.core;
      case 'app':
        return _Capa.app;
      case 'shared':
        return partes[1] == 'domain'
            ? _Capa.sharedDomain
            : _Capa.sharedPresentation;
      case 'features':
        return switch (partes.length > 3 ? partes[2] : '') {
          'domain' => _Capa.domain,
          'data' => _Capa.data,
          'presentation' => _Capa.presentation,
          'public' => _Capa.publica,
          _ => _Capa.otra,
        };
    }
    return _Capa.otra;
  }

  /// Solo para archivos de `features/<x>/presentation/`. `null` = el nombre
  /// no sigue la convención.
  _Rol? get rol {
    if (capa != _Capa.presentation) return null;
    final nombre = partes.last;
    if (partes.contains('widgets') ||
        nombre.endsWith('_page.dart') ||
        nombre.endsWith('_sheet.dart') ||
        nombre.endsWith('_dialog.dart')) {
      return _Rol.vista;
    }
    if (nombre.endsWith('_view_model.dart') ||
        nombre.endsWith('_providers.dart') ||
        nombre.endsWith('_sync.dart') ||
        nombre.endsWith('_state.dart') ||
        nombre.endsWith('_controller.dart')) {
      return _Rol.logica;
    }
    return null;
  }

  /// Solo para archivos de `features/<x>/public/`.
  _Publico? get publico {
    if (capa != _Capa.publica) return null;
    return switch (partes.last) {
      'domain.dart' => _Publico.domain,
      'providers.dart' => _Publico.providers,
      'ui.dart' => _Publico.ui,
      _ => null,
    };
  }

  bool get esPagina => partes.last.endsWith('_page.dart');

  /// Nodo del grafo de carpetas: `core`, `shared`, `app` o `features/<x>`.
  String? get nodo {
    if (externo) return null;
    return switch (partes[0]) {
      'core' || 'shared' || 'app' => partes[0],
      'features' => 'features/${partes[1]}',
      _ => null,
    };
  }
}

// ── Reglas ─────────────────────────────────────────────────────────────────

class _Regla {
  const _Regla(this.nombre, this.prohibe);
  final String nombre;
  final bool Function(_Ubicacion origen, String destino) prohibe;
}

const _vistaSinData = 'Una View no importa data/';
const _logicaSinVista =
    'Un ViewModel o provider no importa Views ni usa BuildContext, WidgetRef '
    'o Navigator';
const _dominioPuro =
    'domain/ no importa data/, presentation/, Riverpod ni Flutter UI';
const _dataSinPresentation = 'data/ no importa presentation/';
const _direccion =
    'core/ no importa capas superiores; shared/ no importa features/ ni app/; '
    'features/ no importa app/';
const _entreModulos =
    'Un módulo no importa el data/ ni las páginas de otro módulo';
const _nombres =
    'Los archivos de presentation/ siguen la convención de nombres';
const _soloPublico =
    'Si un módulo tiene public/, los demás módulos y app/ (salvo el router, '
    'que arma las páginas) lo usan solo desde ahí';

const _dominioSinInfra =
    'domain/ no importa core/platform, core/network, core/storage ni plugins '
    'de ubicación, biometría o almacenamiento';
const _sinPruebas = 'lib/ no importa código de pruebas (ni las simulaciones)';
const _dominioSinPublicoDeVista =
    'domain/ no importa public/providers.dart ni public/ui.dart de otro módulo';
const _viewModelSinUi = 'Un ViewModel o provider no importa public/ui.dart';
const _publicoSinData = 'public/ no expone data/';
const _publicoPorCapa =
    'public/domain.dart solo expone domain/ y public/providers.dart no expone '
    'Views';
const _publicoNombres =
    'public/ solo contiene domain.dart, providers.dart y ui.dart';
const _exportsConShow = 'Los exports de public/ delimitan símbolos con show';
const _vistaSinNativos =
    'Una View no importa servicios nativos (core/platform, plugins de '
    'ubicación o biometría)';
const _biometriaCentralizada =
    'Solo core/platform/local_biometrics.dart importa local_auth';
const _authSoloPublica =
    'Auth se consume solo desde features/auth/public/ (también el router)';

/// Plugins que el dominio nunca debe tocar (ubicación, biometría, almacenes).
const _pluginsNativos = [
  'package:geolocator',
  'package:location/',
  'package:permission_handler',
  'package:local_auth',
];
const _pluginsDeAlmacenamiento = [
  'package:flutter_secure_storage/',
  'package:shared_preferences/',
  'package:http/',
  // Canales nativos (`MethodChannel`): van en data/ o core/platform.
  'package:flutter/services.dart',
];

bool _nativo(String d) => _pluginsNativos.any(d.startsWith);
bool _infra(String d) =>
    _nativo(d) || _pluginsDeAlmacenamiento.any(d.startsWith);

/// Módulos que ya exponen su API en `features/<x>/public/`.
final _conPublico = {
  for (final d in Directory('lib/features').listSync().whereType<Directory>())
    if (Directory('${d.path}/public').existsSync())
      d.path.replaceAll(r'\', '/').split('/').last,
};

bool _flutterUi(String d) =>
    d == 'package:flutter/material.dart' ||
    d == 'package:flutter/widgets.dart' ||
    d == 'package:flutter/cupertino.dart';

bool _riverpod(String d) =>
    d.startsWith('package:flutter_riverpod/') ||
    d.startsWith('package:riverpod/');

final _reglas = <_Regla>[
  _Regla(_dominioSinInfra, (o, d) {
    if (o.capa != _Capa.domain && o.capa != _Capa.sharedDomain) return false;
    return d.startsWith('core/platform/') ||
        d.startsWith('core/network/') ||
        d.startsWith('core/storage/') ||
        _infra(d);
  }),
  _Regla(_sinPruebas, (o, d) {
    return d.startsWith('/test/') ||
        d.startsWith('/integration_test/') ||
        d.startsWith('package:flutter_test/') ||
        d.startsWith('package:integration_test/');
  }),
  _Regla(_dominioSinPublicoDeVista, (o, d) {
    if (o.capa != _Capa.domain && o.capa != _Capa.sharedDomain) return false;
    final p = _Ubicacion(d).publico;
    return p == _Publico.providers || p == _Publico.ui;
  }),
  _Regla(_viewModelSinUi, (o, d) {
    return o.rol == _Rol.logica && _Ubicacion(d).publico == _Publico.ui;
  }),
  _Regla(_publicoSinData, (o, d) {
    return o.capa == _Capa.publica && _Ubicacion(d).capa == _Capa.data;
  }),
  // Sin esto, exportar un provider desde public/domain.dart (o una View desde
  // public/providers.dart) esquivaría las reglas del dominio y del ViewModel.
  _Regla(_publicoPorCapa, (o, d) {
    final destino = _Ubicacion(d);
    return switch (o.publico) {
      _Publico.domain =>
        destino.capa != _Capa.domain && destino.capa != _Capa.sharedDomain,
      _Publico.providers =>
        destino.rol == _Rol.vista || destino.publico == _Publico.ui,
      _ => false,
    };
  }),
  _Regla(_vistaSinNativos, (o, d) {
    return o.rol == _Rol.vista &&
        (d.startsWith('core/platform/') || _nativo(d));
  }),
  _Regla(_biometriaCentralizada, (o, d) {
    return d.startsWith('package:local_auth') &&
        o.partes.join('/') != 'core/platform/local_biometrics.dart';
  }),
  _Regla(_authSoloPublica, (o, d) {
    final destino = _Ubicacion(d);
    return destino.modulo == 'auth' &&
        o.modulo != 'auth' &&
        destino.partes[2] != 'public';
  }),
  _Regla(_vistaSinData, (o, d) {
    return o.rol == _Rol.vista && _Ubicacion(d).capa == _Capa.data;
  }),
  _Regla(_logicaSinVista, (o, d) {
    return o.rol == _Rol.logica &&
        (_Ubicacion(d).rol == _Rol.vista || _flutterUi(d));
  }),
  _Regla(_dominioPuro, (o, d) {
    if (o.capa != _Capa.domain && o.capa != _Capa.sharedDomain) return false;
    final c = _Ubicacion(d).capa;
    return c == _Capa.data ||
        c == _Capa.presentation ||
        c == _Capa.sharedPresentation ||
        c == _Capa.app ||
        _riverpod(d) ||
        _flutterUi(d);
  }),
  _Regla(_dataSinPresentation, (o, d) {
    final c = _Ubicacion(d).capa;
    return o.capa == _Capa.data &&
        (c == _Capa.presentation ||
            c == _Capa.sharedPresentation ||
            c == _Capa.app);
  }),
  _Regla(_direccion, (o, d) {
    final destino = _Ubicacion(d);
    if (destino.externo) return false;
    final arriba = destino.partes[0];
    return switch (o.partes[0]) {
      'core' => arriba == 'shared' || arriba == 'features' || arriba == 'app',
      'shared' => arriba == 'features' || arriba == 'app',
      'features' => arriba == 'app',
      _ => false,
    };
  }),
  _Regla(_entreModulos, (o, d) {
    final destino = _Ubicacion(d);
    return o.modulo != null &&
        destino.modulo != null &&
        o.modulo != destino.modulo &&
        (destino.capa == _Capa.data || destino.esPagina);
  }),
  _Regla(_soloPublico, (o, d) {
    final destino = _Ubicacion(d);
    final m = destino.modulo;
    if (m == null || !_conPublico.contains(m)) return false;
    if (destino.partes[2] == 'public') return false;
    final desdeOtroModulo = o.modulo != null && o.modulo != m;
    final desdeApp = o.capa == _Capa.app && o.partes[1] != 'router';
    return desdeOtroModulo || desdeApp;
  }),
];

// ── Excepciones conocidas (deuda, README → 5.3) ────────────────────────────

class _Excepcion {
  const _Excepcion(this.origen, this.destino, this.regla, this.motivo);
  final String origen;

  /// Ruta importada, o el símbolo usado (`WidgetRef`…) o
  /// `(nombre del archivo)` para la convención de nombres.
  final String destino;
  final String regla;
  final String motivo;
}

// Deuda conocida: vacía. Si una regla no se puede cumplir todavía, se anota
// aquí con su motivo y en la deuda del README (5.3).
const _excepciones = <_Excepcion>[];

// ── Comprobación ───────────────────────────────────────────────────────────

class _Violacion {
  const _Violacion(this.regla, this.origen, this.destino);
  final String regla;
  final String origen;
  final String destino;

  @override
  bool operator ==(Object other) =>
      other is _Violacion &&
      other.regla == regla &&
      other.origen == origen &&
      other.destino == destino;

  @override
  int get hashCode => Object.hash(regla, origen, destino);
}

void _comprobar(Set<_Violacion> violaciones) {
  final conocidas = {
    for (final e in _excepciones) _Violacion(e.regla, e.origen, e.destino),
  };
  final nuevas = violaciones.difference(conocidas);
  final obsoletas = conocidas.difference(violaciones);
  final mensaje = StringBuffer();
  for (final v in nuevas) {
    mensaje
      ..writeln('ERROR DE ARQUITECTURA')
      ..writeln('  Regla:   ${v.regla}')
      ..writeln('  Origen:  lib/${v.origen}')
      ..writeln('  Destino: ${v.destino}')
      ..writeln(
        '  Qué hacer: mueve el código a la capa que corresponde '
        '(README → 4 y 12.1). No agregues una excepción sin una decisión '
        'explícita: las excepciones no son precedente.',
      )
      ..writeln();
  }
  for (final v in obsoletas) {
    mensaje
      ..writeln('EXCEPCIÓN OBSOLETA (ya no ocurre: bórrala de _excepciones')
      ..writeln('y de la deuda del README → 5.3)')
      ..writeln('  ${v.origen} → ${v.destino}')
      ..writeln();
  }
  if (mensaje.isNotEmpty) fail(mensaje.toString());
}

/// Ciclos del grafo (componentes fuertemente conexas con más de un nodo).
List<List<String>> _ciclos(Map<String, Set<String>> grafo) {
  final indice = <String, int>{};
  final bajo = <String, int>{};
  final pila = <String>[];
  final enPila = <String>{};
  final ciclos = <List<String>>[];
  var contador = 0;

  void visitar(String v) {
    indice[v] = bajo[v] = contador++;
    pila.add(v);
    enPila.add(v);
    for (final w in grafo[v] ?? const <String>{}) {
      if (!indice.containsKey(w)) {
        visitar(w);
        bajo[v] = bajo[v]! < bajo[w]! ? bajo[v]! : bajo[w]!;
      } else if (enPila.contains(w)) {
        bajo[v] = bajo[v]! < indice[w]! ? bajo[v]! : indice[w]!;
      }
    }
    if (bajo[v] == indice[v]) {
      final componente = <String>[];
      String w;
      do {
        w = pila.removeLast();
        enPila.remove(w);
        componente.add(w);
      } while (w != v);
      if (componente.length > 1) ciclos.add(componente);
    }
  }

  for (final v in grafo.keys) {
    if (!indice.containsKey(v)) visitar(v);
  }
  return ciclos;
}
