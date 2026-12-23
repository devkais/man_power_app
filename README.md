# KAIS · Bienestar Laboral

App móvil (Flutter, iOS y Android) de autoservicio para empleados de KAIS:
jornada del día, asistencias (tramos y marcaciones), vacaciones (saldo,
solicitudes, edición, reprogramación y anulación), perfil, recordatorios,
avisos con una mascota asistente y actualizaciones automáticas en Android.

Consume la **API móvil de empleados de ManPower** (ver
[API, sesión y errores](#9-api-sesión-y-errores)).

Este README es a la vez la documentación del proyecto y **la guía de cómo se
construye**: arquitectura, reglas, convenciones y procedimientos para agregar
funcionalidades. Léelo antes de implementar algo nuevo.

## Índice

0. [Guía rápida para colaboradores y agentes de IA](#0-guía-rápida-para-colaboradores-y-agentes-de-ia)
1. [Descripción y funcionalidades](#1-descripción-y-funcionalidades)
2. [Configuración y ejecución](#2-configuración-y-ejecución)
3. [Arquitectura: MVVM por funcionalidades](#3-arquitectura-mvvm-por-funcionalidades)
4. [Responsabilidades](#4-responsabilidades)
5. [Reglas de dependencias](#5-reglas-de-dependencias)
6. [Convenciones](#6-convenciones)
7. [Sistema de diseño](#7-sistema-de-diseño)
8. [Navegación y plataformas](#8-navegación-y-plataformas)
9. [API, sesión y errores](#9-api-sesión-y-errores)
10. [Notificaciones, avisos y mascota](#10-notificaciones-avisos-y-mascota)
11. [Actualizaciones (Android)](#11-actualizaciones-android)
12. [Guías paso a paso](#12-guías-paso-a-paso)
13. [Pruebas y calidad](#13-pruebas-y-calidad)
14. [Compilación y distribución](#14-compilación-y-distribución)
15. [Cuándo actualizar cada README](#15-cuándo-actualizar-cada-readme)
16. [Documentación relacionada](#16-documentación-relacionada)

---

## 0. Guía rápida para colaboradores y agentes de IA

> **Arquitectura:** MVVM organizado por funcionalidades (*feature-first*),
> con Riverpod 3 para estado e inyección de dependencias, Repository Pattern
> para el acceso a datos y una capa de dominio proporcional a la complejidad
> de cada módulo.

**Antes de implementar**

1. Lee [Arquitectura](#3-arquitectura-mvvm-por-funcionalidades),
   [Responsabilidades](#4-responsabilidades) y
   [Reglas de dependencias](#5-reglas-de-dependencias).
2. Ubica el módulo afectado e identifica su View, su ViewModel y su Model.
3. Usa la [matriz "¿dónde va este código?"](#121-dónde-va-este-código) y
   reutiliza lo que ya existe (widgets, providers, repositorios).

**Reglas que no se rompen**

- La View dibuja y delega; las reglas de negocio van en `domain/` y el estado
  y las acciones en el ViewModel.
- La View nunca importa `data/` ni usa servicios de infraestructura.
- El ViewModel no conoce widgets, `BuildContext`, `WidgetRef` ni `Navigator`.
- `domain/` no depende de Flutter UI ni de Riverpod.
- Un módulo nunca importa el `data/` ni las páginas de otro módulo. Auth se
  consume **solo** desde `features/auth/public/` (también desde el router);
  el token, la contraseña y el repositorio concreto son privados.
- La contraseña vive solo en el campo de texto del login: nunca en el estado
  de Riverpod, en disco ni en registros.
- Solo `renovacionSesionSyncProvider` renueva la sesión; no agregues otro
  `onResume` que refresque datos.
- Fechas de negocio con `BusinessClock` (hora oficial del servidor; nunca
  `DateTime.now()`); peticiones con `ApiClient`; datos privados atados a
  `sesionIdProvider`.
- El celular (`installationId`), la sesión (`sesionId`) y el `accessToken` son
  identidades distintas: renovar el token conserva la sesión y cerrarla
  conserva la identidad del celular.
- Bloquear KAIS no es cerrar sesión, y desbloquearla no autoriza una marca: ver
  [Reglas biométricas permanentes](#55-reglas-biométricas-permanentes).
- Colores, tipografía, espaciados y componentes salen del sistema de diseño,
  y toda pantalla sigue sus [seis reglas](#7-sistema-de-diseño).
- Las [reglas permanentes](#54-reglas-permanentes) de sesión, hora, marcación
  y privacidad valen para todo cambio.

**Las excepciones no son precedente.** Si algún código no cumple estas reglas,
figura en [Deuda conocida](#53-deuda-conocida) y se corrige al trabajar en esa
parte. Toda funcionalidad nueva cumple las reglas.

**Antes de terminar**

```powershell
flutter analyze
flutter test
```

Revisa la tabla de [cuándo actualizar cada README](#15-cuándo-actualizar-cada-readme)
e informa qué cambiaste, qué comprobaste y qué quedó sin comprobar.

---

## 1. Descripción y funcionalidades

| Módulo | Qué hace |
|---|---|
| `auth` | Login con el celular registrado (pendiente, bloqueado, intentos), restaurar (`/auth/me`) y renovar la sesión, acceso opcional con huella o rostro ([6.9](#69-acceso-con-huella-o-rostro)), y salir |
| `inicio` | Resumen: jornada de hoy, vacaciones y asistencias recientes |
| `asistencias` | Resumen del mes, jornadas por tramos y marcaciones del reloj y del celular, con su estado y la jornada de hoy en vivo |
| `marcacion_movil` | Hoja para marcar la asistencia desde el celular: ubicación y sucursal más cercana, huella o rostro y resultado ([6.8](#68-marcación-móvil-reglas-del-dominio)). Se abre desde Inicio, Asistencias y los recordatorios de jornada |
| `vacaciones` | Saldo, solicitudes, detalle, solicitar, editar, reprogramar y anular |
| `perfil` | Datos del empleado, preferencias (acceso con huella o rostro y modo oscuro), recordatorios, mascota, tutorial y cuenta |
| `avisos` | Bandeja de avisos y mascota flotante |
| `actualizacion` | Busca, descarga e instala versiones nuevas (solo Android) |
| `tutorial` | Recorrido por la app guiado por la mascota: se ofrece una vez por cuenta y se repite desde Perfil → «Ver tutorial» ([10.4](#104-tutorial)) |

- Modo claro y oscuro, con una transición líquida al cambiarlo.
- Fuente del sistema operativo: San Francisco en iOS, Roboto en Android.
- En iOS 26 o superior, barra inferior nativa Liquid Glass.
- Plataformas: Android e iOS (desde iOS 15).

## 2. Configuración y ejecución

Copia [`.env.example`](.env.example) a `.env` (no se versiona) y ajusta la URL:

```
API_BASE_URL=https://servidor-de-la-empresa/api
```

```powershell
flutter pub get
flutter run --dart-define-from-file=.env
```

Sin `--dart-define-from-file` la app no conoce la URL de la API y falla al
iniciar sesión. Una compilación `release` con una URL `http` no se abre
(`AppConfig.exigirCifrado`): solo se admite en depuración.

**Avisos simulados** (solo para prototipar la mascota y la bandeja):

```powershell
flutter run --dart-define-from-file=.env --dart-define=AVISOS_DEMO=true
```

Sin esa bandera no se muestra ningún aviso simulado.

**Marcar desde el celular** necesita un teléfono real: ubicación precisa
concedida «mientras se usa la app», GPS encendido y huella o rostro
registrados: sin ellos no se puede marcar. La app no pide ubicación en segundo
plano (ver [8.3](#83-integraciones-nativas)).

**El acceso con huella o rostro** también necesita un teléfono con huella o
rostro registrados. En iPhone, si se negó el permiso de Face ID, se activa en
Ajustes → KAIS.

**Integridad del equipo.** Decisión del 23/12/2026: las marcas **no** llevan
`tokenIntegridad` (Android se distribuye por GitHub, no por Play Store; iOS va
igual por ahora). El código sigue disponible y el login de iOS todavía envía su
atestación ([8.4](#84-identidad-e-integridad-del-equipo)). Opciones de compilación
(`--dart-define`, también válidas dentro del `.env`):

| Variable | Uso |
|---|---|
| `GOOGLE_CLOUD_PROJECT_NUMBER` | Android: número del proyecto de Google Cloud vinculado en Play Console. Gradle lo copia al manifiesto (`app/build.gradle.kts`). Hoy no hace falta: solo lo usaría el token de las marcas. |
| `INTEGRITY_SIMULATED=true` | Envía `simulado-ok` en lugar del token real. Solo contra un servidor de pruebas con `INTEGRIDAD_MODO=simulado`. |
| `APP_ENVIRONMENT=pruebas` | Entorno autorizado. La simulación exige exactamente este valor. |
| `INTEGRITY_SIMULATED_HOST` | Host del servidor de pruebas. Debe ser igual al host de `API_BASE_URL`. |

La simulación solo existe en compilaciones de depuración (ni `release` ni
`profile`). Una combinación incompatible lanza `IntegrityConfigException` al
abrir la app. Nombrar el host evita simular por accidente con
el `.env` del servidor operativo; la app no puede saber por sí misma qué
servidor es de producción (ManPower ignora ahí el modo simulado).

---

## 3. Arquitectura: MVVM por funcionalidades

### 3.1. Definición

| Pieza | En KAIS | Dónde vive |
|---|---|---|
| **View** | Páginas, hojas, diálogos y widgets. Observan el estado y delegan los eventos | `features/<x>/presentation/` (`*_page`, `*_sheet`, `*_dialog`, `widgets/`) |
| **ViewModel** | `Notifier` / `AsyncNotifier` de Riverpod con el estado y las acciones de un flujo visual | `features/<x>/presentation/*_view_model.dart` |
| **Model: dominio** | Entidades inmutables, reglas de negocio y contratos de repositorio | `features/<x>/domain/` |
| **Model: datos** | Implementaciones de los repositorios (API, almacenamiento local) | `features/<x>/data/` |

```text
   View ──eventos──► ViewModel ──► Repository (contrato en domain/)
    ▲                    │                │
    └────── estado ──────┘                ▼
                               data/: api_*, local_*, *_store
                                          │
                                          ▼
                       core/: ApiClient, almacenamiento, plataforma
```

Alrededor de los módulos:

- `app/` compone la aplicación: router, shell (barra y mascota) y registro de
  fuentes de avisos.
- `shared/` contiene contratos y piezas visuales de negocio compartidas.
- `core/` es infraestructura genérica: red, almacenamiento, tema, widgets base
  y utilidades.

Esta arquitectura sigue la
[guía oficial de arquitectura de Flutter](https://docs.flutter.dev/app-architecture/guide):
capas de UI y datos separadas, MVVM, repositorios, modelos inmutables, flujo
unidireccional e inyección de dependencias. La capa de dominio es opcional
allí y aquí también: cada módulo tiene la que necesita.

### 3.2. Diferencias conscientes con la guía de Flutter

| Guía de Flutter | KAIS | Motivo |
|---|---|---|
| ViewModel con `ChangeNotifier` | `Notifier` / `AsyncNotifier` de Riverpod | Riverpod ya da estado, inyección y `AsyncValue` |
| El ViewModel solo habla con repositorios | Un ViewModel o un coordinador puede usar **servicios de plataforma** inyectados (notificaciones, apariencia). **Una View, nunca** | Envolverlos en un repositorio no añade nada |
| *Commands* para los eventos del usuario | Métodos públicos del ViewModel y, en flujos complejos, un estado `sealed` | Es el equivalente con Riverpod |
| Carpetas por capa (`ui/`, `data/`) | Carpetas por funcionalidad (`features/<x>/…`) | Escala mejor con muchos módulos |
| Evitar carpetas llamadas `widgets` | Se usa `presentation/widgets/` | Es la costumbre del proyecto |
| Una View, un ViewModel | Un ViewModel por **flujo visual con responsabilidad propia** | Una sección que solo muestra un provider existente no necesita uno |

### 3.3. Estructura de carpetas

```text
man_power_app/
├── android/                 Proyecto nativo Android (canales del actualizador, del equipo y de ubicación; márgenes de las barras)
├── ios/                     Proyecto nativo iOS (canales de apariencia, del equipo y de ubicación)
├── assets/images/           Logos de KAIS (claro y oscuro)
├── lib/
│   ├── main.dart            Arranque: preferencias, AppInfo y ProviderScope
│   ├── app/                 Composición de la app
│   │   ├── app.dart         MaterialApp, temas, idioma, escala de texto
│   │   ├── acceso/          Cubierta que tapa la app bloqueada o fuera de primer plano
│   │   ├── bootstrap.dart   Overrides de arranque (preferencias, .env, avisos)
│   │   ├── avisos/          Registro de fuentes de avisos y sus acciones
│   │   ├── router/          Rutas, pestañas (app_destinations) y guardas de sesión
│   │   ├── notifications/   Qué se abre al pulsar una notificación
│   │   ├── sesion/          Conecta la política de errores de sesión de Auth con `core/network`
│   │   ├── shell/           Barra inferior (Flutter o Liquid Glass), "Solicitar" y mascota
│   │   └── tutorial/        Lleva a la persona a lo que señala cada paso del tutorial
│   ├── core/                Infraestructura genérica (inglés)
│   │   ├── config/          AppConfig (.env) y AppInfo (versión y publicador)
│   │   ├── errors/          AppException
│   │   ├── extensions/      context.colors, context.text, context.kais…
│   │   ├── network/         ApiClient, transporte HTTP, errores y reintentos, sesión
│   │   ├── notifications/   Notificaciones locales e ids reservados
│   │   ├── platform/        Canales nativos (apariencia en iOS, identidad e integridad) y biometría
│   │   ├── storage/         Preferencias y token (almacenamiento seguro)
│   │   ├── theme/           Tema, tipografía, colores KAIS
│   │   │   ├── tokens/      Paleta, espaciado, radios y animación
│   │   │   └── transition/  Transición líquida de tema
│   │   ├── utils/           BusinessClock y ServerClock, MomentoTelefono, días hábiles, formatos, JSON
│   │   └── widgets/         Componentes del sistema de diseño
│   ├── shared/              Compartido entre módulos
│   │   ├── domain/          Contrato de avisos, tonos de estado y lo que el tutorial puede señalar
│   │   └── presentation/    Encabezado, AsyncValueView, estilos de estado, mascota, anclas del tutorial
│   └── features/            Módulos de negocio (español)
│       ├── actualizacion/
│       ├── asistencias/
│       ├── auth/
│       ├── avisos/
│       ├── inicio/
│       ├── marcacion_movil/
│       ├── perfil/
│       ├── tutorial/
│       └── vacaciones/
├── packages/
│   └── native_glass_navbar/ Copia local modificada de la barra nativa de iOS
├── test/                    Pruebas (app/, core/, features/, support/ con el backend falso y los ejemplos del contrato)
├── integration_test/        Prueba de rendimiento en dispositivo
├── test_driver/             Driver de la prueba de rendimiento
├── tool/                    preparar_release.ps1
├── codemagic.yaml           Compilación de iOS en Codemagic
└── .env.example
```

### 3.4. Módulos y sus capas

Cada módulo usa **las capas que necesita**, en este orden de dependencia:
`domain/` ← `data/` ← `presentation/`. Un módulo con datos propios de la API
tiene las tres. No se crean carpetas, interfaces ni repositorios vacíos por
obligación.

| Módulo | `domain/` | `data/` | `presentation/` | Nota |
|---|:---:|:---:|:---:|---|
| `auth` | ✅ | ✅ | ✅ | |
| `asistencias` | ✅ | ✅ | ✅ | API pública en [`public/`](lib/features/asistencias/public/): modelos de jornada y marcas, `FuenteMarca`/`EstadoMarca`, `JornadaEnVivo`, `RegistrosPeriodo` y los providers de consulta (ver [6.7](#67-asistencias-marcas-mixtas-y-jornada-en-vivo)) |
| `marcacion_movil` | ✅ | ✅ | ✅ | Usa las API públicas de `asistencias` y `auth`. Nadie depende de él: Inicio y Asistencias abren la hoja Marcar con una acción que les inyecta el router |
| `vacaciones` | ✅ | ✅ | ✅ | API pública en [`public/`](lib/features/vacaciones/public/) |
| `perfil` | ✅ | ✅ | ✅ | Preferencias locales |
| `actualizacion` | ✅ | ✅ | ✅ | Contratos `PlataformaActualizacion` y `ReleasesRepository` en `domain/`; implementaciones `CanalActualizacion` y `GithubReleasesRepository` en `data/` |
| `avisos` | compartido | ✅ | ✅ | Su contrato vive en [`shared/domain/avisos/`](lib/shared/domain/avisos/) para que cualquier módulo produzca avisos sin depender de él |
| `tutorial` | ✅ | ✅ | ✅ | API pública en [`public/`](lib/features/tutorial/public/). Usa `auth` y la preferencia «Mostrar mascota» de `avisos`; no conoce las pantallas que señala (ver [10.4](#104-tutorial)) |
| `inicio` | — | — | ✅ | Arma su resumen con datos de otros módulos ([`JornadaHoyViewModel`](lib/features/inicio/presentation/jornada_hoy_view_model.dart) combina los de la jornada de hoy; las reglas están en `asistencias/domain/jornada_en_vivo.dart` y se usan desde `asistencias/public/`); si algún día tiene un endpoint propio, tendrá `domain/` y `data/` |

### 3.5. Arranque

```text
main.dart ──► SharedPreferences + AppInfo ──► ProviderScope(overrides, retry)
    │
    ▼
¿La sesión guardada es de otra instalación? ── sí ──► se borra ──► LoginPage
    │ no
    ▼
¿Acceso con huella o rostro activado y token guardado?
    ├── sí ──► DesbloqueoPage (solo se miró si hay token; no se restaura la sesión ni se usa la red)
    │             ├── verificada ──► sigue abajo
    │             └── «Usar contraseña» ──► LoginPage
    └── no
    │
    ▼
SplashPage (restaura el token guardado y lo valida con /auth/me;
            MainShell lo renueva con /auth/refresh)
    │
    ├── sin sesión o restauración bloqueada ──► LoginPage
    ├── sin red / 5xx ──► Splash con «Reintentar» (el token se conserva)
    └── con sesión ──► MainShell (pestañas) ──► Inicio
```

- [`main.dart`](lib/main.dart) crea el `ProviderScope` raíz con
  `appOverrides(...)` ([`bootstrap.dart`](lib/app/bootstrap.dart)) y la
  política de reintentos `reintentoLectura`.
- `appOverrides` también conecta la política de sesión
  ([`politica_de_sesion.dart`](lib/app/sesion/politica_de_sesion.dart)):
  sustituye `authErrorHandlerProvider` por el manejador de Auth, así `core/`
  no conoce sus reglas. También resuelve ahí `IntegrityConfig`: una
  simulación de integridad incompatible falla al abrir la app, no al marcar.
- `main.dart` pide además `tutorialAutomatico: true`: la mascota ofrece el
  tutorial a quien no lo ha visto ([10.4](#104-tutorial)). Sin ese parámetro,
  como en las pruebas, no aparece solo.
- [`app_router.dart`](lib/app/router/app_router.dart) redirige según la
  sesión: mientras se restaura, o si no se pudo comprobar (sin red, 5xx), se
  queda en el splash; sin sesión, al login.
- [`CubiertaAcceso`](lib/app/acceso/cubierta_acceso.dart) envuelve al navegador
  en el `builder` de `MaterialApp.router` y dibuja `DesbloqueoPage` o el logo por
  encima de todo ([6.9](#69-acceso-con-huella-o-rostro)). No es una ruta.
- [`MainShell`](lib/app/shell/main_shell.dart) activa los coordinadores de
  la sesión (renovación, recordatorios, avisos de vacaciones y de
  actualización), busca una versión nueva y entrega al coordinador de
  renovación cada cambio del ciclo de vida. A una cuenta sin empleado
  vinculado le muestra un aviso fijo, el único, y le oculta «Solicitar».

---

## 4. Responsabilidades

### 4.1. View

Páginas (`*_page.dart`), hojas (`*_sheet.dart`), diálogos (`*_dialog.dart`) y
widgets (`presentation/widgets/`).

**Puede:** construir widgets, distribuir, animar, adaptarse a la plataforma,
navegar, abrir y cerrar hojas y diálogos, observar el ViewModel
(`ref.watch`), enviarle eventos, formatear valores para mostrarlos y manejar
foco, scroll y teclado.

**No puede:** hacer peticiones HTTP, usar repositorios, almacenamiento ni
servicios de plataforma, interpretar JSON, calcular saldos o jornadas,
decidir reglas de negocio, reintentar operaciones ni confirmar escrituras
inciertas.

**Estado que sí se queda en la View** (con `setState` o
`ConsumerStatefulWidget`):

| Estado | Dónde |
|---|---|
| Foco, `TextEditingController`, scroll, animaciones | View |
| Mostrar u ocultar contraseña, expandir una tarjeta | View |
| Días solicitados, saldo, permisos, validaciones de negocio | ViewModel / dominio |
| Estado de envío y resultado de una operación | ViewModel |
| Paginación o filtros que cambian la consulta | ViewModel o provider de consulta |

```dart
class VacacionesPage extends ConsumerWidget {
  const VacacionesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final estado = ref.watch(vacacionesViewModelProvider);
    return AsyncValueView(
      value: estado,
      onRetry: () => ref.invalidate(vacacionesViewModelProvider),
      data: (datos) => _Contenido(datos: datos),
    );
  }
}
```

### 4.2. ViewModel

Una clase `<Flujo>ViewModel` que extiende `Notifier` o `AsyncNotifier`, con
su provider `<flujo>ViewModelProvider`.

- Prepara los datos que necesita la View y expone carga, error, vacío y datos.
- Expone las acciones del usuario como métodos públicos.
- Usa repositorios **por su contrato** y aplica las reglas del dominio.
- Evita envíos duplicados y descarta respuestas tardías (`ref.mounted`).
- Observa `sesionIdProvider` si maneja datos privados.

**No usa** `BuildContext`, `WidgetRef`, `Navigator`, `ScaffoldMessenger`,
controladores de texto o animación, `ThemeData` ni widgets. Tampoco devuelve
colores ni iconos: devuelve estados (por ejemplo un `enum`) y la View los
traduce a colores e iconos.

```dart
class SolicitudesViewModel extends AsyncNotifier<SolicitudesState> {
  VacacionesRepository get _repo => ref.read(vacacionesRepositoryProvider);

  @override
  Future<SolicitudesState> build() async {
    ref.watch(sesionIdProvider); // otra sesión empieza de cero
    return SolicitudesState(await _repo.obtenerSolicitudes());
  }

  Future<void> anular(int id, String motivo) async {
    await _repo.anularSolicitud(id, motivo: motivo);
    if (!ref.mounted) return;
    ref.invalidateSelf();
  }
}

final solicitudesViewModelProvider =
    AsyncNotifierProvider<SolicitudesViewModel, SolicitudesState>(
      SolicitudesViewModel.new,
    );
```

Un módulo puede tener varios ViewModels: uno por flujo visual con
responsabilidad propia (por ejemplo, la lista de vacaciones, el formulario de
solicitud y la anulación,
[`anulacion_solicitud_view_model.dart`](lib/features/vacaciones/presentation/anulacion_solicitud_view_model.dart)). No se crea un ViewModel por widget ni uno vacío que solo
reenvía un provider.

**Ejemplo real:** el formulario de solicitud de vacaciones.

| Pieza | Archivo | Qué hace |
|---|---|---|
| Reglas | [`borrador_solicitud.dart`](lib/features/vacaciones/domain/borrador_solicitud.dart) | Fechas, días hábiles, jornada, saldo proyectado y cómo reconocer una escritura incierta en el historial |
| ViewModel | [`solicitud_vacaciones_view_model.dart`](lib/features/vacaciones/presentation/solicitud_vacaciones_view_model.dart) | Borrador, envío con estado `sealed` (`SinEnviar`, `Enviando`, `EnvioRechazado`, `PorConfirmar`, `Confirmada`), envíos dobles, bloqueos y la escritura sin resultado, que se busca en el historial antes de repetirla |
| View | [`solicitar_vacaciones_sheet.dart`](lib/features/vacaciones/presentation/solicitar_vacaciones_sheet.dart) | Texto del motivo y su validación visual, selectores de fecha, mensajes y cierre de la hoja |

Es un `Notifier.autoDispose.family` con el modo y la solicitud original como
argumento: vive mientras la hoja está abierta. El saldo proyectado y los
bloqueos se calculan en un provider derivado (`contextoSolicitudProvider`),
para no reiniciar el borrador cuando se recarga el saldo.

### 4.3. Model: dominio

Entidades, objetos de valor, `enum`, reglas de negocio y contratos
(`abstract interface class <Modulo>Repository`).

- Modelos inmutables (`@immutable`, `final`).
- Sin Riverpod, sin HTTP, sin almacenamiento y sin Flutter UI. Se permite
  `package:flutter/foundation.dart` (por ejemplo, `@immutable`).
- Las reglas se prueban con pruebas unitarias.
- No hay casos de uso obligatorios: se crean solo cuando una operación combina
  varias reglas o repositorios (hoy `RegistrarMarcacion` y
  `ComprobarMarcacion`).

### 4.4. Model: datos

| Archivo | Uso |
|---|---|
| `api_<x>_repository.dart` | Implementa el contrato llamando a la API con `ApiClient` |
| `local_<x>_repository.dart` | Implementa el contrato con almacenamiento local |
| `<x>_store.dart` | Persistencia local **interna** del módulo; no se expone a otros módulos y se prueba con `SharedPreferences` simulado |

Los modelos se construyen con `fromJson` en el dominio mientras el contrato de
la API y el modelo coincidan. Se separan modelos de API y de dominio solo
cuando necesiten evolucionar por separado.

### 4.5. Tipos de provider

No todo provider es un ViewModel:

| Tipo | Ejemplo | Dónde |
|---|---|---|
| Inyección de infraestructura | `apiClientProvider`, `localNotificationsProvider` | `core/` |
| Inyección de repositorio | `vacacionesRepositoryProvider` | `presentation/<x>_providers.dart` |
| Consulta derivada o de solo lectura | `periodoRecienteProvider` | `presentation/<x>_providers.dart` |
| ViewModel de un flujo | `<flujo>ViewModelProvider` | `presentation/<flujo>_view_model.dart` |
| Coordinador de efectos | `recordatoriosSyncProvider` | `presentation/<tema>_sync.dart` o `app/` |
| Preferencia o estado transversal | `mostrarMascotaProvider`, `themeModeProvider` | `*_providers.dart` o `core/` |

El provider de un repositorio es el único lugar que conoce la implementación
concreta (`ApiVacacionesRepository`); el resto usa el contrato.

### 4.6. Coordinadores de efectos

Comportamientos que no son una pantalla: programar recordatorios, detectar
cambios en las solicitudes, anunciar una versión nueva, registrar fuentes de
avisos. Viven en `*_sync.dart` o en `app/` y se activan desde el shell.

Ejemplos: [`renovacion_sesion_sync.dart`](lib/features/auth/presentation/renovacion_sesion_sync.dart)
(recibe el ciclo de vida desde el shell; la lógica no importa widgets),
[`recordatorios_sync.dart`](lib/features/perfil/presentation/recordatorios_sync.dart),
[`anunciar_vacaciones.dart`](lib/app/avisos/anunciar_vacaciones.dart),
[`anunciar_actualizacion.dart`](lib/app/avisos/anunciar_actualizacion.dart),
[`fuentes_de_avisos.dart`](lib/app/avisos/fuentes_de_avisos.dart),
[`cubierta_acceso.dart`](lib/app/acceso/cubierta_acceso.dart) (entrega el ciclo
de vida al acceso biométrico antes que a cualquier pantalla).

**Cuando `shared/` necesita datos o acciones de los módulos**, declara un
provider con lo que necesita y `app/` lo conecta en `appOverrides`; `shared/`
nunca importa `features/`. Ejemplo:
[`encabezado_y_refresco.dart`](lib/app/shell/encabezado_y_refresco.dart)
conecta `datosEmpleadoProvider` y `campanaEncabezadoProvider` (del
[encabezado](lib/shared/presentation/empleado_header.dart)) y
`refrescarDatosProvider` (de [`refrescar.dart`](lib/shared/presentation/refrescar.dart)).
Una acción que solo recarga consultas es un `Provider<void Function()>`
(como `refrescarAsistenciasProvider`), no una función que recibe `WidgetRef`.

---

## 5. Reglas de dependencias

### 5.1. Quién puede importar a quién

| Origen | Puede importar | No puede importar |
|---|---|---|
| `core/` | Dart, Flutter, paquetes externos, `core/` | `shared/`, `features/`, `app/` |
| `shared/domain/` | Dart, `foundation`, `core/utils` | Material, Riverpod, `features/`, `app/` |
| `shared/presentation/` | Flutter, Riverpod, `core/`, `shared/domain/` | `features/`, `app/` |
| `features/<x>/domain/` | Su dominio, `shared/domain/`, `core/utils`, `foundation` | `data/`, `presentation/`, Riverpod, Material |
| `features/<x>/data/` | Su dominio, `core/`, paquetes de datos | `presentation/`, el `data/` de otros módulos |
| ViewModel | Dominio, contratos, providers y servicios inyectados | Views, `BuildContext`, `WidgetRef`, `Navigator` |
| View | ViewModels, consultas, modelos, widgets, `core/`, `shared/` | `data/`, servicios de infraestructura, `app/` |
| `app/` | Todo lo necesario para componer | Reglas de negocio de un módulo |

**Uso de un módulo desde otro**

| Se permite | Se prohíbe |
|---|---|
| Sus modelos de `domain/` | Su `data/` (repositorios concretos y stores) |
| Sus ViewModels y consultas públicas | Sus páginas (para navegar está el router) |
| Sus widgets y hojas reutilizables, **solo desde Views** | Sus widgets desde un ViewModel |
| — | Ciclos entre módulos, contando `shared/` y `app/` como nodos |

**API pública (`public/`).** Un módulo con consumidores externos expone lo
que otros pueden usar en `features/<x>/public/`, con `export … show …`:

| Archivo | Qué expone | Quién lo importa |
|---|---|---|
| `domain.dart` | Modelos y reglas de `domain/` | Cualquier capa de otro módulo |
| `providers.dart` | Providers y ViewModels para leer o refrescar | ViewModels y Views de otro módulo |
| `ui.dart` | Widgets y hojas reutilizables | Solo Views |

Hoy lo tienen [`asistencias`](lib/features/asistencias/public/),
[`auth`](lib/features/auth/public/),
[`tutorial`](lib/features/tutorial/public/) y
[`vacaciones`](lib/features/vacaciones/public/). Cuando un módulo tiene
`public/`, los demás módulos y `app/` lo usan **solo desde ahí**; la
excepción es `app/router/`, que arma las páginas de los módulos que aún no
exponen `ui.dart` (**no** aplica a Auth: su router usa `auth/public/ui.dart`).
Para usar algo que no está expuesto, se agrega a su `show`: así queda a la
vista qué depende de qué. Los demás módulos (`perfil`, `actualizacion`…) se
importan directamente hasta que necesiten su propio `public/`.

`auth/public/` expone `Usuario`, `RolUsuario`, `PermisoVacaciones` y
`MotivoCierreSesion` (`domain.dart`); `authViewModelProvider`,
`usuarioActualProvider`, `motivoCierreSesionProvider`,
`manejadorErroresSesionProvider`, `esperarRenovacionProvider`,
`renovacionSesionSyncProvider`, `accesoBiometricoProvider`,
`coberturaAccesoProvider` y `appBloqueadaProvider` (`providers.dart`); y
`LoginPage`, `SplashPage`, `DesbloqueoPage`, `FilaAccesoBiometrico`,
`showActivarAccesoSheet` y `AvisoSinEmpleado` (`ui.dart`). El token almacenado, la contraseña, el repositorio
concreto y el estado del formulario no se exponen.

### 5.2. Niveles de las reglas

Estado de protección: **🧪** comprobada por
[`test/arquitectura_test.dart`](test/arquitectura_test.dart) (corre con
`flutter test`) · **👁** requiere revisión (no se puede comprobar solo con
imports).

Cómo decide la prueba qué es cada archivo de `features/<x>/presentation/`:
`*_page`, `*_sheet`, `*_dialog` y todo lo que está en `widgets/` es **View**;
`*_view_model`, `*_providers`, `*_sync`, `*_state` (y el nombre anterior
`*_controller`) es **lógica**. Un archivo que no encaja en ninguno falla la
regla de nombres. En la lógica, además, se buscan los símbolos
`BuildContext`, `WidgetRef` y `Navigator` fuera de los comentarios.

**🔴 Obligatorias**

| Regla | Protección |
|---|---|
| `features/avisos/` no importa `app/` ni otros módulos | 🧪 |
| `shared/domain/avisos/`, `shared/domain/tutorial/`, `shared/presentation/mascota/` y `shared/presentation/tutorial/` no importan `features/` ni `app/` | 🧪 |
| `features/tutorial/` no importa `app/` ni otros módulos, salvo `auth/public/` y `avisos/` | 🧪 |
| Solo `mascota_avatar.dart` importa Blobatar | 🧪 |
| Solo `foco_tutorial.dart` importa `showcaseview` | 🧪 |
| Una View no importa `data/` | 🧪 |
| Una View no usa servicios de infraestructura por medio de providers | 👁 |
| Un ViewModel no importa Views ni usa `BuildContext`, `WidgetRef` o `Navigator` | 🧪 |
| `domain/` no importa `data/`, `presentation/`, Riverpod ni Material | 🧪 |
| `data/` no importa `presentation/` | 🧪 |
| `core/` no importa capas superiores; `shared/` no importa `features/` ni `app/`; `features/` no importa `app/` | 🧪 |
| Un módulo no importa el `data/` ni las páginas de otro | 🧪 |
| Si un módulo tiene `public/`, los demás módulos y `app/` (salvo el router) lo usan solo desde ahí | 🧪 |
| Auth se consume solo desde `auth/public/`, también desde el router | 🧪 |
| `public/` solo tiene `domain.dart`, `providers.dart` y `ui.dart`; no expone `data/` y sus `export` delimitan símbolos con `show` | 🧪 |
| `public/domain.dart` solo expone `domain/`; `public/providers.dart` no expone Views | 🧪 |
| `domain/` no importa `public/providers.dart` ni `public/ui.dart` | 🧪 |
| Un ViewModel o provider no importa `public/ui.dart` | 🧪 |
| `domain/` no importa `core/platform`, `core/network`, `core/storage` ni plugins de ubicación, biometría o almacenamiento | 🧪 |
| Una View no importa `core/platform` ni plugins de ubicación o biometría | 🧪 |
| Solo `core/platform/local_biometrics.dart` importa `local_auth` | 🧪 |
| `domain/` no usa canales nativos (`package:flutter/services.dart`) | 🧪 |
| `lib/` no importa código de pruebas: las simulaciones viven en `test/` | 🧪 |
| Las reglas anteriores detectan una infracción (casos negativos con código de ejemplo en memoria) | 🧪 |
| Una operación de una cuenta nunca se ejecuta con las credenciales de otra | 🧪 (pruebas funcionales de sesión) |
| Sin ciclos entre módulos y carpetas | 🧪 |
| Los archivos de `presentation/` siguen la [convención de nombres](#61-nombres) | 🧪 |
| Las reglas de negocio no viven en Views | 👁 |
| Sin estados duplicados de la misma información | 👁 |

**🟡 De criterio** (revisión): widgets y ViewModels pequeños y legibles,
reutilizar el sistema de diseño, separar reglas de negocio de
transformaciones visuales, no crear abstracciones antes de necesitarlas y
justificar las dependencias entre módulos.

**🔵 Decisiones propias de KAIS:** idioma EN/ES en los nombres, Riverpod,
go_router, `BusinessClock`, `ApiClient`, `sesionIdProvider` para datos
privados, componentes adaptativos, modo claro y oscuro, experiencia nativa en
iOS, contrato de avisos y mascota.

### 5.3. Deuda conocida

Código anterior que no cumple las reglas. **No es un ejemplo a seguir**; se
corrige al trabajar en cada parte. La lista exacta (origen → destino, regla y
motivo) está en `_excepciones` de
[`test/arquitectura_test.dart`](test/arquitectura_test.dart); aquí solo se
describen las categorías. La prueba falla si aparece una violación nueva y
también si una excepción ya no ocurre: al corregir algo, bórralo de esa lista
y de esta tabla. No se agregan excepciones nuevas sin una decisión explícita.

Hoy no hay deuda: `_excepciones` está vacía y todo el código cumple las
reglas. Si alguna vez se acepta una excepción, se agrega aquí una fila con su
categoría, dónde ocurre y cómo se corrige.

**Problemas conocidos**

- El actualizador compara `versionCode % 1000`: el número de build debe
  quedarse por debajo de 1000 mientras se use ese esquema.

### 5.4. Reglas permanentes

Protegen la escalabilidad y la privacidad. Las de arquitectura son las de 4 y
5; las de sesión están en [Estado con Riverpod](#62-estado-con-riverpod) y
[API, sesión y errores](#9-api-sesión-y-errores); las de hora, en
[Fechas y horas](#65-fechas-y-horas); las de marcación, en
[6.8](#68-marcación-móvil-reglas-del-dominio). Además:

- La ubicación se obtiene solo dentro del flujo de marcación que la persona
  abre: no hay seguimiento en segundo plano ni se guardan recorridos.
- La app no decide la validez definitiva de una marca: los datos oficiales de
  ManPower prevalecen sobre cualquier estimación, y las rechazadas y en
  revisión siguen visibles en el historial.
- Una notificación **nunca** registra asistencia.
- No se registran contraseñas, tokens, firmas ni coordenadas.
- Las simulaciones (integridad, avisos de demostración, backend falso) quedan
  aisladas: se activan a propósito o viven en `test/`.
- Cada regla y cada modelo existen una sola vez.

### 5.5. Reglas biométricas permanentes

| Situación | Regla |
|---|---|
| Marcar asistencia | Huella o rostro **siempre**, en cada pulsación, aunque la app se acabe de desbloquear |
| Abrir KAIS desde cero | Se verifica, si el acceso está activado |
| Volver antes de 15 minutos | Se entra directo; fuera de primer plano el contenido está tapado |
| Volver tras 15 minutos o más | Se desbloquea |
| Bloquear KAIS | Conserva la sesión, los borradores y los recordatorios |
| Cerrar sesión | Elimina el token y el acceso con huella o rostro |
| Renovar la sesión | Solo `renovacionSesionSyncProvider`; desbloquear no renueva ni llama al servidor por su cuenta |
| Entra otro empleado | Se elimina la asociación del anterior |

La verificación es siempre del teléfono, sin PIN ni patrón. La app no guarda
huellas, rostros ni contraseñas, y nunca guarda que «ya está desbloqueada».

---

## 6. Convenciones

### 6.1. Nombres

Lo técnico y genérico va en **inglés**; lo propio del negocio va en
**español**. La pregunta clave: *¿esto existiría en cualquier app o es
propio de KAIS?*

| Tipo | Idioma | Ejemplos |
|---|---|---|
| UI base, tema, router, utilidades | Inglés | `PrimaryButton`, `GroupedList`, `AppTheme`, `Fmt` |
| Módulos, pantallas, modelos de negocio | Español | `features/vacaciones`, `VacacionesPage`, `SolicitudVacaciones` |
| Funciones y variables de dominio | Español | `solicitarVacaciones()`, `disponibles` |
| Mixtos (prefijo o sufijo técnico + dominio) | Ambos | `VacacionesRepository`, `SolicitudVacacionesViewModel` |

**Archivos por papel** (obligatorio en código nuevo):

| Papel | Archivo | Clase / provider |
|---|---|---|
| Página | `<x>_page.dart` | `<X>Page` |
| Hoja modal | `<accion>_sheet.dart` | `show<Accion>Sheet(...)` |
| Diálogo | `<accion>_dialog.dart` | |
| Widget del módulo | `presentation/widgets/<nombre>.dart` | |
| ViewModel | `<flujo>_view_model.dart` | `<Flujo>ViewModel` · `<flujo>ViewModelProvider` |
| Estado del ViewModel | `<flujo>_state.dart` (si no cabe junto al ViewModel) | `<Flujo>State` |
| Inyección y consultas derivadas | `<x>_providers.dart` | Sin ViewModels de pantalla dentro |
| Coordinador de efectos | `<tema>_sync.dart` | |
| Contrato de repositorio | `domain/<x>_repository.dart` | `<X>Repository` |
| Caso de uso (solo si combina reglas o repositorios) | `domain/<verbo>_<x>.dart` | `RegistrarMarcacion`, `ComprobarMarcacion` |
| Contratos de capacidades del equipo | `domain/servicios_<x>.dart` | `Servicio<Capacidad>` |
| Repositorio remoto / local | `data/api_<x>_repository.dart` · `data/local_<x>_repository.dart` | `Api<X>Repository` · `Local<X>Repository` |
| Persistencia interna | `data/<x>_store.dart` | |

**`ViewModel` o `Controller`:** si una View lo observa para dibujar un flujo y
le envía sus acciones, es un `ViewModel`. Si es una preferencia, un estado
transversal o infraestructura, es un `Controller` (en `core/`, siempre
`Controller`, por ejemplo `ThemeModeController` o `SessionTokenController`).

### 6.2. Estado con Riverpod

| Necesidad | Usar |
|---|---|
| Valor derivado de otros providers | `Provider` |
| Lectura asíncrona sin acciones | `FutureProvider` |
| Estado con acciones (síncrono / asíncrono) | `Notifier` / `AsyncNotifier` |
| Flujo continuo | `StreamProvider` |
| Consulta con parámetro | `.family` |
| Estado que se descarta al salir de la pantalla | `.autoDispose` |

- `ref.watch` para dibujar o recalcular, `ref.read` para una acción puntual,
  `ref.listen` para reaccionar a un cambio y `select` para observar solo una
  parte.
- Cada dato tiene **una sola fuente de verdad**; no se guardan copias.
- Nada de peticiones ni efectos dentro de `build()` de un widget.
- Después de un `await`, comprobar `ref.mounted` antes de tocar el estado.
- Datos privados: observar `sesionIdProvider` para descartar la sesión anterior.
  Cambia al iniciar, restaurar, expirar y cerrar sesión; **no** al renovar el
  token (los formularios y las consultas abiertas sobreviven a un refresh).
- **Sesión lógica.** Tres identidades distintas: `installationId` (el celular),
  `sesionId` (un inicio de sesión) y el `accessToken` (renovable).
  `SessionTokenController` es el único responsable del token, de su identidad
  y de su copia en el almacenamiento seguro:

  | Operación | `sesionId` | Token |
  |---|---|---|
  | `iniciar` (login) | Nueva, aunque entre el mismo usuario | Se guarda |
  | `haySesionGuardada` (arranque con acceso biométrico) | No cambia | No se entrega: solo dice si existe (completa antes un borrado pendiente) |
  | `restaurar` (arranque) | Nueva (sesión restaurada) | Se recupera del almacenamiento |
  | `renovar` | **Se conserva** | Se sustituye |
  | `expirar` / `cerrar` | Finaliza | Se borra (ver «Restauración bloqueada») |
  | `suspender` | Finaliza solo en memoria | Se conserva guardado (restauración sin red o con 5xx) |

  Toda lectura, escritura y borrado del almacenamiento pasa por una única
  cola: un borrado viejo nunca elimina el token de una sesión nueva y las
  escrituras se esperan. Los resultados tardíos se descartan: una restauración
  o un refresh que termina después de un logout o de otro login no restaura
  nada, y un login que termina después de un logout lanza
  `SessionChangedException`. Las renovaciones simultáneas de la misma sesión
  se agrupan en una; al finalizar la sesión, quien esperaba su renovación
  sigue al instante (y recibe `SessionChangedException`) sin esperar al
  servidor, y una sesión nueva nunca se une a la renovación de la anterior.
- **Restauración bloqueada.** El logout del servidor no revoca el token, así
  que un borrado fallido no puede dejar la sesión cerrada lista para volver.
  Al finalizar se activa una señal persistente
  ([`SessionRestoreLock`](lib/core/storage/session_restore_lock.dart), en
  `SharedPreferences`, sin token ni datos de la persona), se borra el token y,
  si se logró, se retira la señal. Con ella activa, `restaurar` no devuelve
  sesión y completa el borrado pendiente. `iniciar` la retira solo después de
  guardar el token nuevo; `suspender` y `renovar` no la tocan.
  **Límite:** si fallan a la vez la señal y el borrado no hay garantía
  duradera: `cerrar` devuelve `false`, el logout lo reintenta una vez más
  (`completarCierre`) y, si sigue sin poder, el login lo avisa
  (`MotivoCierreSesion.sesionSinBorrar`); entonces el acceso con huella o rostro
  se conserva, para que al reabrir siga pidiendo verificar.
- **Reinstalar en iOS.** Keychain sobrevive y las preferencias no. Antes de
  restaurar, `AuthViewModel` pregunta si la sesión es de otra instalación
  (`InstallationStorage.isFromPreviousInstall()`, o un acceso con huella o rostro
  dañado o de otra); si lo es, la borra y pide la contraseña. Se hace al abrir y no
  al entrar porque el login ya escribe la marca de la instalación nueva, aunque
  falle. Actualizar la app no cambia nada. Si no se puede leer, el splash ofrece
  «Reintentar» y no se borra ni se regenera nada.
- **Restauración sin red.** Si `/auth/me` falla por red, 5xx o una respuesta
  inesperada al arrancar, la sesión se `suspende` (el token guardado se
  conserva), `authViewModelProvider` queda en error y el splash ofrece
  «Reintentar» (vuelve a restaurar) o «Ir al inicio de sesión»
  (`omitirRestauracion`). Este provider no tiene reintentos automáticos, para
  que una restauración nunca coincida con un login en curso. Un 401 o un
  código de la política de sesión sí la finalizan y llevan al login.
- **Login.** `LoginViewModel` lleva un estado `sealed` `LoginState`
  (`LoginInicial`, `PreparandoEquipo`, `Autenticando`, `EquipoPendiente`,
  `EquipoBloqueado`, `CredencialesInvalidas`, `DemasiadosIntentos`,
  `ErrorDeConexion`, `ErrorDeEquipo`, `LoginCompletado`); quién está dentro
  sigue siendo solo de `AuthViewModel`. Un intento en curso ignora otra
  pulsación. La contraseña llega como argumento y no se guarda: está en el
  controlador de texto de `LoginPage`, que se limpia con «Cambiar cuenta»,
  si el celular está bloqueado y al salir. «Cambiar cuenta» también
  **cancela** el intento en curso (`cancelarIngreso`): su respuesta tardía no
  autentica y, si el token alcanzó a guardarse, se borra. El reintento tras la
  aprobación es **solo manual** (sin sondeo: el contrato limita los intentos);
  si sigue sin aprobar, `EquipoPendiente(reintentado: true)` lo dice.
- **Renovación.** `AuthViewModel.renovarSesion` llama a `POST /auth/refresh`
  dentro de `renovar`, sustituye el token y publica usuario y permisos (si no
  cambiaron no notifica) **en el mismo instante**, antes de soltar a quien
  espera: un envío que valida permisos espera con `esperarRenovacionProvider`
  (`null` si no hay ninguna en curso) y lee ya los nuevos. Los módulos
  esperan solo así, sin mirar `renovacionEnCurso`. Cuándo renovar lo decide un
  único coordinador,
  [`renovacionSesionSyncProvider`](lib/features/auth/presentation/renovacion_sesion_sync.dart):
  una vez al restaurar la sesión y tras cada regreso efectivo desde segundo
  plano (`hidden`/`paused` → `resumed`; `inactive` → `resumed` no cuenta),
  sin intervalo fijo. En un regreso pide además recargar las consultas en uso
  con `refrescarDatosProvider`, sin tocar el mes elegido ni los formularios
  abiertos. La recarga se pide **con la renovación ya en curso**: `ApiClient`
  retiene esas consultas y salen una sola vez al terminar (pedirla al final
  repetiría las que empezaron mientras tanto, p. ej. por un cambio de día).
  Como el ciclo de vida lo entrega `MainShell`, una ruta con sesión debe
  apilarse **sobre** el shell (`push`), no reemplazarlo. En el splash no hace
  falta: la sesión se renueva al entrar.
  - Como el refresh no pasa por la política, el ViewModel la aplica: 401
    (también `EQUIPO_BLOQUEADO`) y 403 `EQUIPO_REQUERIDO` guardan el motivo y
    expiran la sesión. Sin red, 5xx, 429 o un 200 mal formado conservan la
    sesión y el token. Si el servidor sí renovó pero la respuesta se perdió,
    la siguiente petición da 401 y pide el login.
  - **Si el token nuevo no se puede guardar** (se intenta dos veces), la
    sesión sigue con él en memoria y la próxima renovación vuelve a
    guardarlo. Si la app se cierra antes, al abrirla se usa el anterior; el
    contrato no dice si sigue valiendo: si da 401, se pide el login.
- **Usuario actual.** `usuarioActualProvider` conserva al último usuario solo
  mientras alguna pantalla privada lo observa (la transición al login) y se
  descarta con ella: sin sesión ni pantallas lanza `StateError`, y al entrar
  otra persona nunca devuelve a la anterior.
- **Logout.** `signOut` cierra la sesión local **de inmediato** (aunque haya
  una renovación pendiente o no haya red) y después envía `POST /auth/logout`
  con el token de la sesión cerrada (`bearer`), sin pasar por la política. El
  borrado del token guardado se intenta dos veces, y ningún fallo del almacén
  o del servidor impide salir. El orden importa: primero la señal o el borrado
  del token y solo después se olvida el acceso con huella o rostro.
- **Bloqueo local.** `AccesoBiometricoViewModel` no gestiona sesiones:
  `AuthViewModel` le pregunta antes de restaurar y le avisa quién entró o salió;
  al revés nunca, para no crear un ciclo ([6.9](#69-acceso-con-huella-o-rostro)).
- Diferenciar "sin datos" de "error al cargar": un error nunca se muestra como
  lista vacía o saldo cero.
- Las *Mutations* de Riverpod son experimentales: no se usan por ahora.

**Representar el estado**

| Caso | Usar |
|---|---|
| Estados simples y fijos | `enum` |
| Variantes con datos distintos (envío → confirmado con folio, error con mensaje) | `sealed class` y `switch` exhaustivo |
| Lectura asíncrona | `AsyncValue<T>` |
| Pantalla con varias partes | Clase inmutable `<Flujo>State` |

Un mismo estado se representa con un solo mecanismo. El proyecto usa
`sealed`, por ejemplo, en
[`AccionAviso`](lib/shared/domain/avisos/accion_aviso.dart) y en
`EnvioSolicitud` del
[formulario de vacaciones](lib/features/vacaciones/presentation/solicitud_vacaciones_view_model.dart).

### 6.3. Reintentos

Riverpod 3 reintenta automáticamente los providers que fallan (por defecto
hasta 10 veces, de 200 ms a 6,4 s). KAIS reemplaza esa política en el
contenedor raíz con
[`reintentoLectura`](lib/core/network/api_exception.dart):

| Error | Reintentos |
|---|---|
| Sin conexión (`NetworkException`) | Hasta 2 (1 s y 2 s) |
| HTTP 5xx | Hasta 2 (1 s y 2 s) |
| HTTP 429 | 1, solo si `Retry-After` es de 30 s o menos; sale un segundo después de esa espera |
| HTTP 401 y demás errores | Ninguno |

- El contenedor raíz mantiene una política explícita; los contenedores hijos
  la heredan.
- Los contenedores independientes definen su propia política. En `test/`,
  todo `ProviderScope` y `ProviderContainer` declara `retry`
  (`reintentoLectura`, o `(_, _) => null` si la prueba no trata de
  reintentos); la prueba de arquitectura lo comprueba.
- `ApiClient` nunca repite una petición por su cuenta: los reintentos solo
  existen en esta política de lecturas. La única excepción es un 401 de un
  token que una renovación sustituyó durante el viaje (misma sesión): el
  servidor no ejecutó nada y la petición se repite **una vez** con el token
  nuevo, también una escritura; si entretanto perdió el permiso, la rechaza
  ManPower (ver [API, sesión y errores](#9-api-sesión-y-errores)). Los tiempos y límites están cubiertos
  por `test/core/network/api_client_test.dart`.
- **Excepción contractual de la marcación:** si el desafío venció
  (`NONCE_USADO_O_VENCIDO`), `RegistrarMarcacion` pide otro y envía **una vez**
  más (ver [6.8](#68-marcación-móvil-reglas-del-dominio)).
- **Las escrituras** (crear, editar, anular, marcar) son acciones explícitas del
  ViewModel: no se ponen dentro de un provider que se recalcule y no se
  reintentan solas. Si se pierde la respuesta, el ViewModel comprueba el
  resultado antes de permitir un reenvío. Esa comprobación es una sola
  consulta, sin reintentos automáticos: se repite cuando la persona lo pide.

### 6.4. Formularios

- Mantener el borrador mientras la operación está pendiente y ante errores
  recuperables.
- Evitar envíos dobles.
- Validaciones visuales en la View; reglas de negocio en el dominio.
- Distinguir una operación **rechazada** (400, 401, 403, 404, 409, 429) de una
  de **resultado desconocido**: sin red, 408, 5xx o una respuesta que no se
  entiende. La clasifica el repositorio con una excepción de su dominio
  (`EscrituraSinConfirmar` en Vacaciones); el ViewModel solo decide el estado.
- Ningún camino deja el formulario ocupado para siempre, tampoco un historial
  ilegible: siempre se puede volver a comprobar.
- Bloquear el segundo toque **antes** de cualquier espera. Si hay una
  renovación de sesión en curso, esperarla (`esperarRenovacionProvider`),
  comprobar que la sesión sea la misma y validar entonces permisos y fechas.
- Tras un resultado desconocido no se repite ninguna escritura sin consultar
  antes el historial, aunque un reenvío fuera rechazado; si no se puede leer,
  no se escribe. Lo decide el ViewModel, no la View. Quien puede crear, editar
  o reprogramar pero no ver su historial puede reenviar si acepta que quizá ya
  esté registrada.
- El texto escrito (el motivo) vive en la hoja y se conserva en todos los casos.
- Comprobar permisos antes de mostrar acciones; el servidor tiene la última
  palabra.
- Flujos complejos: estado `sealed` en el ViewModel (inicial → enviando →
  confirmado / error / por confirmar → comprobando).

### 6.5. Fechas y horas

Toda fecha u hora de negocio se maneja en `America/La_Paz`, sin importar la
zona del teléfono:

| Necesidad | Usar |
|---|---|
| Hoy y ahora de negocio | `BusinessClock.today()` · `BusinessClock.now()` |
| Instante ISO de la API (hora de pared) | `BusinessClock.fromInstant()`: exige `Z` o desplazamiento |
| Instante con toda su precisión (UTC) | `BusinessClock.parseInstant()`: exige `Z` o desplazamiento; `fromUtc()` lo lleva a hora de pared |
| Fecha `AAAA-MM-DD` de la API | `BusinessClock.parseDate()` · `BusinessClock.formatDate()` |
| Hora de la API (`08:00`, `08:00:00`, ISO con `Z` o con desplazamiento) | `BusinessClock.parseTime()` / `parseTimeOrNull()` → [`ClockTime`](lib/core/utils/clock_time.dart) en hora de Bolivia (no `TimeOfDay`: es de Material). `null` o vacío = no disponible; un formato inválido lanza `FormatException` y el repositorio de Asistencias lo convierte en un error controlado |
| Quitar la hora o comparar días | [`Dates.dateOnly()`](lib/core/utils/dates.dart) · `Dates.isSameDay()` (no `DateUtils`) |
| Cambio de día con la app abierta | `businessDayProvider` |
| Días hábiles | [`dias_habiles.dart`](lib/core/utils/dias_habiles.dart) |
| Mostrar fechas y duraciones | `Fmt` |

`DateTime.now()` solo para tiempos técnicos (animaciones, tiempos de espera,
pausas, caché), nunca para decidir algo de negocio. La única hora real del
teléfono que se envía al servidor es `fechaHoraTelefono` (UTC, sin corregir):
se obtiene con `BusinessClock.deviceNowUtc()`.

**Reloj sincronizado.** `BusinessClock` no lee la hora del teléfono: usa
[`ServerClock`](lib/core/utils/server_clock.dart), que guarda una referencia
UTC del servidor y le suma el tiempo transcurrido (`Stopwatch`).

```text
cabecera Date (cada respuesta)  ─┐
horaServidor (contexto marcación)─┴─► ServerClock ─► BusinessClock ─► businessDayProvider ─► pantallas
```

- **Orígenes:** `ServerTimeSource.context` (`horaServidor` del contexto de
  marcación, prioridad 1) y `.httpDate` (cabecera `Date`, prioridad 2; la
  conecta `app/bootstrap.dart` a `serverDateHandlerProvider`). Una cabecera no
  pisa una referencia de contexto de menos de 5 minutos.
- **Se descarta** una muestra con latencia mayor de 2 s o negativa, y una
  respuesta tardía (enviada antes que la que dio la referencia vigente; el
  orden se mide con el reloj monotónico, no con el del teléfono).
- **Suspensión:** el `Stopwatch` no avanza mientras Android duerme. Si el reloj
  de pared del teléfono avanzó más de 2 min que el monotónico desde la
  referencia (suspensión, o el usuario adelantó la hora), la referencia queda
  obsoleta; si fue hacia atrás sigue válida. También caduca a las 12 h. Una
  muestra cuya petición atravesó una suspensión (latencia de pared y
  monotónica difieren más de 2 s, `wallLatency`) se descarta: traería la hora
  de antes de dormir.
- **Vigencia derivada:** `synchronized` no se guarda, se calcula en cada
  lectura. Cuando la referencia pasa de vigente a obsoleta (o al revés),
  `ServerClock` avisa a sus oyentes en una microtarea (nunca dentro de un
  `build`), así `businessDayProvider` se revisa aunque no llegue otra muestra.
- **Hora adelantada a mano:** sin canal nativo no se distingue de una
  suspensión, así que también cae a la hora provisional. Se corrige con la
  siguiente respuesta de ManPower (al volver a la app se recargan los datos
  en uso y, con la renovación de sesión al volver a primer plano, siempre hay
  una petición). Un reloj que cuente el tiempo dormido (p. ej.
  `elapsedRealtime` en Android) lo resolvería y queda como mejora futura.
- **Sin referencia vigente** `nowUtc()` devuelve la hora del teléfono:
  `BusinessClock.synchronized` es `false` y esa hora es provisional, no se
  presenta como oficial.
- `BusinessClock.now()` devuelve un `DateTime` de pared cuyos campos son los de
  Bolivia: **nunca** se le aplica `.toUtc()` ni se compara con un instante.
  Para comparar con un instante se convierte este con `fromInstant`.
- `businessDayProvider` cambia solo cuando cambia el día (medianoche de
  Bolivia, al reanudar la app o ante una corrección relevante del reloj o la
  caducidad de su referencia, que también recalcula la próxima medianoche;
  la espera se calcula en UTC para que el horario de verano de la zona del
  teléfono no la altere). Ningún provider global se
  reconstruye por segundo: solo los relojes visibles (Marcar cada segundo,
  Inicio cada minuto) tienen su propio temporizador.
- **En pruebas:** `RelojDePrueba.instalar()` ([`reloj_negocio.dart`](test/support/reloj_negocio.dart))
  instala un reloj controlable (teléfono, suspensión y cambios manuales de hora)
  y lo restaura con `BusinessClock.reset()` al terminar. Las pruebas que solo
  fijan el instante pueden asignar `BusinessClock.nowUtc`.

### 6.6. Dependencias externas

Una dependencia nueva se justifica (qué resuelve que el proyecto no tenga) y
se documenta aquí si afecta la arquitectura. No se introducen BLoC, GetIt,
otro router ni generación de código sin una decisión explícita.

`uuid` (UUID v4 de la instalación) y `crypto` (SHA-256 de `requestHash` y de
`clientDataHash`) están declaradas directamente. La firma y la integridad usan
las APIs oficiales de cada plataforma (Android Keystore, Secure Enclave, Play
Integrity `com.google.android.play:integrity`, App Attest), sin plugins de
terceros, detrás del canal `kais/device`.

`local_auth` (con `local_auth_android` y `local_auth_darwin`, para los textos
del diálogo en español) pide la huella o el rostro. Solo lo usa
[`LocalBiometrics`](lib/core/platform/local_biometrics.dart), siempre con
`biometricOnly` (nunca PIN ni patrón); cada módulo lo adapta en su `data/`:
`BiometriaEquipo` para marcar y `VerificadorEquipo` para entrar.

`showcaseview` (MIT, sin dependencias propias) oscurece la app y deja iluminado
lo que señala el tutorial. Solo lo usa
[`foco_tutorial.dart`](lib/features/tutorial/presentation/widgets/foco_tutorial.dart),
con **un** elemento transparente que viaja de un objetivo a otro. El orden de
los pasos, las pestañas, el desplazamiento y los botones son de la app: no se
usan los de la librería. Al actualizarla, revisa que la mascota no reinicie su
animación en cada cuadro y que el fondo no aparezca como un botón sin nombre en
el lector de pantalla, por eso va `BlockSemantics` (ambos los cubre
`tutorial_app_test.dart`).

La ubicación **no** usa `geolocator`: se revisó la versión 14.2.0 y en Android
solo entrega la hora del GPS de cada posición (`Location.getTime()`), no
`elapsedRealtimeNanos`, así que no permite saber cuánto tiene una lectura sin
depender del reloj del teléfono. Se usa un servicio propio pequeño
(`kais/ubicacion`) sobre `LocationManager` y Core Location, sin Google Play
Services.

### 6.7. Asistencias: marcas mixtas y jornada en vivo

El historial mezcla marcas del reloj biométrico y del celular. Reglas que
`asistencias/` aplica y que ningún otro módulo debe reinterpretar:

- **Fuente** ([`FuenteMarca`](lib/features/asistencias/domain/fuente_estado_marca.dart)):
  `BIOMETRICO`, `MOVIL`, `MANUAL` (corrección de RRHH) o `desconocida`
  (conserva el texto en `fuenteCodigo`). Una marca del contrato original, que
  solo trae fecha y dispositivo, es biométrica. Los tramos traen
  `entradaFuente` y `salidaFuente`.
- **Estado** (`EstadoMarca`, solo marcas del celular): `VALIDA` "Válida",
  `PENDIENTE` "En revisión", `APROBADA` "Aprobada por RRHH", `RECHAZADA`
  "Rechazada"; uno nuevo se muestra tal cual llega. Las pendientes y las
  rechazadas **siguen visibles** en el historial, con su sucursal y sus motivos
  legibles (`textoMotivoMarca`), que se despliegan al tocar la fila
  (`MarcaFila`).
- **El reloj físico no se nombra en pantalla.** Una marca biométrica se
  distingue por su icono y dice "En la empresa"; el nombre del equipo queda en
  `Marcacion.dispositivo`.
- **`dispositivoVinculado` solo dice si hay reloj asociado.** Un empleado sin
  reloj puede tener marcas del celular: ningún texto ni cálculo lo interpreta
  como "sin marcaciones".
- **`marcasPendientes`** es el contador del **periodo** consultado (la
  pantalla muestra "1 en revisión", solo si hay); no es el de hoy. En el contrato
  original no llega (`null`).
- **Contrato original vigente:** `ResumenAsistencias` conserva `empleadoId`, `nombre`,
  `apellido` y `ci` como opcionales.
- **Instantes:** `Marcacion.instante` conserva el UTC con milisegundos; `fecha`
  es la hora de pared de Bolivia, solo para mostrar. Un instante sin zona
  explícita es un error controlado: leerlo dependería de la zona del teléfono.

**Jornada de hoy.** [`JornadaEnVivo`](lib/features/asistencias/domain/jornada_en_vivo.dart)
es el resultado inmutable que leen Inicio, el detalle de la jornada y Perfil
(`jornadaEnVivoProvider`); no se recalcula en cada pantalla.

| Situación | `origen` | Qué se muestra |
|---|---|---|
| ManPower entrega tramos con alguna marca | `oficial` | Minutos de los tramos. Solo el tramo abierto cuenta en vivo con la hora de negocio y se identifica como provisional |
| Sin tramos con marcas y registros completos | `estimacion` | Suma local con las marcas candidatas ("estimadas"; la explicación, para lectores de pantalla) |
| Sin tramos y faltan registros o no se leyeron, o no se pudo leer el reporte | `insuficiente` | "—": ni una cifra ni "Sin marcar" (`estado` es `null`) |

**Solo lo de hoy cuenta como hoy.** Riverpod conserva el valor anterior de un
provider mientras recarga o si falla. `jornadaHoyProvider` y
`registrosHoyProvider` leen por eso una consulta propia de cada día
(`jornadaDelDiaProvider(dia)`, `registrosPeriodoProvider`): al cambiar el día
empiezan vacíos y las pantallas pueden usar `.value` sin comprobar la fecha.
Una recarga fallida del mismo día conserva la jornada ya leída e Inicio avisa
que no se pudo actualizar (`sinActualizar`). Los tramos de días anteriores
(`tramosReferenciaProvider`) son solo referencia del horario.

Candidatas para estimar: reloj y celular `VALIDA` o `APROBADA`. **Nunca**
`PENDIENTE`, `RECHAZADA`, de estado o fuente desconocidos ni `MANUAL`. Una
marca `VALIDA` puede no figurar en los tramos mientras no llegue la fecha de
vigencia que fija RRHH: lo oficial manda y la aprobación posterior se ve al
actualizar (no hay aviso push).

Al estimar, las marcas separadas por 15 minutos o menos
(`ventanaMarcasRepetidasMin`, el valor por defecto de ManPower) cuentan como
una sola: quien marca en el reloj y en el celular al llegar no "sale" dos
minutos después. Se toma la más temprana al entrar y la más tardía al salir;
el historial sigue mostrando todas. El tramo abierto cuenta sin tope hasta que
llegue su salida, siempre identificado como provisional.

**Resoluciones de RRHH.** No hay aviso push: se ven al recargar. Al volver a la
pestaña Asistencias (la página detecta que se muestra por `TickerMode`),
`actualizarAlMostrarProvider` recarga las consultas de asistencia en uso si la
última correcta del periodo tiene 60 s o más, o si falló; si lo visible está al
día, solo repite las que fallaron o llegaron incompletas. No repite una consulta
en curso, no renueva la sesión y conserva mes, vista y página. Volver del
segundo plano lo sigue cubriendo `renovacionSesionSyncProvider`, siempre. La
antigüedad y la espera de un 429 viven solo en
[`FrescuraConsultas`](lib/features/asistencias/presentation/frescura_providers.dart)
(una por sesión): mientras dure el `Retry-After` (60 s si no llega) ninguna
recarga, tampoco la manual, sale a la red y se conserva lo último: el error o
los registros parciales. Esa espera se mide con `deviceNowUtc()`, para que un
ajuste de la hora de negocio no la cambie. Una
recarga fallida deja en pantalla lo ya leído del mismo periodo, con un aviso
corto.

**Consulta de registros.** Un día o periodo corto se pide con `limit=100` y,
si `totalPages > 1`, se descargan las demás páginas
([`RegistrosPeriodo`](lib/features/asistencias/domain/registros_periodo.dart),
`registrosPeriodoProvider`). Se comprueba que las páginas sean las pedidas,
repitan el mismo total, pertenezcan al periodo y no traigan marcas ya recibidas
en otra página. Si algo falta o se contradice, el resultado queda incompleto
(`completo == false`, con lo que sí llegó) y el cálculo no se presenta como
completo; quien busque una marca no debe concluir que no existe. Tampoco
cuenta como fresco y, si faltó una página por un 429, lleva la espera pedida
(`esperaPedida`). Falla con
error si no llega la primera página o si terminó la sesión. El historial
mensual sigue paginado de 30 en 30 y su página la lleva
`MarcacionesMesViewModel`. El `limit` forma parte de la identidad de la
consulta (`ConsultaMarcaciones`).

### 6.8. Marcación móvil: reglas del dominio

[`marcacion_movil/domain/`](lib/features/marcacion_movil/domain/) no conoce
plugins, red ni Riverpod: recibe el repositorio y las capacidades del equipo
como contratos, que implementa
[`data/`](lib/features/marcacion_movil/data/):

| Clase | Contrato | Notas |
|---|---|---|
| `ApiMarcacionRepository` | `MarcacionRepository` | Traduce `ApiException` con `ErrorMarcacion.desdeRespuesta`; sin red, `SinRespuestaConcluyente.sinRed()`; un `201` ilegible es incierto. Entrega `horaServidor` y lo que tardó el contexto (cronómetro y hora del teléfono, para descartar una suspensión a mitad) a quien sincroniza el reloj |
| `UbicacionEquipo` | `ServicioUbicacion` | Canal `kais/ubicacion`. `estadoPermiso()` consulta sin preguntar; solo `pedirPermiso()` abre el diálogo del sistema. El GPS se enciende solo mientras se observa u obtiene. `obtenerPosicion()` descarta lecturas de más de 10 s, espera hasta 4 s a mejorar de 20 m y termina a los 15 s. `abrirAjustes(causa)` |
| `BiometriaEquipo` | `ServicioBiometria` | Adapta `LocalBiometrics` (`core/platform/`): solo huella o rostro, sin PIN. Sin sensor, sin registro, permiso negado o error del dispositivo: `noDisponible` (iOS no distingue un permiso negado); en uso: `ocupada`; demasiados fallos: `bloqueada`; no coincide o se agota el tiempo: `noReconocida`; cerrar el diálogo: `cancelada`. Si no se puede iniciar lanza `FalloBiometria`. No consulta antes los registrados: iOS responde «ninguno» también con el sensor bloqueado |
| `SeguridadEquipo` | `ServicioFirma` | Usa la identidad registrada en el login y **nunca** la crea ni la regenera: llave o id perdidos → `IdentidadPerdida`, que avisa que el siguiente login registra **otro celular** y RRHH debe aprobarlo. `FirmaInvalida` es solo la del servidor |

Permisos de ubicación: las lecturas (`observar()`, `obtenerPosicion()`) nunca
preguntan; sin permiso fallan con su causa. `permisoDenegado` al consultar
significa «se puede pedir» (nunca pedido, negado, revocado o caducado «solo
esta vez»); Android solo revela un bloqueo al pedirlo. En Android,
`MainActivity.onStop` apaga el GPS aunque haya una marca a medias.
`ubicacionSimulada` viene de `Location.isMock` /
`isFromMockProvider` y de `isSimulatedBySoftware`; una lectura sin ese dato se
descarta. No se registran coordenadas, firmas ni tokens.

- **Geocerca** (`evaluacion_geocerca.dart`): decide la sucursal más cercana
  (Haversine) con el radio y la precisión máxima **del contexto**, aunque otra
  más lejana alcance al empleado: así lo hace el servidor.
  `distancia − precisión > radio` bloquea; precisión peor que la máxima, o
  distancia entre el radio y radio + precisión, advierte. Solo orienta: decide
  el servidor. Una sucursal sin coordenadas, radio o precisión se omite.
- **Posición reciente** (`ubicacion_marcacion.dart`): como máximo 30 s
  (decisión de la app). Su edad es la que informa el sistema al entregarla
  (`edadAlRecibir`, que delata una guardada en caché) más el tiempo en la app,
  según el reloj del teléfono que más avanzó (`MomentoTelefono`: hora y
  cronómetro). No se compara la hora del GPS con la del teléfono: con el
  teléfono desfasado ninguna serviría.
- **Envío** (`RegistrarMarcacion`): revisa la posición, pide la huella o el
  rostro, refresca el contexto justo antes del desafío, prepara cada envío una
  sola vez
  (`toStringAsFixed(6)`, punto decimal en cualquier idioma; hora real del
  teléfono en UTC) y firma `nonce|latitud|longitud|fechaHoraTelefono`. Si el
  desafío venció (lo dice `NONCE_USADO_O_VENCIDO` o la hora del servidor antes
  de enviar) o la posición firmada dejó de ser reciente, repite una sola vez con
  otro desafío, la hora de ese momento y una posición reciente. Los errores HTTP se traducen con
  `ErrorMarcacion.desdeRespuesta`.
- **Últimas comprobaciones:** la posición se revisa otra vez al llegar el
  desafío. Tras firmar se espera la renovación de la sesión que haya en curso
  (`esperarRenovacionProvider`; el envío la esperaría de todos modos) y entonces
  se comprueban sesión, verificación, posición y desafío, sin más esperas hasta
  enviar. La red puede tardar después: los 30 s son un límite propio, no del
  contrato.
- **Con KAIS bloqueada** una marca ya autorizada continúa y su resultado se ve al
  desbloquear, pero no se enciende el GPS: si necesita otra posición, termina sin
  enviar.
- **Biometría obligatoria:** cada pulsación de «Marcar asistencia» exige huella
  o rostro, aunque el contexto diga `biometriaRequerida: NINGUNA` (la app no lee
  ese campo). Sin verificación no se envía **nada**: ni siquiera se usa la red.
  Por eso el cuerpo declara siempre `verificacionBiometrica: LOCAL`. La
  verificación sirve para una sola pulsación, incluido su reintento por desafío
  vencido, y caduca a los 2 minutos (`vigenciaVerificacion`): una app suspendida
  a mitad no marca al despertar. Cancelar devuelve la hoja a como estaba; el
  resto muestra un mensaje y «Reintentar». El teléfono acepta cualquier huella o
  rostro que tenga registrado: la app no sabe de quién es. Haber desbloqueado
  KAIS no cuenta como verificación de una marca.
- **Sin integridad:** el cuerpo no lleva `tokenIntegridad`, opcional en el
  contrato. Falta que ManPower confirme si una marca sin él queda `VALIDA` o
  `PENDIENTE` ([13.4](#134-validaciones-externas-pendientes)).
- **Sin respuesta** (red, tiempo agotado, 408, 5xx o respuesta ilegible):
  **nunca se reenvía**. Queda un `IntentoMarcacion` en memoria, sin coordenadas,
  firma, token ni desafío. Su intervalo está en la hora del servidor:
  `horaServidor` del contexto previo más lo transcurrido desde que se pidió.
- **Comprobación** (`ComprobarMarcacion`): busca una marca del celular nueva en
  el contexto y, si hace falta (última del reloj o cambio de día), en los
  registros de los días del intento, nunca futuros. El historial no trae el id
  de la marca: con varias candidatas el resultado sigue incierto; con registros
  incompletos no se concluye nada (`HistorialIncompleto`). Una marca anterior
  que cambió de estado no se atribuye al intento.
- Si cambia la sesión, los resultados se descartan.

#### Hoja Marcar

[`presentation/`](lib/features/marcacion_movil/presentation/) es una
hoja inferior ([`marcar_asistencia_sheet.dart`](lib/features/marcacion_movil/presentation/marcar_asistencia_sheet.dart),
abierta por la ruta `/marcar`) y separa lo que dura la hoja de lo que dura la
sesión:

| Pieza | Vive | Qué hace |
|---|---|---|
| `MarcacionViewModel` (`autoDispose`) | Con la hoja | Contexto, explicación y permiso, posición en vivo. Al salir o pasar a segundo plano apaga el GPS y sus temporizadores |
| `EnvioMarcacionViewModel` | Con la sesión | Estado `sealed` del envío (`SinEnviar`, `Preparando`, `VerificandoBiometria`, `Enviando`, `PorConfirmar`, `Comprobando`, `Registrada`, `EnvioFallido`). Cerrar la hoja no lo interrumpe; cerrar sesión lo borra |

- El envío se bloquea desde la primera pulsación. Con una respuesta perdida se
  comprueba solo una vez; si queda incierto o falla, no se puede volver a
  marcar: se ofrece comprobar de nuevo y ver los registros.
- **Salida de un intento incierto** (varias marcas posibles o una de origen
  desconocido): nunca es automática. «Mi marca no
  aparece» sale solo si el servidor respondió y sigue sin aclararse, el
  empleado vio sus registros y pasaron 2 minutos
  (`PorConfirmar.esperaDescarte`). Pide confirmación, comprueba una vez más y,
  si sigue incierto, solo desbloquea el botón: hay que volver a pulsarlo. Una
  comprobación fallida o con registros incompletos la retira, también la final;
  vuelve cuando otra responda completa y siga sin aclararse.
- **«Ver mis registros»** se despliega dentro de la hoja con los del celular (y
  los de fuente desconocida) de los días del intento
  (`ComprobarMarcacion.periodoDe`: dos si cruza la medianoche), recién pedidos
  al servidor y sin tocar el mes ni la pestaña de Asistencias. Solo cuentan como
  vistos cuando el historial **completo** se dibujó; con error o información
  incompleta no se puede descartar.
- **Un estado, un mensaje.** Orden fijo: hora, sucursal, horario, última marca y
  el botón, que cambia con lo que falta («Permitir ubicación», «Abrir
  Ajustes»…). El resultado sustituye todo eso por el `mensaje` de ManPower tal
  cual; si llega vacío o la marca se recuperó del historial, hora y estado. La
  última marca es de cualquier origen y nunca nombra el reloj.
- **Visto = pintado.** Un resultado cuenta como visto solo si la hoja lo dibujó
  abierta del todo, sin estar cerrándose y con la app en primer plano; uno que
  llega mientras se cierra se muestra al reabrir.
- Un resultado ya mostrado se retira al volver a entrar o al volver a la app
  («Marca registrada» de ayer no puede parecer la de hoy); uno que llegó con la
  app oculta se muestra al volver, y lo que está por confirmar nunca se retira.
  Con la hoja abierta a medianoche, el contexto se pide de nuevo.
- **KAIS bloqueada equivale a segundo plano:** el GPS se apaga y un resultado
  que llega no cuenta como visto; se muestra al desbloquear. Si la sesión terminó
  mientras tanto, la hoja no reanuda nada.
- Un error antes de enviar (sin red en el contexto o el desafío, biometría,
  firma) nunca es «por confirmar».
- Tras un `201` (válida, en revisión o rechazada) se recargan el contexto y las
  consultas de asistencia en uso.
- El diálogo del permiso de ubicación solo sale al pulsar «Permitir ubicación»,
  después de explicar para qué: cada vez que se abre la hoja o se vuelve a la app
  se consulta el permiso sin preguntar y, si falta, se muestra la explicación.
- Una primera posición dudosa espera 4 s a mejorar antes de mostrarse y activar
  el botón. Las posiciones (una por segundo) solo reconstruyen su sección y el
  botón.
- El reloj avanza cada segundo solo dentro de su widget y mientras se ve; sin
  el reloj sincronizado dice «Hora provisional» (`horaServidor` del contexto
  entra como `ServerTimeSource.context`).
- El botón solo orienta: se desactiva fuera de la geocerca, sin posición, con
  la marcación deshabilitada o sin sucursales. Una cuenta sin empleado
  vinculado ve un aviso y no hace ninguna petición; Inicio y Asistencias no le
  ofrecen marcar. Con la marcación deshabilitada por RRHH el botón sí sigue.

### 6.9. Acceso con huella o rostro

Opcional y apagado al inicio: una llave local para entrar sin escribir la
contraseña mientras la sesión siga vigente. No es otra forma de iniciar sesión
en ManPower ni cambia nada del servidor.

| Pieza | Qué hace |
|---|---|
| [`acceso_biometrico.dart`](lib/features/auth/domain/acceso_biometrico.dart) | Reglas y contratos: `tiempoBloqueoBiometrico` (15 min), `requiereDesbloqueo`, `VerificadorAcceso`, `AccesoBiometricoRepository` |
| `VerificadorEquipo` · `LocalAccesoBiometricoRepository` | Huella o rostro con `LocalBiometrics` · cuenta e instalación asociadas |
| [`AccesoBiometricoViewModel`](lib/features/auth/presentation/acceso_biometrico_view_model.dart) | Estado `sealed`: `AccesoDesactivado`, `AccesoDesbloqueado`, `AccesoBloqueado`, `AccesoVerificando`, `AccesoConError` |
| `coberturaAccesoProvider` | Qué tapa la app: nada, solo el logo o la pantalla de desbloqueo. El login nunca se tapa |
| [`CubiertaAcceso`](lib/app/acceso/cubierta_acceso.dart) | La dibuja sobre pestañas, hojas y diálogos **sin desmontarlos**: los borradores siguen ahí. «Atrás» no hace nada mientras cubre |

- **Activar:** una hoja lo ofrece tras entrar con contraseña si el celular tiene
  huella o rostro; con «Ahora no» no se vuelve a ofrecer a esa cuenta, pero
  cerrar la hoja sin decidir no cuenta como rechazo. También está
  en Perfil → Preferencias. Activar y desactivar piden verificar.
- **Textos:** «Face ID» o «Touch ID» en iPhone; «huella o rostro» en Android.
- **Cuándo bloquea:** al abrir la app desde cero, tras 15 minutos en segundo
  plano y con «Bloquear KAIS» (Perfil → Cerrar sesión). El tiempo es el del
  reloj del teléfono que más avanzó (`MomentoTelefono`: hora y cronómetro); si
  la hora retrocedió más de un minuto, se bloquea.
- **El diálogo** se abre solo una vez por bloqueo; cancelarlo deja el botón. Tras
  un bloqueo manual no se abre enseguida, porque Face ID desbloquearía al
  instante: se espera al botón o a volver a la app.
- **Al arrancar** no se lee el token para usarlo ni se llama al servidor hasta
  verificar. Un borrado pendiente (`SessionRestoreLock`) va antes: lleva al login.
- **«Usar contraseña»** lleva al login con la sesión fuera de memoria, sin
  avisar al servidor. El token guardado sigue hasta el siguiente ingreso: si se
  cierra la app sin entrar, al abrirla vuelve a pedir huella o rostro. Antes
  avisa, una sola vez, de lo que se perdería: cambios sin guardar en un formulario
  de vacaciones (también solo el motivo; abierto sin tocar, no) o una marca por
  confirmar. Cada módulo dice si tiene algo (`cambiosSinGuardarProvider`,
  `marcaPorConfirmarProvider`), `app/` lo une y `DesbloqueoPage` lo muestra sin
  saber qué es.
- **Token vencido:** se pide la contraseña; si entra la misma cuenta, el acceso
  sigue activo. Se retira si entra otra, al cerrar sesión o si el celular ya no
  tiene huella ni rostro y se entró con contraseña. Un fallo técnico del sensor
  (`deviceError`) no lo retira. Si está dañado o es de otra instalación, tampoco
  vale la sesión guardada ([6.2](#62-estado-con-riverpod), «Reinstalar en iOS»).
- **Fuera de primer plano** (`inactive` incluido, porque iOS deja de dibujar
  después) se ve solo el logo, salvo que el diálogo abierto sea el de la propia
  verificación. Con el acceso desactivado Flutter no tapa nada.
- **Vista en el selector de apps**, con o sin el acceso activado: Android 13 o
  superior no guarda la miniatura (`setRecentsScreenshotEnabled(false)`); en
  versiones anteriores solo está la cubierta de Flutter, que puede no llegar a
  tiempo. No se usa `FLAG_SECURE`: las capturas de pantalla siguen permitidas. En
  iOS, `SceneDelegate` pone una cubierta nativa con el logo al pasar a segundo
  plano y la retira sola al volver, en 1 segundo como máximo. La animación de
  cambio de tema se corta al dejar el primer plano, porque su captura se dibuja
  por encima de todo.
- Toda verificación recuerda la sesión y el bloqueo en que empezó: un resultado
  tardío se descarta.

**Límites aceptados:** entra cualquier huella o rostro registrado en el
teléfono; la app no detecta si se agregó otro después; durante 15 minutos quien
tenga el teléfono desbloqueado entra sin verificar; y es un bloqueo de la app,
no un cifrado del token con la biometría.

---

## 7. Sistema de diseño

Todos los valores visuales salen de [`lib/core/theme/`](lib/core/theme/):

- **Colores:** [`tokens/app_palette.dart`](lib/core/theme/tokens/app_palette.dart)
  (esquemas claro y oscuro completos de Material 3) +
  [`kais_colors.dart`](lib/core/theme/kais_colors.dart) (`ThemeExtension` con
  colores propios: éxito, advertencia, estados, vidrio, interruptores).
- **Tipografía:** [`app_typography.dart`](lib/core/theme/app_typography.dart).
  Sin `fontFamily`, para usar la fuente nativa de cada sistema; respeta el
  tamaño de texto del usuario, limitado a 1.35× para no romper el diseño.
- **Espaciado, radios y animación:**
  [`tokens/app_spacing.dart`](lib/core/theme/tokens/app_spacing.dart)
  (`AppSpacing`, `AppRadius`, `AppMotion`).

En los widgets se accede con `context.colors`, `context.text`, `context.kais`
y `context.mono()`. **No uses colores ni tamaños sueltos en las pantallas.**
Un valor que solo tiene sentido en una composición concreta puede quedarse
local; si se repite, pasa a los tokens.

**Componentes** ([`core/widgets/`](lib/core/widgets/) y
[`shared/presentation/`](lib/shared/presentation/)):

| Necesidad | Componente |
|---|---|
| Botón principal, enlace, botón circular | `PrimaryButton`, `LinkButton`, `CircleIconButton` |
| Aviso sobre el celular en el login | `AvisoEquipo` (`EquipoPendienteView` con `RelojArena`, `EquipoBloqueadoView`, en `auth/presentation/widgets/`) |
| Listas agrupadas y filas | `GroupedList`, `GroupedRow`, `GroupedTile`, `GroupedTextField` |
| Hoja modal | `showAppBottomSheet`, `BottomSheetLayout`; `BottomSheetPage` si la hoja es una ruta |
| Confirmación | `showConfirmDialog` |
| Selector de fecha | `showAdaptiveDatePicker` (rueda en iOS, calendario en Android) |
| Carga, error y reintento | `AsyncValueView`, `ErrorMessage` |
| Pestaña de una cuenta sin empleado vinculado | `PaginaSinEmpleado` |
| Lo que dice la mascota (globo con punta) | `GloboMascota`, `GloboQueHabla` (`shared/presentation/mascota/`) |
| Superficie de vidrio y página | `GlassSurface`, `PageScaffold`, `PageScrollView` |
| Paso en curso de una marca (sin giro con movimiento reducido) | `IndicadorProgreso` (`marcacion_movil/presentation/widgets/`) |
| Encabezados y textos | `SectionHeader`, `CaptionText`, `StatValue` |
| Otros | `SegmentedControl`, `StatusLabel`, `FeedbackBanner`, `InfoChipGrid`, `AppToggle`, `TapScale`, `ThemeToggle`, `AppLogo` |

**Qué patrón usar**

| Necesidad | Patrón de KAIS |
|---|---|
| Pantalla principal | `PageScaffold` con `PageScrollView`: cifras primero, detalle bajo demanda |
| Acción principal | `PrimaryButton` debajo de los datos (compacto dentro de un resumen) |
| Operación breve | Hoja inferior; si se abre por enlace o recordatorio, ruta con `BottomSheetPage` |
| Acción secundaria | `LinkButton`; `TextButton` centrado en el acceso |
| Estado de un registro | `StatusLabel` |
| Advertencia o error de una operación | `FeedbackBanner` |
| Mensaje de ManPower | Tal cual y una sola vez por operación |
| Confirmar una decisión sin datos que escribir | `showConfirmDialog` |

**Seis reglas**

1. Primero los datos principales; el resumen de Vacaciones es la referencia.
2. La acción principal va debajo de la información a la que se refiere.
3. Las operaciones breves se abren en una hoja y conservan la pantalla de origen.
4. Textos breves y sin repetir: un título y una frase. La explicación que solo
   ayuda al lector de pantalla va en `Semantics`.
5. Nunca se recortan las advertencias, los resultados inciertos ni la
   diferencia entre pendiente y rechazado.
6. Se comprueba en claro y oscuro, pantallas pequeñas y grandes, texto
   ampliado, lector de pantalla, movimiento reducido, carga, vacío y error, en
   Android e iOS.

**Logo del acceso** ([`logo_acceso.dart`](lib/features/auth/presentation/widgets/logo_acceso.dart)):
al sustituir el formulario por un aviso sobre el celular, el logo se derrite en
una gota (`LiquidBlob.dropAt`), sube al encabezado y se vuelve a formar en el
mismo lugar y tamaño que en Inicio (`AppLogo.header`,
`PageScaffold.headerHeightOf`); con «Cambiar cuenta» regresa igual. El ritmo
está en `_Fases` y la duración en `LogoAcceso.viaje`; el aviso espera
`LogoAcceso.despeje` para aparecer. El login y las pestañas comparten esas
medidas: cámbialas solo ahí. Con movimiento reducido
ni el logo viaja, ni el reloj de arena corre, ni gira el icono de «Verificando…».

**Transición de tema líquida** ([`lib/core/theme/transition/`](lib/core/theme/transition/)):
al cambiar de tema, el nuevo se derrama desde el interruptor como una mancha
orgánica. `ThemeTransitionHost` envuelve la app y cualquier widget puede
usarla:

```dart
ThemeTransition.run(
  context,
  origin: ThemeTransition.originOf(context), // centro del widget tocado
  apply: () => ref.read(themeModeProvider.notifier).setDark(true),
);
```

Cubre la pantalla en cualquier tamaño u orientación, se cancela si la pantalla
rota a mitad de la animación y cambia a un fundido si el sistema tiene
activado "reducir movimiento". `LiquidBlob` genera solo la silueta y se puede
reutilizar.

---

## 8. Navegación y plataformas

### 8.1. Rutas

- Rutas en [`app_routes.dart`](lib/app/router/app_routes.dart): `/`
  (splash), `/login`, `/inicio`, `/vacaciones`, `/asistencias`, `/perfil` y
  `/marcar`.
- Pestañas en [`app_destinations.dart`](lib/app/router/app_destinations.dart):
  el router (`StatefulShellRoute.indexedStack`) y la barra se generan a partir
  de esa lista. Cada pestaña define su icono Material y su SF Symbol.
- Los módulos no conocen las rutas: si una página navega a otra pestaña,
  recibe la acción por constructor desde `app_destinations.dart` (por
  ejemplo `InicioPage(verAsistencias: …)`).
- Guardas de sesión en [`app_router.dart`](lib/app/router/app_router.dart).
- `/marcar` es una ruta protegida que **es** una hoja inferior
  ([`BottomSheetPage`](lib/core/widgets/app_bottom_sheet.dart), con el aspecto
  de `showAppBottomSheet`): se abre con `abrirMarcar()` (`push`, sin apilar
  otra) desde Inicio y Asistencias, y al cerrarla (X, gesto, barrera o «atrás»)
  se sigue en la pestaña de origen. El shell queda montado debajo, porque en él
  viven los coordinadores de la sesión (la renovación al volver a primer plano).
  Abierta por enlace directo (`go`), el router la rehace como Inicio con
  `/marcar` encima.
- Al pulsar un recordatorio de jornada se abre `/marcar` (ver
  [10.1](#101-notificaciones-del-teléfono)).
- El desbloqueo no tiene ruta: es una cubierta sobre el navegador. Así vuelve
  exactamente a donde se estaba, con hojas y formularios abiertos.

### 8.2. Barra inferior

| Plataforma | Barra |
|---|---|
| Android | Barra propia de Flutter |
| iOS anterior a 26 | Barra propia de Flutter |
| iOS 26 o superior | Barra nativa Liquid Glass ([`packages/native_glass_navbar`](packages/native_glass_navbar/README_KAIS.md)) |

- **"Solicitar"** (el botón central) no es una pestaña: abre la hoja de
  solicitud de vacaciones. Se inserta en la mitad de las pestañas. No aparece
  sin empleado vinculado (la barra nativa queda con 4 posiciones).
- En la barra nativa, "Solicitar" ocupa una posición. Con las 4 pestañas
  actuales, la barra nativa ya usa sus **5 posiciones**, el máximo del
  paquete. Ver [Agregar una pestaña](#125-agregar-una-pestaña).
- La mascota flota sobre la última pestaña (Perfil), alineada al borde
  derecho.
- En la barra nativa, el "+" lo dibuja iOS: una marca invisible en el centro le
  dice al tutorial dónde está. Si "Solicitar" deja de quedar al centro, hay que
  moverla (`main_shell.dart`).
- **Android, botones del sistema:** la app dibuja detrás de las barras del
  sistema (`edgeToEdge`) y la barra propia reserva su margen con `SafeArea`.
  En Android 10 (EMUI) ese margen podía quedarse en 0 tras bloquear la
  pantalla, y la barra quedaba debajo de atrás / inicio / recientes.
  `MainActivity.onWindowFocusChanged` vuelve a pedir los márgenes cada vez
  que la app recupera el foco. Al tocar la barra o el `edgeToEdge`, prueba
  bloquear y desbloquear el teléfono con la app abierta.
- La apariencia (sistema, claro u oscuro) se comunica a iOS por el canal
  `kais/appearance` ([`native_appearance.dart`](lib/core/platform/native_appearance.dart)
  y `ios/Runner/AppDelegate.swift`), porque la barra nativa sigue el estilo
  de la ventana y no el tema de Flutter.

### 8.3. Integraciones nativas

| Canal | Plataforma | Uso |
|---|---|---|
| `kais/appearance` | iOS | Forzar claro u oscuro en las vistas nativas |
| `kais/device` | Android e iOS | Identidad e integridad del celular (ver 8.4) |
| `kais/ubicacion` y `kais/ubicacion/posiciones` | Android e iOS | Permiso, ajustes y lecturas de ubicación al marcar (`LocationChannel.kt` / `.swift`) |
| `kais/actualizacion` | Android | versionCode, ABIs, permiso e instalación del APK, abrir el navegador (`MainActivity.kt`) |
| `MainActivity.onCreate` | Android | Evita atender otra vez una notificación ya pulsada cuando Android recrea la pantalla (ver 10.1) |
| `MainActivity.onCreate` · `SceneDelegate` | Android 13+ · iOS | Oculta el contenido en el selector de apps (ver 6.9) |
| `MainActivity.onWindowFocusChanged` | Android | Vuelve a pedir los márgenes de las barras del sistema al recuperar el foco (ver 8.2) |
| Plugin `native_glass_navbar` | iOS | Barra Liquid Glass |
| Plugin `local_auth` | Android e iOS | Huella o rostro al marcar y al entrar |

**Permisos de la marcación.** Android: `ACCESS_FINE_LOCATION`,
`ACCESS_COARSE_LOCATION` y `USE_BIOMETRIC`; iOS:
`NSLocationWhenInUseUsageDescription`,
`NSLocationTemporaryUsageDescriptionDictionary` (precisión completa cuando solo
se dio la aproximada) y `NSFaceIDUsageDescription` (un solo texto para entrar y
marcar). **Nada de
ubicación en segundo plano** (ni `ACCESS_BACKGROUND_LOCATION`, ni servicios en
primer plano, ni «Always»): al agregar un plugin, revisa el manifiesto
fusionado (`build/app/intermediates/merged_manifest/`).

Por `local_auth`, `MainActivity` es un `FlutterFragmentActivity` y los temas de
Android (`values*/styles.xml`) heredan de `Theme.AppCompat` (sin eso el diálogo
de huella falla en Android 8 o anterior), con `android:colorBackground` blanco o
negro: el gris de AppCompat cambiaría el fondo del arranque. `LocationChannel.swift` está en
`Runner.xcodeproj` pero, como el resto de `.swift`, **no se compiló** (sin Mac).

### 8.4. Identidad e integridad del equipo

Código: `core/platform/device_channel.dart` (canal), `device_integrity.dart`
(tokens y atestación), `core/storage/installation_storage.dart` (identidad),
`device_providers.dart` (providers). Nativo: `DeviceChannel`,
`DeviceIdentityService` y `DeviceIntegrityService` en
`android/app/src/main/kotlin/…` y `ios/Runner/` (`.kt` y `.swift`).

- **Identidad de instalación:** UUID v4 en almacenamiento seguro más una llave
  ECDSA P-256 en hardware (Keystore con StrongBox y alternativa TEE; Secure
  Enclave). Es independiente de la sesión: cerrar sesión, cambiar de empleado
  y actualizar la app **no** la tocan.
  El acceso con huella o rostro guarda para qué instalación se activó, pero no
  usa ni cambia esta llave.
- **Formatos del contrato:** clave pública en base64 (Android SPKI DER de 91
  bytes; iOS `04‖X‖Y` de 65 bytes) y firma ECDSA SHA-256 en DER, que se envía
  en base64 estándar. El canal valida la forma de la clave (cabecera P-256
  completa) y de la firma.
- **`InstallationStorage.ensureIdentity()`** aplica la matriz de pérdida de
  llaves:

  | Id | Llave | Resultado |
  |---|---|---|
  | ausente | ausente | identidad inicial |
  | presente | operativa | se reutiliza |
  | presente | perdida o invalidada | identidad nueva (id y llave) |
  | ausente confirmado | existe | identidad nueva coherente |
  | presente | temporalmente inaccesible | no se toca nada; `InstallationException(temporarilyUnavailable)` |
  | lectura dudosa | — | `InstallationException(indeterminate)`, nunca regenera |
  | — | plataforma incompatible | `InstallationException(unsupported)` |

  Una firma rechazada por el servidor (`403 FIRMA_INVALIDA`) **no** pasa por
  aquí y nunca regenera la identidad. Al regenerar se borra primero lo viejo
  (marca, id, App Attest, llave) y el id nuevo se escribe al final: una
  interrupción siempre se repara en el siguiente arranque. En iOS una marca
  local en `SharedPreferences` detecta reinstalaciones (el Keychain sobrevive);
  Android no la usa, porque desinstalar ya borra todo.
  `isFromPreviousInstall()` lo consulta sin cambiar nada, y lanza si no se pudo
  leer.
- **Almacén propio:** el id no comparte espacio con el token. En Android usa
  `resetOnError: false`: el valor por defecto del plugin borra lo que no pudo
  descifrar y devuelve `null`, y un fallo pasajero parecería "id ausente". En
  iOS usa `first_unlock_this_device` (no viaja a otro iPhone).
- **Pérdida de llave en Android:** solo `KeyPermanentlyInvalidatedException` o
  un código del Keystore de llave corrupta o inexistente. Una
  `UnrecoverableKeyException` sin esa causa es temporal.
- **Errores nativos:** `DeviceException` con `DeviceErrorCode`
  (`keyUnavailableTemporarily`, `keyPermanentlyInvalidated`, `keyNotFound`,
  `unsupported`, `integrityUnavailable`, `integrityFailed`,
  `integrityKeyInvalid`, …). Los fallos de integridad devuelven `null`.
- **Integridad de las marcas, en pausa:** hoy solo el login de iOS usa
  `DeviceIntegrity` (la atestación). `prepare()` y `tokenFor()` se conservan sin
  uso; si se retoman, Marcación debe llamarlos a ellos, nunca al canal
  directamente: así se respeta el modo simulado.
- **Android:** el Keystore no se incluye en copias de seguridad y los
  archivos/preferencias de la app (donde `flutter_secure_storage` guarda el id)
  están excluidos en `backup_rules.xml` y `data_extraction_rules.xml`
  (`allowBackup="false"`): el id nunca viaja a otro teléfono.
- **iOS:** App Attest y Secure Enclave son llaves distintas. La atestación se
  genera una vez por identidad y se reenvía en cada login (Apple solo permite
  atestiguar una llave una vez). Una llave ya atestiguada no se reemplaza
  aunque Apple la dé por inválida: el servidor valida la atestación una sola
  vez por celular y rechazaría las aserciones de otra. No se pueden compilar aquí: los tres `.swift`
  están agregados a `Runner.xcodeproj` pero **no se compilaron** (sin Mac).
- **Pruebas:** `test/core/platform/`, `test/core/storage/` y
  `test/support/fake_device_channel.dart`. Las claves y firmas reales solo se
  comprueban en un dispositivo. El contrato no trae una firma completa que
  verificar: la prueba usa un vector P-256 propio sobre su cadena de ejemplo,
  verificado aparte con `openssl`.

Lo que falta confirmar fuera de la app está en
[Validaciones externas pendientes](#134-validaciones-externas-pendientes).

---

## 9. API, sesión y errores

| Endpoint | Uso en la app |
|---|---|
| `POST /auth/login` | Login con usuario, contraseña y datos del celular |
| `POST /auth/refresh` | Renovar el token al restaurar y al volver del segundo plano |
| `GET /auth/me` · `POST /auth/logout` | Restaurar sesión, permisos y salir |
| `GET /mis-asistencias` | Inicio (últimos 14 días) y Asistencias (mes elegido: el actual y los 11 anteriores) |
| `GET /mis-asistencias/marcaciones` | Registros de hoy (`limit=100` y páginas adicionales) y pestaña "Marcaciones" (30 por página) |
| `GET /vacaciones/mi-cuenta` | Saldo, periodos y movimientos |
| `GET /vacaciones/mis-solicitudes` | Lista y detalle de solicitudes |
| `POST /vacaciones/solicitudes` | Solicitar |
| `PATCH /vacaciones/mis-solicitudes/:id` | Editar una pendiente |
| `POST …/:id/anular` · `POST …/:id/reprogramar` | Anular / reprogramar |
| `GET /movil/marcacion/contexto` | Marcar: si está habilitada, geocercas, biometría, horario, última marca y hora del servidor |
| `POST /movil/marcacion/desafio` | Desafío de un solo uso para cada envío |
| `POST /movil/marcaciones` | Registrar la marca firmada |

El contrato nuevo es una adición al original: lo que no menciona sigue vigente.

- **Cliente:** todas las peticiones pasan por
  [`ApiClient`](lib/core/network/api_client.dart), que añade el token Bearer y
  convierte las respuestas de error en `ApiException`.
- **Sesión:** el `accessToken` se guarda en Keychain/Keystore
  (`flutter_secure_storage`) solo a través de `SessionTokenController`. Al abrir la app se
  restaura, se valida con `/auth/me` y se renueva con `/auth/refresh`
  (ver [Estado con Riverpod](#62-estado-con-riverpod)). El acceso con huella o
  rostro no agrega ningún endpoint ni campo: ManPower no sabe que existe.
- **Cuerpo del login.** Solo los campos del contrato: `username`, `password`,
  `installationId`, `plataforma` (`android`/`ios`), `appVersion`
  (`AppInfo.version`, p. ej. `1.0.7`), `clavePublica`, y si existen
  `nombre`, `fabricante`, `modelo` y `sistemaVersion`. En iOS además
  `atestacionIntegridad`. El contrato la marca obligatoria en iOS; si App
  Attest no está disponible la app la omite y decide el servidor: si la admite,
  se entra; si responde 400, se explica que no
  aceptó los datos del celular. **Producción aún no conoce el campo**
  (22/12/2026: «property atestacionIntegridad should not exist»): si el 400 es
  solo por la atestación, `ApiAuthRepository` repite el login una vez sin ella y
  no la vuelve a enviar mientras la app siga abierta. Al reabrirla prueba de
  nuevo, así que no hay que publicar otra versión cuando el servidor la admita.
  `fid` (push) no se envía. Los datos
  salen de [`LocalEquipoRepository`](lib/features/auth/data/local_equipo_repository.dart).
- **Respuestas del login:**

  | Respuesta | Qué se ve |
  |---|---|
  | 403 `EQUIPO_PENDIENTE` | «Celular pendiente», con «Reintentar acceso» y «Cambiar cuenta»; tras reintentar, además, que sigue pendiente |
  | 403 / 401 `EQUIPO_BLOQUEADO` | «Celular bloqueado», con «Cambiar cuenta»; con la sesión abierta, el motivo en el formulario |
  | 401 / 400 | Mensaje del servidor en el formulario |
  | 400 con `fieldErrors` de un dato del celular | «No se aceptaron los datos de este celular…» |
  | 429 | Mensaje con la espera de `Retry-After` o, si no llega, los 5 minutos del contrato |
  | Sin red, 5xx, 200 mal formado | Error recuperable |
  | Identidad del celular no disponible | Mensaje con la salida (reintentar, reinstalar o avisar a RRHH) |

  Un usuario con `empleadoId: null` entra y ve el aviso de contactar a RRHH.
  Una sesión guardada sin celular (versión anterior) termina en el primer
  refresh con `EQUIPO_REQUERIDO` y pide entrar de nuevo.
- **Petición pública y autenticada:** `ApiClient` distingue ambas.
  - *Pública* (`auth: false`: login, refresh y logout): no
    espera renovaciones, no comprueba la sesión y su error nunca expulsa una
    sesión (un 401 de login es "credenciales incorrectas"). Sin más, no envía
    `Authorization`; refresh y logout pasan el token explícito con
    `post(…, auth: false, bearer: token)` para no esperar su propia
    renovación (bloqueo circular).
  - *Autenticada* (por defecto): espera la renovación en curso
    (`SessionTokenController.renovacionEnCurso`), comprueba que la sesión de
    origen siga siendo la misma antes y después de esperar y, si cambió, lanza
    `SessionChangedException` y descarta la respuesta, **también si fue un
    error o un fallo de red** (un 401, un 403 o un timeout tardío de la sesión
    anterior no llega a la pantalla de la nueva; con la sesión vigente, un
    fallo de red es `NetworkException`). Todo error de una petición
    autenticada se entrega a `onAuthError(error, tokenUsado:)` **solo si el
    token usado sigue siendo el vigente**.
  - *401 durante una renovación:* si llega mientras se renueva el token, se
    espera a que termine; si dentro de la misma sesión el token cambió, la
    petición se repite una sola vez con el nuevo (un 401 no ejecutó nada) y
    el token viejo nunca expulsa a la sesión. Si el reintento también da 401,
    se aplica la política normal.
- **Política de sesión:** `core/network` solo ofrece el gancho
  (`authErrorHandlerProvider`; por defecto un 401 autenticado cierra la sesión
  del token usado). `app/` lo sustituye por el manejador de Auth, que aplica
  [`PoliticaSesion`](lib/features/auth/domain/politica_sesion.dart) (dominio
  puro). Solo estos casos finalizan la sesión, y guardan el
  `MotivoCierreSesion` que la pantalla de login muestra (se borra al volver a
  entrar):

  | HTTP | Código | Efecto |
  |---|---|---|
  | 401 | (petición autenticada con el token vigente) | Finaliza (`sesionVencida`) |
  | 401 | `EQUIPO_BLOQUEADO` | Finaliza y explica el bloqueo |
  | 403 | `EQUIPO_REQUERIDO` | Finaliza y pide un nuevo login con el celular |
  | 409 | `EQUIPO_NO_COINCIDE` | Finaliza |

  No cierran la sesión: 403 de permiso insuficiente, `EMPLEADO_NO_VINCULADO`,
  `FIRMA_INVALIDA`, `MARCACION_DESHABILITADA`, 409 de vacaciones o
  `NONCE_USADO_O_VENCIDO`, 429, 5xx y cualquier código desconocido: no hay
  comodín `EQUIPO_*`. Un 401 tardío de un token ya sustituido tampoco.
- **Hora del servidor:** `ApiClient` entrega a `onServerDate` una
  `ServerDateSample` (`serverUtc` de la cabecera `Date`, `sentAt`,
  `receivedAt` y `latency` medida con cronómetro) por cada respuesta, incluso
  de error. Una cabecera ausente o inválida se ignora sin afectar la petición.
  Alimenta el reloj sincronizado (ver [Fechas y horas](#65-fechas-y-horas)).
- **Aislamiento por cuenta:** cada inicio de sesión tiene un número
  (`sesionIdProvider`). Los datos privados lo observan, así que al salir,
  expirar o entrar otra sesión se descartan su caché y sus respuestas
  pendientes. Lo que se guarda
  en el teléfono va con el id de la cuenta en la clave.
- **Permisos de vacaciones** (`PermisoVacaciones`):
  `vacaciones.personales.ver`, `.crear`, `.editar`, `.anular` y `.programar`.
  Sin `ver`, no se carga el historial (se puede tener permiso para solicitar
  sin poder consultar). Los botones de solicitar, editar, reprogramar y anular
  solo aparecen con su permiso y si la vacación no ha iniciado. El servidor
  tiene la última palabra.
- **Fechas de una solicitud:** entre 1 y 366 (`dias.length`; una media jornada
  también es una fecha), sin repetir, al crear, editar y reprogramar
  (`validarFechas`). El formulario lo avisa antes de enviar.
- **Escrituras de vacaciones sin respuesta concluyente:** según las
  reglas de [6.4](#64-formularios), se busca la solicitud en
  `GET /vacaciones/mis-solicitudes`, sin depender del saldo.

  | Operación | Qué la confirma |
  |---|---|
  | Crear | Una que no existía antes, con los mismos días y jornadas: pendiente, ya resuelta por RRHH o en un estado desconocido |
  | Editar | El mismo ID con los días, las jornadas y el motivo enviados (también si se quitó) |
  | Reprogramar | `reprogramadaDesdeId` de la original y los mismos días |
  | Anular | El mismo ID en estado `ANULADA` |

  Si al crear no se conocía el historial previo (solo vale una pendiente) o no
  está pendiente, se muestra «Solicitud encontrada», sin afirmar que la creó ese
  envío. Si el formulario se editó después, se avisa que esos cambios no se
  enviaron. Un 2xx solo confirma con un estado conocido y sus días: editar y
  anular exigen además el mismo ID (anular, `ANULADA`), y reprogramar un ID nuevo
  con `reprogramadaDesdeId` de la original. No se exige que los días sean los
  enviados. Al anular, si el historial la
  muestra con otro estado se puede volver a anular, y si no aparece o no se
  puede consultar, solo comprobar de nuevo. Si la sesión cambió, el
  resultado se descarta. Una consulta ilegible da un error breve
  (`RespuestaIlegible`), nunca uno técnico.
- **Usuario:** `Usuario.fromRespuesta` acepta `user`, `usuario` o el objeto
  directo (`/auth/me`). El estado se compara normalizado (`activo` ≡
  `ACTIVO`) y un valor desconocido se conserva en `estado`. `equipoMovilId`
  es opcional y un usuario sin `empleadoId` es válido (`tieneEmpleado`).
- **Errores:** `ApiException` conserva `statusCode` (siempre el HTTP real),
  `message` (un arreglo se une con saltos de línea), `fieldErrors`,
  `retryAfter` (cabecera `Retry-After` en segundos o fecha HTTP) y `code`, el
  código de negocio del cuerpo (`EQUIPO_PENDIENTE`, `NONCE_USADO_O_VENCIDO`,
  `MARCA_MUY_SEGUIDA`...; `null` en los errores estándar). Un código
  desconocido se conserva y cada módulo decide cómo tratarlo; no se comparan
  prefijos. Los mensajes de la API (`message`, `fieldErrors`) se muestran
  tal cual; 429 y 5xx tienen mensajes propios y un cuerpo que no sea JSON o un
  5xx nunca muestran detalles internos. Nunca se registran tokens,
  contraseñas ni firmas (`ApiRequest.toString` solo incluye método y ruta).
  Una respuesta 2xx que no es JSON sale como `UnreadableResponseException`; que
  el JSON tenga la forma esperada lo comprueba el repositorio de cada módulo,
  también con un error controlado. Los reintentos siguen la
  [política de reintentos](#63-reintentos).
- **Pruebas:** [`test/support/fake_api_backend.dart`](test/support/fake_api_backend.dart)
  implementa el contrato en memoria (ver [Backend falso](#131-backend-falso)).
  Solo lo usan las pruebas; la app siempre llama a la API real.

---

## 10. Notificaciones, avisos y mascota

La app avisa por dos canales que comparten la misma idea de "evento":

| Canal | Qué es | Dónde vive |
|---|---|---|
| **Notificaciones del teléfono** | Recordatorios locales programados, cambios de estado de vacaciones y versión nueva | [`core/notifications/`](lib/core/notifications/), [`recordatorios_sync.dart`](lib/features/perfil/presentation/recordatorios_sync.dart), [`app/avisos/`](lib/app/avisos/) |
| **Mascota + bandeja de avisos** | La mascota de KAIS habla con un globo; tocar la cara abre la bandeja | [`features/avisos/`](lib/features/avisos/), [`shared/domain/avisos/`](lib/shared/domain/avisos/), [`shared/presentation/mascota/`](lib/shared/presentation/mascota/), [`app/avisos/`](lib/app/avisos/) |

### 10.1. Notificaciones del teléfono

- **Recordatorios** (Perfil → Recordatorios), programados con
  `flutter_local_notifications` cada semana, de lunes a viernes:
  - *Entrada*: 5 min antes del primer tramo del horario
    (`avisoEntradaAntes`).
  - *Almuerzo*: al inicio de la pausa entre tramos.
  - Se programan con la hora **oficial** (Bolivia, según el servidor) y se
    compensa el desfase del teléfono: `instanteProgramado = instanteObjetivo −
    anticipación − (horaServidor − horaTelefono)`
    ([`momentoSemanal`](lib/core/notifications/programador_recordatorios.dart)
    trabaja en minutos de la semana, por lo que la entrada del lunes 00:03 con
    5 min de anticipación queda el domingo 23:58). Solo se reprograman cuando
    el desfase cambia al menos 1 min (`clockOffsetProvider`), o cambian las
    preferencias, el horario, el permiso de alarmas exactas o la cuenta.
  - Todo pasa por
    [`ProgramadorRecordatorios`](lib/core/notifications/programador_recordatorios.dart),
    que serializa programar y cancelar: no duplica avisos (ids estables) y
    cerrar sesión descarta cualquier programación en curso.
- **Pulsar un recordatorio** de entrada o de almuerzo (los dos piden marcar)
  abre la hoja Marcar sobre Inicio (o sobre el formulario abierto, que conserva
  su borrador); al cerrarla se sigue ahí y, si ya estaba abierta, no se apila
  otra. No hay recordatorio de salida, y los avisos de vacaciones y de
  versión nueva solo abren la app. `LocalNotifications` entrega la carga
  pulsada como texto opaco (`pulsaciones`), sin conocer rutas; la interpreta
  [`notification_navigation.dart`](lib/app/notifications/notification_navigation.dart):

  | Al pulsar… | Qué pasa |
  |---|---|
  | App abierta o en segundo plano, con sesión | Abre Marcar |
  | App cerrada | Conserva el destino mientras se restaura la sesión y lo abre al terminar (también tras «Reintentar» sin red) |
  | KAIS bloqueada | Espera al desbloqueo y entonces abre Marcar, que pide su propia huella o rostro |
  | Sesión vencida, equipo bloqueado o en el login | Se descarta: no se abre al volver a entrar |
  | Recordatorio de otra cuenta | No abre nada de esa cuenta |
  | Cuenta sin empleado vinculado | Se queda donde está, con su aviso |

  La carga ([`CargaRecordatorio`](lib/features/perfil/domain/carga_recordatorio.dart))
  solo lleva el id de la cuenta. Pulsar nunca registra una marca.
  Cada pulsación se atiende una vez: si Android destruye la pantalla y la
  recrea, vuelve a entregar el mismo intent y `MainActivity.onCreate` lo
  neutraliza.
- **Cierre de sesión:** los recordatorios se cancelan al salir y al expirar la
  sesión, también si se descubre al abrir la app. Sin conexión se conservan, y
  también al bloquear KAIS.
  Cada vez que se abre la app con sesión se reprograman todos con los mismos
  ids, así los de una versión anterior reciben su carga.
- **Estado de vacaciones:** al abrir la app o volver a ella se recargan las
  solicitudes y se avisa si alguna cambió de estado (por ejemplo, PENDIENTE →
  APROBADA). **No hay push:** si la app no se abre, este aviso no llega.
- Funcionan con la app cerrada y tras reiniciar el teléfono (receptor de
  arranque del plugin en `AndroidManifest.xml`).

**Ids reservados** ([`ids_notificaciones.dart`](lib/core/notifications/ids_notificaciones.dart)):

| Notificación | Id |
|---|---|
| Entrada | `1000 + día` (1001–1005) |
| Almuerzo | `1100 + día` (1101–1105) |
| Versión nueva | `19000` |
| Solicitud de vacaciones | `20000 + id % 100000` |

Una notificación nueva reserva su id o rango en ese archivo, fuera de los
rangos existentes.

**Permisos de Android**

- `POST_NOTIFICATIONS`: lo declara el plugin; se pide al activar un
  recordatorio.
- En nuestro [`AndroidManifest.xml`](android/app/src/main/AndroidManifest.xml):
  - `SCHEDULE_EXACT_ALARM` ("Alarmas y recordatorios"). Sin él, Android
    entrega con hasta ~1 h de retraso. Al activar entrada o almuerzo la app
    ofrece concederlo, y Perfil muestra un aviso si falta. Al concederlo se
    reprograman solos (`avisosExactosProvider`). Cuándo pedirlo lo decide
    [`RecordatoriosViewModel`](lib/features/perfil/presentation/recordatorios_view_model.dart);
    Perfil solo muestra el diálogo que lo explica.
  - `RECEIVE_BOOT_COMPLETED`: reprogramar tras reiniciar.
  - `REQUEST_INSTALL_PACKAGES`: instalar actualizaciones (ver
    [Actualizaciones](#11-actualizaciones-android)).

**Probar:** activa un recordatorio y revisa `adb shell dumpsys alarm` (busca
`com.kais.man_power_app`). Con permiso exacto aparece `window=0`. En pruebas
automáticas se usa `SilentLocalNotifications` o un fake que implementa
`LocalNotifications`.

### 10.2. Mascota y bandeja de avisos

- **Cómo se comporta:**
  - Flota sobre la pestaña Perfil en Inicio, Vacaciones y Asistencias.
  - Se oculta en Perfil y con el teclado abierto.
  - Cuando hay un aviso nuevo, cambia de expresión y lo dice en un globo
    durante 5 s. Con navegación accesible, el globo se queda hasta cerrarlo.
  - Habla **una vez por visita** y **una vez por evento**. Una visita es abrir
    la app o volver tras 15 min o más en segundo plano. Los avisos
    **críticos** e **importantes** (por ejemplo, una versión nueva) pueden
    hablar aunque ya haya hablado en esa visita.
  - Si la frase no cabe completa, no habla y queda el contador.
  - Tocar el globo abre ese aviso; tocar la cara abre la **bandeja**.
- **Cómo habla:** siempre con el mismo globo
  ([`globo_mascota.dart`](lib/shared/presentation/mascota/globo_mascota.dart)),
  en los avisos, en Perfil y en el tutorial: muy redondeado, con contorno,
  **encima** de ella y con la punta hacia su cara. Sale de la punta al hablar y
  otra vez con cada frase nueva. Dentro va solo lo que dice; los botones van
  fuera, a su lado ([cómo usarlo](#1210-hacer-hablar-a-la-mascota-en-otra-parte)).
- **La cara** sale de [Blobatar](https://blobatar.dev) (MIT, local, sin red).
  Es la misma para cada usuario (`semillaMascota(usuario.id)`) y también
  reemplaza las iniciales en Perfil. Solo
  [`mascota_avatar.dart`](lib/shared/presentation/mascota/mascota_avatar.dart)
  importa Blobatar: cambiar de librería es cambiar ese archivo.
- **Forma:** se dibuja sin fondo, como un cuadrado muy redondeado, igual para
  todos. El color, los ojos y la inclinación cambian según la persona.
- **En Perfil** (`MascotaInteractiva`): respira y parpadea, saluda al entrar
  (`¡Hola, <nombre>!`), cada toque cambia el gesto (guiño, sorprendida,
  feliz, tímida, pensativa) con un rebote, una vibración corta y una frase, y
  una pulsación larga le da cariño.
- **Vuelo a Perfil:** al entrar a Perfil, la mascota viaja en arco desde su
  lugar flotante hasta su lugar en Perfil, y al salir regresa
  ([`vuelo_mascota.dart`](lib/shared/presentation/mascota/vuelo_mascota.dart)).
  Sin animaciones del sistema, cambia de lugar sin viajar.
- **Mascota apagada** («Mostrar mascota» en Perfil): no flota y aparece una
  campana con el contador junto al interruptor de tema.
- **Avisos actuales:**
  - Solicitud aprobada / no aprobada (con la app abierta habla la mascota; si
    no, notificación privada si «Estado de vacaciones» está encendido).
  - «¡Mañana empiezan tus vacaciones!» (o «el lunes» si hoy es viernes a
    domingo y empiezan el lunes).
  - «¡Hay una versión nueva de KAIS!» (ver [Actualizaciones](#11-actualizaciones-android)).

**Contrato** ([`shared/domain/avisos/`](lib/shared/domain/avisos/)):

- `Aviso`:
  - Identidad `fuente:evento:revision`.
  - Prioridad y tono: `NivelAviso` (`critico`, `importante`, `normal`,
    `informativo`) y `TonoAviso` (`exito`, `atencion`, `informacion`,
    `problema`).
  - Textos: `frase` (globo), `titulo` y `resumen` (bandeja).
  - Vigencia (`vence`), `puedeHablar` y `accion`.
- `AccionAviso` es `sealed` (`AbrirSolicitud`, `VerActualizacion`): el
  `switch` de [`ejecutar_accion_aviso.dart`](lib/app/avisos/ejecutar_accion_aviso.dart)
  es exhaustivo.
- Las fuentes hablan en **tonos**; solo la mascota los traduce a expresiones.

**Reglas de dependencias de avisos:**

```
app/avisos/          registra fuentes y acciones (conoce todo)
  │ inyecta (avisosOverrides en bootstrap.dart)
features/avisos/     bandeja + mascota flotante — NO importa app/ ni otras funciones
features/<x>/        producen avisos usando solo el contrato de shared/
shared/              contrato Aviso y MascotaAvatar — no importa features/
```

### 10.3. Persistencia y retención

| Qué | Dónde | Clave | Retención |
|---|---|---|---|
| Estado de cada aviso (hablado, leído, descartado), por cuenta | [`avisos_store.dart`](lib/features/avisos/data/avisos_store.dart) (`schema 1`) | Por cuenta | Lo que no se toca en 90 días se borra |
| Estados conocidos y eventos de vacaciones, por cuenta | [`eventos_vacaciones_store.dart`](lib/features/vacaciones/data/eventos_vacaciones_store.dart) | `vacaciones-registro-v1-<id de cuenta>` (migra una vez la clave anterior `vacaciones-estados-conocidos-<id>`) | 30 días y máximo 20 eventos |
| Acceso con huella o rostro: id de la cuenta e `installationId` | [`local_acceso_biometrico_repository.dart`](lib/features/auth/data/local_acceso_biometrico_repository.dart) | `kais-acceso-biometrico` | Hasta desactivarlo, cerrar sesión o entrar con otra cuenta |
| «Ahora no» al acceso: id de la última cuenta que lo dijo | El mismo | `kais-acceso-biometrico-rechazado` | Hasta que se active o lo rechace otra cuenta |
| Señal «restauración bloqueada» (ver 6.2) | [`session_restore_lock.dart`](lib/core/storage/session_restore_lock.dart) | `kais-restauracion-bloqueada` | Hasta que el token queda borrado o se guarda uno nuevo |
| Versión del tutorial que vio cada cuenta (0 o ausente: ninguna) | [`local_tutorial_repository.dart`](lib/features/tutorial/data/local_tutorial_repository.dart) | `tutorial-visto-<id de cuenta>` | Hasta desinstalar la app o borrar sus datos; cerrar sesión no la borra |

### 10.4. Tutorial

La mascota de cada persona recorre la app y explica cada parte en una frase.
Se ofrece sola una vez por cuenta, también a quien actualiza desde una versión
sin tutorial, y se repite desde Perfil → Asistente → «Ver tutorial».

**Cuándo se ofrece.** Se guarda un número por cuenta y se compara con
`versionTutorial`, que no es la versión de la app:

| Situación | Guardado | ¿Se ofrece? |
|---|---|---|
| Nunca lo vio, o actualizó desde una app sin tutorial | Nada (0) | Sí |
| Tocó «Empezar» o «Ahora no», aunque cierre la app a mitad | 1 | No |
| Cerró la app, o se interrumpió la bienvenida, sin responder | Nada (0) | En la próxima apertura |
| Cerró sesión y volvió a entrar | 1 | No |
| Entra otra cuenta en el mismo celular | El suyo | Según su número |
| El valor está dañado | Cuenta como 0 | Sí |
| No se pudo guardar | Se reintenta al cerrar el tutorial | No en esta apertura |

**En qué momento.** La bienvenida («¿Te muestro la app?») aparece cuando todo
esto se cumple durante `CapaTutorial.calma`; si algo cambia, vuelve a esperar:

- se está en Inicio, con la app en primer plano y desbloqueada;
- ya se respondió o cerró la oferta de entrar con huella o rostro;
- no hay hojas, diálogos ni permisos del sistema encima, y el tema no está
  cambiando.

Si la app se abrió desde un recordatorio, Marcar va primero y la bienvenida
queda para la próxima apertura. Mientras está por ofrecerse, la mascota de
Inicio no dice avisos: los dice al terminar.

**Los pasos** salen de
[`guion_tutorial.dart`](lib/features/tutorial/domain/guion_tutorial.dart), solo
con lo que la persona tiene en su app:

| Paso | Señala (`ObjetivoTutorial`) | Quién lo ve |
|---|---|---|
| Horas y marcas de hoy | `tarjetaHoy` | Con empleado vinculado |
| Marcar | `marcarAsistencia` | Con empleado vinculado |
| Días de vacaciones | `saldoVacaciones` | Con empleado y permiso `ver` |
| Pedir vacaciones | `solicitarVacaciones` | Con empleado y permiso `crear` |
| Mes día por día | `selectorAsistencias` | Con empleado vinculado |
| Preferencias | `preferencias` | Todos |
| Avisos | `mascotaFlotante` o, con la mascota apagada, `campanaAvisos` | Todos |

La lista queda fija al empezar: un cambio de permisos a mitad no la altera.

**Cómo se comporta:**

- En el globo va la frase con un punto por paso (el actual, más largo);
  «Saltar» y «Siguiente» quedan junto a la mascota.
- «Siguiente» abre la pestaña del paso, desplaza la página si hace falta y lleva
  el foco y a la mascota hasta lo señalado. Nada de debajo se puede tocar ni lo
  lee el lector de pantalla.
- Si lo señalado no aparece (sin conexión, sin cuenta de vacaciones), se
  señala su pestaña; si llega después, el foco va hacia él.
- Lo que es muy alto (texto ampliado, celular pequeño o echado) se ilumina solo
  en parte, para que quepa la mascota. Echado, el globo es más ancho.
- **Accesibilidad:** el lector de pantalla solo encuentra el globo y los
  botones, y lee cada frase con su avance («… 2 de 7»); un teclado solo llega a
  los botones. Con las animaciones reducidas, el foco salta en vez de viajar.
- En el último paso la mascota ya está en su lugar: tocarla termina el tutorial
  y abre los avisos.
- Atrás de Android vuelve al paso anterior; en el primero, cierra.
- Mientras guía, la mascota flotante y la de Perfil no se ven, ni se dicen
  avisos.
- Bloqueada, KAIS lo tapa y al desbloquear sigue en el mismo paso. Pulsar un
  recordatorio lo cierra y abre Marcar. Cerrar la sesión lo retira.

**Quién hace qué:**

| Pieza | Responsabilidad |
|---|---|
| [`ObjetivoTutorial`](lib/shared/domain/tutorial/objetivo_tutorial.dart) (`shared/`) | Lo que se puede señalar, sin que el tutorial conozca las pantallas |
| [`TutorialViewModel`](lib/features/tutorial/presentation/tutorial_view_model.dart) | Estado `sealed` (`TutorialInactivo`, `TutorialBienvenida`, `TutorialEnPaso`), acciones y cuándo darlo por visto. Al salir o cambiar de cuenta se retira |
| [`AnclaTutorial`](lib/shared/presentation/tutorial/ancla_tutorial.dart) (`shared/`) | Envuelve un widget y lo registra como un `ObjetivoTutorial`, sin cambiar cómo se ve |
| [`GuiaTutorial`](lib/features/tutorial/presentation/widgets/guia_tutorial.dart) | La mascota con su globo, su gesto y sus botones en cada paso |
| [`FocoTutorial`](lib/features/tutorial/presentation/widgets/foco_tutorial.dart) | Oscurece todo menos lo señalado (`showcaseview`) |
| [`CapaTutorial`](lib/app/tutorial/capa_tutorial.dart) (`app/`) | Decide el momento de ofrecerlo, abre la pestaña de cada paso (`rutaDeObjetivo`), desplaza la página y mide dónde quedó lo señalado |

---

## 11. Actualizaciones (Android)

La app busca versiones nuevas en los **releases públicos de GitHub**
(`devkais/man_power_app`) **al entrar a las pestañas con la sesión iniciada**
y al volver del segundo plano (si pasó más de media hora). Si la consulta
falla, reintenta sola a los 30 s, 2 min y 10 min. Al encontrar una, la
mascota lo dice aunque ya haya hablado en esa visita; con la mascota apagada
llega una notificación al teléfono. También se puede buscar a mano en
Perfil > Versión de la app. En iOS no hay actualizador.

- Lee `https://github.com/devkais/man_power_app/releases/latest/download/version.json`
  (descarga directa: no usa la API de GitHub ni tiene límite de consultas).
- Elige el APK de este teléfono (`Build.SUPPORTED_ABIS`) y compara el
  **build** con el instalado (`versionCode % 1000`, porque con un APK por ABI
  el versionCode es `1000 × ABI + build`). Por eso el build debe ser menor que
  1000.
- Descarga en la caché de la app, verifica el **sha256** y abre el instalador
  de Android (el usuario confirma). Solo acepta URLs `https://` de
  `github.com`.
- La primera vez Android pide «Instalar apps desconocidas» para KAIS.
- Si algo falla, «Descargar desde el navegador» abre la página del release.
- Código: [`features/actualizacion/`](lib/features/actualizacion/) y el canal
  `kais/actualizacion` en `MainActivity.kt` (FileProvider en
  `res/xml/actualizaciones_paths.xml`).

> La 1.0.5 no trae el actualizador: la primera versión que lo trae (1.0.6) se
> instala a mano una vez.

---

## 12. Guías paso a paso

### 12.1. ¿Dónde va este código?

| Necesito… | Va en… |
|---|---|
| Una pantalla | `features/<x>/presentation/<x>_page.dart` |
| Estado y acciones de un flujo | `presentation/<flujo>_view_model.dart` |
| Una consulta derivada o de solo lectura | `Provider` / `FutureProvider` en `presentation/<x>_providers.dart` |
| Una regla de negocio | `features/<x>/domain/` |
| Una llamada a la API | `data/api_<x>_repository.dart` con `ApiClient`, contrato en `domain/` |
| Persistencia local | `data/local_<x>_repository.dart` o `data/<x>_store.dart` (interno) |
| Un widget genérico (serviría en cualquier app) | `core/widgets/` |
| Un widget de negocio compartido | `shared/presentation/`, sin importar `features/` |
| Un widget del módulo | `presentation/widgets/` |
| Coordinar varios módulos | `app/` o un coordinador inyectado (como `fuentes_de_avisos.dart`) |
| Una ruta | `app/router/` (`app_routes`, `app_router` o `app_destinations`) |
| Un aviso | Contrato de `shared/domain/avisos/`, registrado en `app/avisos/fuentes_de_avisos.dart` |
| Una notificación | `core/notifications/`, con id reservado en `ids_notificaciones.dart` |
| Una integración nativa | `core/platform/` o un paquete en `packages/` |
| Una fecha u hora de negocio | `BusinessClock` |
| Una animación de una sola pantalla | Su View · si se reutiliza: `core/widgets/` o `core/theme/` |

### 12.2. Agregar un módulo

1. **Analizar:** ¿pertenece a un módulo existente? ¿Qué datos, acciones y
   permisos necesita? ¿Qué componentes ya existen?
2. **Estructura** según lo que necesite:

   ```text
   features/<modulo>/
   ├── domain/            <entidad>.dart · <modulo>_repository.dart · reglas
   ├── data/              api_<modulo>_repository.dart · <modulo>_store.dart
   └── presentation/
       ├── <modulo>_page.dart
       ├── <modulo>_view_model.dart
       ├── <modulo>_providers.dart     (inyección del repositorio y consultas)
       ├── <accion>_sheet.dart
       └── widgets/
   ```

   Un módulo que solo muestra datos de otros puede empezar con
   `presentation/` (página + ViewModel) y crecer cuando lo necesite.
3. **Model:** entidades inmutables, reglas y contrato del repositorio, con
   pruebas unitarias de los cálculos.
4. **Data:** repositorio con `ApiClient`; agrega sus rutas al backend falso
   ([`fake_api_backend.dart`](test/support/fake_api_backend.dart)).
5. **ViewModel:** estado, acciones, `sesionIdProvider`, carga / error / vacío,
   sin envíos dobles. Pruébalo con `ProviderContainer`.
6. **View:** observa el ViewModel, delega eventos, usa el sistema de diseño y
   cubre los estados visuales, la accesibilidad, Android e iOS.
7. **Integrar:** ruta (sección 12.5 si es pestaña), fuentes de avisos y
   dependencias entre módulos permitidas.
8. **Validar:** `flutter analyze` y `flutter test`; actualiza este README.

### 12.3. Agregar un endpoint

1. Confirma método, ruta, parámetros, cuerpo, respuesta, campos opcionales y
   permisos.
2. Añade el método al contrato en `domain/` y a `Api<X>Repository`.
3. Añade la ruta al backend falso de pruebas.
4. Prueba la respuesta correcta, los errores, un usuario sin permiso y el
   cambio de sesión.
5. Añádelo a la tabla de [API](#9-api-sesión-y-errores).

### 12.4. Agregar un formulario

1. El borrador visual (controladores de texto, foco) en la View.
2. El estado de envío en un ViewModel, con estado `sealed` si el flujo tiene
   varias fases.
3. Reglas (mínimos, máximos, saldos, jornadas) en el dominio, con pruebas.
4. Escrituras como acciones explícitas; si se pierde la respuesta, comprobar
   antes de reenviar (comparando **todos** los campos enviados).
5. Prueba: envío correcto, error del servidor, respuesta perdida, doble toque
   y usuario sin permiso.

Referencia: el formulario de vacaciones (ver el ejemplo real en 4.2) y sus
pruebas
[`borrador_solicitud_test.dart`](test/features/vacaciones/borrador_solicitud_test.dart),
[`solicitud_view_model_test.dart`](test/features/vacaciones/solicitud_view_model_test.dart)
y [`solicitud_form_test.dart`](test/features/vacaciones/solicitud_form_test.dart).

### 12.5. Agregar una pestaña

La barra nativa de iOS ya usa sus 5 posiciones (4 pestañas + "Solicitar").
Antes de agregar una pestaña:

1. ¿Puede ser una ruta secundaria en vez de una pestaña? Normalmente sí.
2. Si debe ser pestaña: revisa el límite del paquete nativo, el orden de
   `appDestinations`, dónde cae "Solicitar" (la mitad), la conversión de
   índices ([`README_KAIS.md`](packages/native_glass_navbar/README_KAIS.md)),
   la posición de la mascota y su vuelo a Perfil, los iconos Material y SF
   Symbols y el cambio de tema con cada pestaña seleccionada.

### 12.6. Agregar un aviso o una notificación

**Aviso:**

1. En el módulo que lo origina, crea un `Provider.autoDispose<List<Aviso>>`
   (por ejemplo en `features/feriados/presentation/feriados_providers.dart`) con un
   `evento` estable para que no se repita.
2. Agrega el provider a `fuentesDeAvisos` en
   [`fuentes_de_avisos.dart`](lib/app/avisos/fuentes_de_avisos.dart).
3. Si necesita un destino nuevo, agrega una clase a `AccionAviso` y su caso en
   `ejecutar_accion_aviso.dart`. El compilador avisa si falta.
4. Define nivel, tono, frase, título, vigencia y si puede hablar.
5. Pruébalo con un fake de la fuente: duplicados, vencidos, cambio de cuenta,
   mascota apagada. No hace falta tocar la mascota ni la bandeja.

**Notificación:** reserva su id en `ids_notificaciones.dart`, prográmala desde
un coordinador (`*_sync.dart` o `app/`) y documenta su permiso si lo necesita.
Si al pulsarla debe abrir algo, ponle una carga con la cuenta y decide el
destino en `app/notifications/`.

### 12.7. Agregar una dependencia externa

Justifica qué resuelve, revisa su licencia y su mantenimiento, comprueba que
no choca con las versiones actuales y documéntala aquí si cambia la forma de
trabajar.

### 12.8. Agregar una capacidad de la plataforma

1. Contrato en `domain/` del módulo (`servicios_<x>.dart`) e implementación en
   su `data/`; si es genérica, en `core/platform/`.
2. Canal propio o plugin justificado ([12.7](#127-agregar-una-dependencia-externa)),
   en Android **y** iOS, con sus permisos declarados.
3. Los fallos llegan como errores tipados; la View no conoce el canal.
4. Un doble en las pruebas; lo que solo se puede comprobar en un teléfono va a
   [Validaciones externas pendientes](#134-validaciones-externas-pendientes).

### 12.9. Cambiar el tutorial

**Agregar un paso:**

1. Si señala algo nuevo, márcalo primero (abajo).
2. Agrega el `PasoTutorial` en su lugar dentro de `guionTutorial`, con **una
   frase corta**. Si depende de un permiso, ponle su condición: no se enseña
   lo que la persona no puede usar.
3. Si la condición es nueva, agrégala como parámetro y pásala desde
   `guionTutorialProvider`. No leas pantallas ni otros módulos: la prueba de
   arquitectura solo permite `auth/public/` y `avisos/`.
4. Actualiza
   [`guion_tutorial_test.dart`](test/features/tutorial/guion_tutorial_test.dart)
   (orden y variantes), la lista `_guion` de
   [`tutorial_app_test.dart`](test/app/tutorial_app_test.dart) y la tabla de
   pasos de [10.4](#104-tutorial).

El total («2 de 7») y los puntos se calculan solos.

**Señalar un elemento nuevo:**

1. Agrega su valor a
   [`ObjetivoTutorial`](lib/shared/domain/tutorial/objetivo_tutorial.dart).
2. El compilador pide dos casos: su pestaña en `rutaDeObjetivo`
   ([`capa_tutorial.dart`](lib/app/tutorial/capa_tutorial.dart)) y el gesto de la
   mascota en `GuiaTutorial.gestoDe`.
3. En su pantalla, envuélvelo con el radio de sus esquinas:

   ```dart
   AnclaTutorial(
     objetivo: ObjetivoTutorial.saldoVacaciones,
     radio: AppRadius.lg,
     child: ...,
   )
   ```

   La pantalla no necesita nada más: ni claves, ni estado, ni conocer el
   tutorial. Puede haber el mismo objetivo en varias pestañas (como la
   campana): se señala el que se ve.
4. Marca algo pequeño y que esté cuando la pantalla ya cargó. Si vive más
   abajo en una lista larga, ponlo en su primera parte: las listas solo
   construyen lo que está cerca de lo visible.

**Llevar el tutorial a una pestaña nueva:** con la pestaña en
`appDestinations` ([12.5](#125-agregar-una-pestaña)) no hay que configurar nada
más: basta con que `rutaDeObjetivo` devuelva su ruta. Su página debe usar
`PageScrollView`, para que se pueda desplazar hasta lo señalado.

**Quitar un paso:** bórralo de `guionTutorial` y, si nadie más lo usa, de
`ObjetivoTutorial`.

**¿Subir `versionTutorial`?**

| Cambio | ¿Se sube? |
|---|---|
| Una función nueva importante que todos deben conocer | Sí: quienes ya lo vieron lo verán otra vez, completo |
| Corregir una frase, reordenar o quitar un paso | No |
| Publicar una versión nueva de la app | No |

**Usarlo desde otra parte:** importa
[`tutorial/public/providers.dart`](lib/features/tutorial/public/providers.dart),
observa `tutorialViewModelProvider` y llama a sus acciones:

```dart
ref.read(tutorialViewModelProvider.notifier).repetir();
```

`TutorialInactivo.porOfrecer` dice si a esta cuenta le falta verlo, y `ofrecer()`
solo hace algo en ese caso. No lo llames desde una pantalla: el momento lo
decide `CapaTutorial`.

**Algo nuevo que debe ir antes del tutorial** (una oferta, un aviso que bloquea):

- Si es una hoja, un diálogo o una ruta, no hay que hacer nada: la bienvenida
  espera a que se cierre.
- Si tarda en decidirse si aparecerá, súmalo a `_ofertasResueltas` en
  [`main_shell.dart`](lib/app/shell/main_shell.dart), como la oferta de huella
  o rostro.
- Si es más urgente que el recorrido, llama antes a `interrumpir()`, como
  [`notification_navigation.dart`](lib/app/notifications/notification_navigation.dart).

**En pruebas** no se ofrece solo. Para probarlo, `appOverrides(...,
tutorialAutomatico: true)` y deja pasar `CapaTutorial.calma`.

**En un celular** aparece solo si esa cuenta no lo ha visto ahí; abrir «Ver
tutorial» también cuenta como visto. No borres los datos de KAIS para volver a
verlo: se perdería la identidad del celular y RRHH tendría que aprobarlo otra
vez. Para repasarlo basta «Ver tutorial».

### 12.10. Hacer hablar a la mascota en otra parte

1. Pon el globo **encima** de la cara con `GloboMascota`. `punta` va de -1
   (esquina izquierda) a 1 (derecha): elige el lado donde está la mascota.

   ```dart
   Column(
     crossAxisAlignment: CrossAxisAlignment.start,
     children: [
       GloboQueHabla(
         frase: frase,
         punta: -1,
         child: GloboMascota(punta: -1, child: Text(frase)),
       ),
       MascotaAvatar(semilla: semillaMascota(usuario.id), animada: true),
     ],
   )
   ```

2. `GloboQueHabla` repite la salida cuando cambia la frase. Si el globo aparece
   y se va, usa un `AnimatedSwitcher` con `GloboMascota.transicion(punta)`, como
   los avisos y Perfil. Los dos respetan el movimiento reducido
   (`Duration.zero` en el `AnimatedSwitcher`).
3. Dentro, solo la frase, corta. Los botones van fuera, junto a la mascota.
4. No cambies colores, contorno ni forma en una pantalla: se cambian en
   `globo_mascota.dart` y valen para toda la app.

Para un aviso no hace falta nada de esto: produce un `Aviso`
([12.6](#126-agregar-un-aviso-o-una-notificación)).

---

## 13. Pruebas y calidad

```powershell
# Análisis estático (no revisa packages/)
flutter analyze

# Todas las pruebas de la app (incluye la de arquitectura)
flutter test

# Solo arquitectura
flutter test test/arquitectura_test.dart

# Paquete local de la barra nativa
flutter test packages/native_glass_navbar/test
```

| Tipo | Qué cubre | Dónde |
|---|---|---|
| Dominio | Cálculos y reglas (días hábiles, saldos, jornadas, versiones) | `test/core/`, `test/features/` |
| Repositorios y stores | Peticiones, JSON, persistencia y migraciones | `test/features/` |
| ViewModels | Estados, acciones, errores, cambio de sesión, respuestas tardías, con `ProviderContainer` y overrides | `test/features/` |
| Widgets | Interacción, formularios, estados visuales | `test/features/`, `test/app_flow_test.dart` |
| Composición en `app/` | Que `app/` conecte lo que `shared/` declara (encabezado, refresco global), notificaciones y escenarios de punta a punta | [`test/app/`](test/app/) |
| Arquitectura | Reglas de dependencias, ciclos entre carpetas, nombres, excepciones y `retry` en las pruebas (ver [niveles](#52-niveles-de-las-reglas)) | [`test/arquitectura_test.dart`](test/arquitectura_test.dart) |
| Rendimiento | Tiempos de cuadro en un dispositivo real | [`integration_test/rendimiento_test.dart`](integration_test/rendimiento_test.dart) |

- Las dependencias se reemplazan con `overrideWith` / `overrideWithValue`; la
  API con el backend falso.
- Todo `ProviderScope` y `ProviderContainer` declara `retry` (ver
  [Reintentos](#63-reintentos)).

### 13.1. Backend falso

No hay servidor de pruebas: el contrato de ManPower se simula en
[`test/support/`](test/support/). Nada de esto entra en la app.

| Pieza | Qué simula |
|---|---|
| [`fake_api_backend.dart`](test/support/fake_api_backend.dart) | Transporte en memoria con los endpoints de los dos contratos. Rechaza campos desconocidos (400) y añade la cabecera `Date` con la hora del servidor falso |
| [`fake_server_clock.dart`](test/support/fake_server_clock.dart) | Reloj **propio** del servidor, independiente de `BusinessClock`: solo avanza cuando la prueba lo pide. Permite probar un teléfono desfasado |
| [`reloj_negocio.dart`](test/support/reloj_negocio.dart) | `RelojDePrueba`: el reloj del **teléfono** (pared y monotónico por separado) para probar suspensiones, cambios manuales de hora y cambios de día; `instalar()` lo conecta a `BusinessClock` y lo restaura al terminar |
| [`fake_equipo.dart`](test/support/fake_equipo.dart) | Celular de pruebas ya aprobado, para las pruebas que solo necesitan una sesión |
| [`fake_auth.dart`](test/support/fake_auth.dart) | Sesiones con tokens distintos, refresh que invalida el token anterior, equipos pendientes, aprobados y bloqueados (un celular aprobado por persona), límite de intentos de login y permisos modificables. En iOS exige `atestacionIntegridad` hasta que ese celular envió una; `aceptaIosSinAtestacion` ensaya un servidor que no la exige y `conoceAtestacion = false` uno que rechaza el campo, como producción |
| [`fake_marcacion.dart`](test/support/fake_marcacion.dart) | Contexto, desafío de un solo uso con vencimiento, geocercas configurables (distancia real y motivos del contrato), firma en base64 (`firmaValida` permite comprobar qué se firmó; la criptografía no se verifica), `MARCA_MUY_SEGUIDA`, aprobación posterior por RRHH (`resolver`), `exigeIntegridad` (sin `tokenIntegridad` queda en revisión; apagado por defecto) y `sembrar()` para preparar historiales largos o estados concretos |
| `vigenciaMarcacionMovil` (en `FakeApiBackend`) | Fecha desde la que las marcas del celular `VALIDA` o `APROBADA` entran en `detalleTramos` con `entradaFuente`/`salidaFuente: 'MOVIL'`; antes solo aparecen en el historial. Las repetidas en 15 minutos cuentan como una. `PENDIENTE` no cuenta hasta `resolver('APROBADA')` y `RECHAZADA` nunca. `dispositivoVinculado: false` simula un empleado sin reloj |
| `interceptarSiguiente(método, ruta, …)` | Corta una petición **antes** o **después** de guardarla, o retiene su respuesta: escrituras inciertas y respuestas tardías |
| [`contrato/`](test/support/contrato/) | Ejemplos JSON de los dos contratos, con datos ficticios. [`contrato_test.dart`](test/support/contrato_test.dart) comprueba que los modelos los leen y que el inventario de endpoints sigue completo |
| [`letra_real.dart`](test/support/letra_real.dart) | No simula nada: carga Roboto para comprobar si algo cabe en la pantalla (la letra de las pruebas es casi el doble de ancha) |

Al agregar un endpoint, se agrega a la vez su ruta aquí, su ejemplo en
`contrato/` y su fila en el inventario de `contrato_test.dart`.

### 13.2. Rendimiento

En un dispositivo real, modo profile, con la sesión ya guardada en el
teléfono. Escribe los tiempos en `build/rendimiento.json`:

```powershell
flutter drive --profile --no-dds --keep-app-running --driver=test_driver/rendimiento_driver.dart --target=integration_test/rendimiento_test.dart --dart-define-from-file=.env -d ID_DEL_DISPOSITIVO
```

Si la cuenta no ha visto el tutorial, la prueba responde «Ahora no» y queda
visto en ese teléfono.

### 13.3. Escenarios del contrato y regresión

Rutas relativas a `test/`. La hoja no deja enviar una marca lejos de la
sucursal; el rechazo del escenario 6 se prueba cambiando la geocerca entre la
consulta y el envío. Las reglas del propio backend falso están en
`support/fake_marcacion_test.dart`.

| Nº | Escenario → resultado | Prueba |
|---:|---|---|
| 1 | Primer login de un celular nuevo → equipo pendiente | `features/auth/login_movil_test.dart` |
| 2 | Login tras la aprobación → sesión iniciada | `features/auth/login_pantallas_test.dart` |
| 3 | Marca correcta → `VALIDA` | `features/marcacion_movil/presentation/marcacion_flujo_test.dart` |
| 4 | El servidor exige integridad → `PENDIENTE` | `app/escenarios_marcacion_test.dart` |
| 5 | Precisión insuficiente → `PENDIENTE` | `app/escenarios_marcacion_test.dart` |
| 6 | Fuera del radio → `RECHAZADA` | `app/escenarios_marcacion_test.dart` |
| 7 | Ubicación simulada → `RECHAZADA` | `app/escenarios_marcacion_test.dart` |
| 8 | Integridad fallida → `RECHAZADA` (la app ya no envía el token: solo el backend falso) | `support/fake_marcacion_test.dart` |
| 9 | Teléfono adelantado diez minutos → revisión por desfase | `app/escenarios_marcacion_test.dart` |
| 10 | Dos marcas seguidas → `429 MARCA_MUY_SEGUIDA` | `app/escenarios_marcacion_test.dart` |
| 11 | Desafío vencido → otro desafío y un reintento | `features/marcacion_movil/registrar_marcacion_test.dart` |
| 12 | Teléfono en español → punto decimal | `features/marcacion_movil/serializacion_test.dart` |
| 13 | Equipo bloqueado durante la sesión → se cierra | `features/auth/login_pantallas_test.dart` |
| 14 | Marcación deshabilitada → botón desactivado | `features/marcacion_movil/presentation/marcar_asistencia_sheet_test.dart` |
| 15 | Segundo empleado en el mismo celular → pendiente | `features/auth/login_movil_test.dart` |
| 16 | Marca aprobada por RRHH → historial y jornada | `features/asistencias/asistencias_mixtas_test.dart` |
| 17 | Salir y volver a entrar → misma identidad | `features/auth/login_movil_test.dart` |

| Concurrencia | Prueba |
|---|---|
| Doble pulsación · cerrar la hoja durante el envío | `features/marcacion_movil/presentation/marcacion_view_model_test.dart` |
| Cerrar la app durante el envío (no se repite) | `app/escenarios_marcacion_test.dart` |
| Otro usuario mientras se obtiene la ubicación o se firma | `features/marcacion_movil/presentation/marcacion_view_model_test.dart`, `features/marcacion_movil/registrar_marcacion_test.dart` |
| Una noche suspendida con Marcar abierta | `app/escenarios_marcacion_test.dart` |
| Renovación durante una marcación | `app/escenarios_marcacion_test.dart` |
| Dos renovaciones a la vez · salir durante una renovación | `features/auth/sesion_logica_test.dart`, `features/auth/login_movil_test.dart` |
| Login nuevo mientras se borra el token · respuesta tardía de otra sesión | `features/auth/sesion_logica_test.dart`, `core/network/api_client_test.dart` |
| Borrado del token fallido → la sesión no se restaura al reabrir | `features/auth/login_movil_test.dart` |
| Cambio de día y comprobación | `features/marcacion_movil/comprobar_marcacion_test.dart` |
| Permisos retirados con un formulario abierto | `features/auth/login_pantallas_test.dart` |
| Cuenta sin empleado vinculado: un solo aviso, sin acciones ni reintentos | `app/sin_empleado_test.dart` |

| Acceso con huella o rostro | Prueba |
|---|---|
| Activar, cancelar, desactivar, oferta única, 15 minutos, bloqueo manual, otra cuenta, borrado pendiente · cierre a medias · reinstalar, otra instalación o preferencia dañada · fallo técnico del sensor | `features/auth/acceso_biometrico_test.dart` |
| Abrir desde cero, sin red, borrador conservado, contenido tapado, salir, «Usar contraseña» y su aviso, cerrar la oferta | `app/acceso_biometrico_app_test.dart` |
| Recordatorio y GPS con la app bloqueada · marca autorizada antes de bloquear (respuesta, firma, sin posición) · sesión vencida bloqueada con Marcar abierta | `app/acceso_biometrico_app_test.dart` |
| Qué cuenta como cambios sin guardar | `features/vacaciones/solicitud_form_test.dart` |
| Posición o verificación que caduca mientras se prepara la marca | `features/marcacion_movil/registrar_marcacion_test.dart` |
| Salir de la app durante el cambio de tema | `core/theme/theme_transition_test.dart` |

| Tutorial | Prueba |
|---|---|
| Cuándo se ofrece, se guarda, se reintenta y se retira | `features/tutorial/tutorial_view_model_test.dart` |
| Recorrido completo, toques bloqueados, atrás, variantes, sin datos, recordatorio, giro, texto ampliado y barra nativa | `app/tutorial_app_test.dart` |
| Forma y punta del globo, y que cada frase nueva vuelve a salir de la mascota | `shared/globo_mascota_test.dart` |
| Celular echado y tableta, globo encima de la mascota, tamaño de los botones, contraste en claro y oscuro, lector de pantalla y teclado | `app/tutorial_app_test.dart` |
| Se ofrece solo: la primera vez, en Inicio, sin hojas, en primer plano, sin cambio de tema, no desde un recordatorio | `app/tutorial_app_test.dart` |
| Se ofrece después de decidir sobre la huella o el rostro, y nunca bloqueada · bloqueo a mitad del recorrido | `app/acceso_biometrico_app_test.dart` |

| Vacaciones | Prueba |
|---|---|
| Cuenta inexistente · saldo cero · saldo negativo | `features/vacaciones/regresion_vacaciones_test.dart` |
| Carga fallida: el error se ve y se puede reintentar | `features/vacaciones/regresion_vacaciones_test.dart` |
| Medios días | `features/vacaciones/borrador_solicitud_test.dart` |
| Fechas discontinuas · editar solo el motivo · perder la respuesta · crear sin permiso de ver | `features/vacaciones/solicitud_form_test.dart` |
| Editar quitando el motivo · anular pendiente y aprobada · reprogramación vinculada | `features/vacaciones/regresion_vacaciones_test.dart` |
| Respuesta perdida, ilegible o de otra solicitud al crear, editar, reprogramar y anular · reenviar sin conocer el resultado | `features/vacaciones/escrituras_inciertas_test.dart` |
| Cruce de medianoche | `features/vacaciones/medianoche_test.dart` |
| Renovación con el formulario abierto | `features/auth/login_pantallas_test.dart` |

| Recursos, navegación y accesibilidad | Prueba |
|---|---|
| Entrar y salir de Marcar; el GPS y sus temporizadores se apagan | `features/marcacion_movil/presentation/marcacion_view_model_test.dart`, `…/marcar_asistencia_sheet_test.dart` |
| En reposo: sin consultas repetidas ni cambios globales por segundo | `app/escenarios_marcacion_test.dart` |
| Jornada de Inicio: cuenta por minuto y consulta una vez cada dato | `features/asistencias/marca_fila_test.dart`, `features/asistencias/asistencias_mixtas_test.dart` |
| Jornada vigente al cambiar el día · actualizar Asistencias al volver a la pestaña | `features/asistencias/jornada_vigente_test.dart`, `features/asistencias/al_volver_test.dart` |
| Espera pedida por el servidor (429) y datos parciales | `features/asistencias/frescura_test.dart` |
| Abrir Marcar desde un recordatorio | `app/notificaciones_navegacion_test.dart` |
| Celular pendiente: el logo viaja líquido al lugar de Inicio y vuelve; movimiento reducido | `features/auth/login_pantallas_test.dart` |
| Pestañas en claro y oscuro, texto ampliado y nombres para el lector de pantalla | `app/regresion_navegacion_test.dart` |

La fluidez y el consumo real del reloj y del GPS solo se miden en un teléfono
(ver [Rendimiento](#132-rendimiento)).

### 13.4. Validaciones externas pendientes

Lista única de lo que las pruebas automáticas no pueden confirmar.

| Pendiente | Quién |
|---|---|
| Que `POST /movil/marcaciones` acepte `verificacionBiometrica: LOCAL`, también con el contexto en `NINGUNA`, y qué decía `fieldErrors` en el 400 del iPhone (23/12/2026) | ManPower |
| Si una marca sin `tokenIntegridad` queda `VALIDA` o `PENDIENTE` | ManPower |
| Solo si se retoma la integridad de las marcas: número de proyecto de Google Cloud (Play Console + Play Integrity API) → `GOOGLE_CLOUD_PROJECT_NUMBER` | Quien administra Google Play |
| App ID de Android/iOS que ManPower validará (`com.kais.man_power_app` / `com.kais.manPowerApp`) | ManPower |
| Team ID de Apple y entitlement `com.apple.developer.devicecheck.appattest-environment` (`development` / `production`) en el perfil y en `Runner.entitlements`; **no se agregó** para no romper la firma de Codemagic | Quien administra la cuenta de Apple |
| Que el login de producción admita `atestacionIntegridad` (hoy la rechaza con 400; sin ella la validación pasa). | ManPower |
| Aceptación real de la firma y de la atestación de App Attest por ManPower | ManPower (servidor de pruebas) |
| Apple recomienda una llave de App Attest por cuenta y desafío del servidor; el contrato pide una por instalación (celulares compartidos) | ManPower |
| Cómo registrar una llave nueva de App Attest en un celular ya validado (llave perdida sin reinstalar) | ManPower |
| Compilar y probar los `.swift` en un iPhone real (Secure Enclave y App Attest no existen en el simulador) | Mac / Codemagic |
| Aprobación efectiva de un celular por RRHH | ManPower |
| Configuración real de las geocercas y fecha de vigencia de las marcas móviles | ManPower / RRHH |
| Ubicación, huella o rostro y firma en teléfonos reales | Quien pruebe en dispositivo |
| Acceso con huella o rostro en Android y iPhone: diálogo al abrir, permiso de Face ID negado y sensor bloqueado | Quien pruebe en dispositivo |
| Vista tapada en el selector de apps (Android 13+, Android anterior e iPhone), capturas de pantalla permitidas y que la cubierta de iOS se retire siempre al volver | Quien pruebe en dispositivo |
| La identidad del celular sobrevive a actualizar la app (y en iOS, qué pasa al reinstalar) | Quien pruebe en dispositivo |
| Pulsar un recordatorio con la app abierta, en segundo plano y cerrada, en Android e iOS | Quien pruebe en dispositivo (iOS: Mac / Codemagic) |
| Fluidez, batería y consumo del GPS (`flutter drive`, 13.2) | Quien pruebe en dispositivo |
| Tutorial: que aparezca solo tras actualizar desde 1.0.8, fluidez del recorrido, TalkBack y VoiceOver en un celular real y, en iOS 26, que oscurezca la barra nativa y señale bien el "+" | Quien pruebe en dispositivo (iOS: Mac / Codemagic) |

---

## 14. Compilación y distribución

### 14.1. Android

1. Sube la versión en `pubspec.yaml` (por ejemplo `1.0.10+11`). El build
   siempre debe crecer y ser menor que 1000. Perfil la muestra leyendo `version`.
   El publicador que muestra Perfil es la constante `AppInfo.publisher`
   ([`app_info.dart`](lib/core/config/app_info.dart)); `publish_to` debe
   seguir en `'none'` porque la app usa un paquete local (`path:`).
2. Prepara los archivos: compila el APK **arm64-v8a** firmado con la clave de
   KAIS, calcula el sha256 y escribe `version.json`. **No sube nada:**

   ```powershell
   .\tool\preparar_release.ps1 -Notas "Mascota asistente;Avisos de vacaciones"
   ```

3. En GitHub, crea el release con la etiqueta `v<versión>` y sube
   `app-arm64-v8a-release.apk` y `version.json` de `build\release\v<versión>\`.
   Publícalo como *Latest*.

Solo se publica arm64-v8a (casi todos los equipos actuales). Un teléfono de
32 bits no recibe el aviso y sigue con su versión.

`version.json`:

```json
{
  "schema": 1,
  "versionName": "1.0.6",
  "build": 7,
  "notas": ["Mascota asistente", "Avisos de vacaciones"],
  "apks": {
    "arm64-v8a": {
      "url": "https://github.com/devkais/man_power_app/releases/download/v1.0.6/app-arm64-v8a-release.apk",
      "sha256": "…",
      "bytes": 20856309
    }
  }
}
```

### 14.2. iOS (Codemagic)

[`codemagic.yaml`](codemagic.yaml) tiene el flujo `ios-sin-firma`:

1. `flutter pub get`.
2. **Controles de calidad:** `flutter analyze`, `flutter test` (incluye la
   prueba de arquitectura) y `flutter test packages/native_glass_navbar/test`.
   Si alguno falla, el flujo se detiene y no se genera el IPA. `flutter
   analyze` falla con cualquier aviso, también los de tipo *info*.
3. Compila iOS en release **sin firma** con `API_BASE_URL` (definida en el
   grupo `app_env` de Codemagic, no en el repositorio).
4. Empaqueta `app.ipa` para instalarlo con Sideloadly.

Antes de subir un cambio, corre los mismos controles en tu equipo (ver
[Pruebas y calidad](#13-pruebas-y-calidad)) para no gastar una compilación.

La pantalla de arranque nativa de iOS se explica en
[su README](ios/Runner/Assets.xcassets/LaunchImage.imageset/README.md).

---

## 15. Cuándo actualizar cada README

| Cambio | Revisar |
|---|---|
| Módulo nuevo, patrón nuevo o regla nueva | Este README (secciones 3–6 y 12) |
| Un módulo crea su `public/` o cambia lo que expone de forma importante | Este README (secciones 3.4 y 5.1) |
| Endpoint, permiso o manejo de errores | Este README (sección 9) |
| Variable de entorno, dependencia relevante | Este README (secciones 2 y 6.6) |
| Aviso, notificación o id nuevo | Este README (sección 10) |
| Pasos del tutorial, cuándo se ofrece o `versionTutorial` | Este README (secciones 10.4 y 12.9) |
| Canal nativo o permiso nuevo | Este README (secciones 8.3 y 12.8) |
| Biometría, bloqueo o cierre de sesión | Este README (secciones 5.5, 6.2, 6.8 y 6.9) |
| Escenario nuevo del contrato o validación externa resuelta | Este README (secciones 13.3 y 13.4) |
| Pruebas, compilación o publicación | Este README (secciones 13 y 14) |
| Se corrige algo de la deuda o un problema conocido | Este README (sección 5.3) |
| Cambio en el Swift de la barra o en la conversión de índices | [`README_KAIS.md`](packages/native_glass_navbar/README_KAIS.md) |
| Cambio importante de navegación o de pestañas | Este README (sección 8) y `README_KAIS.md` |
| Actualizar el paquete original | Los dos README del paquete |
| Cambio de la pantalla de arranque de iOS o de lo que se ve antes de entrar | [README de LaunchImage](ios/Runner/Assets.xcassets/LaunchImage.imageset/README.md) |
| Corrección interna o ajuste visual menor | Normalmente ninguno |

No escribas en los README cifras que cambian solas (cantidad de archivos,
de pruebas o de imports).

## 16. Documentación relacionada

- [`packages/native_glass_navbar/README_KAIS.md`](packages/native_glass_navbar/README_KAIS.md):
  integración y mantenimiento de la barra nativa de iOS.
- [`packages/native_glass_navbar/README.md`](packages/native_glass_navbar/README.md):
  documentación original del paquete (en inglés).
- [`ios/Runner/Assets.xcassets/LaunchImage.imageset/README.md`](ios/Runner/Assets.xcassets/LaunchImage.imageset/README.md):
  pantalla de arranque de iOS.
- [Guía de arquitectura de Flutter](https://docs.flutter.dev/app-architecture/guide)
  y [recomendaciones](https://docs.flutter.dev/app-architecture/recommendations).
- [Riverpod: reintentos](https://riverpod.dev/docs/concepts2/retry).
