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
- Un módulo nunca importa el `data/` ni las páginas de otro módulo.
- Fechas de negocio con `BusinessClock`; peticiones con `ApiClient`; datos
  privados atados a `sesionIdProvider`.
- Colores, tipografía, espaciados y componentes salen del sistema de diseño.

**Las excepciones históricas no son precedente.** Hay código anterior que
todavía no cumple estas reglas (ver [Deuda conocida](#53-deuda-conocida)) y se
migrará poco a poco. Toda funcionalidad nueva cumple las reglas.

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
| `auth` | Login, restaurar la sesión (`/auth/me`) y salir |
| `inicio` | Resumen: jornada de hoy, vacaciones y asistencias recientes |
| `asistencias` | Resumen del mes, jornadas por tramos y marcaciones |
| `vacaciones` | Saldo, solicitudes, detalle, solicitar, editar, reprogramar y anular |
| `perfil` | Datos del empleado, apariencia, recordatorios, mascota y cuenta |
| `avisos` | Bandeja de avisos y mascota flotante |
| `actualizacion` | Busca, descarga e instala versiones nuevas (solo Android) |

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
iniciar sesión.

**Avisos simulados** (solo para prototipar la mascota y la bandeja):

```powershell
flutter run --dart-define-from-file=.env --dart-define=AVISOS_DEMO=true
```

Sin esa bandera no se muestra ningún aviso simulado.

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
├── android/                 Proyecto nativo Android (MainActivity: canal del actualizador y márgenes de las barras)
├── ios/                     Proyecto nativo iOS (AppDelegate: canal de apariencia)
├── assets/images/           Logos de KAIS (claro y oscuro)
├── lib/
│   ├── main.dart            Arranque: preferencias, AppInfo y ProviderScope
│   ├── app/                 Composición de la app
│   │   ├── app.dart         MaterialApp, temas, idioma, escala de texto
│   │   ├── bootstrap.dart   Overrides de arranque (preferencias, .env, avisos)
│   │   ├── avisos/          Registro de fuentes de avisos y sus acciones
│   │   ├── router/          Rutas, pestañas (app_destinations) y guardas de sesión
│   │   └── shell/           Barra inferior (Flutter o Liquid Glass), "Solicitar" y mascota
│   ├── core/                Infraestructura genérica (inglés)
│   │   ├── config/          AppConfig (.env) y AppInfo (versión y publicador)
│   │   ├── errors/          AppException
│   │   ├── extensions/      context.colors, context.text, context.kais…
│   │   ├── network/         ApiClient, transporte HTTP, errores y reintentos, sesión
│   │   ├── notifications/   Notificaciones locales e ids reservados
│   │   ├── platform/        Integraciones nativas (apariencia en iOS)
│   │   ├── storage/         Preferencias y token (almacenamiento seguro)
│   │   ├── theme/           Tema, tipografía, colores KAIS
│   │   │   ├── tokens/      Paleta, espaciado, radios y animación
│   │   │   └── transition/  Transición líquida de tema
│   │   ├── utils/           BusinessClock, días hábiles, formatos, JSON
│   │   └── widgets/         Componentes del sistema de diseño
│   ├── shared/              Compartido entre módulos
│   │   ├── domain/          Contrato de avisos y tonos de estado
│   │   └── presentation/    Encabezado, AsyncValueView, estilos de estado, mascota
│   └── features/            Módulos de negocio (español)
│       ├── actualizacion/
│       ├── asistencias/
│       ├── auth/
│       ├── avisos/
│       ├── inicio/
│       ├── perfil/
│       └── vacaciones/
├── packages/
│   └── native_glass_navbar/ Copia local modificada de la barra nativa de iOS
├── test/                    Pruebas (app/, core/, features/, support/ con el backend falso)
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
| `asistencias` | ✅ | ✅ | ✅ | API pública en [`public/`](lib/features/asistencias/public/) |
| `vacaciones` | ✅ | ✅ | ✅ | API pública en [`public/`](lib/features/vacaciones/public/) |
| `perfil` | ✅ | ✅ | ✅ | Preferencias locales |
| `actualizacion` | ✅ | ✅ | ✅ | Contratos `PlataformaActualizacion` y `ReleasesRepository` en `domain/`; implementaciones `CanalActualizacion` y `GithubReleasesRepository` en `data/` |
| `avisos` | compartido | ✅ | ✅ | Su contrato vive en [`shared/domain/avisos/`](lib/shared/domain/avisos/) para que cualquier módulo produzca avisos sin depender de él |
| `inicio` | — | — | ✅ | Arma su resumen con datos de otros módulos ([`JornadaHoyViewModel`](lib/features/inicio/presentation/jornada_hoy_view_model.dart) combina los de la jornada de hoy; las reglas están en `asistencias/domain/jornada_en_vivo.dart` y se usan desde `asistencias/public/`); si algún día tiene un endpoint propio, tendrá `domain/` y `data/` |

### 3.5. Arranque

```text
main.dart ──► SharedPreferences + AppInfo ──► ProviderScope(overrides, retry)
    │
    ▼
SplashPage (restaura la sesión con /auth/me)
    │
    ├── sin sesión ──► LoginPage
    └── con sesión ──► MainShell (pestañas) ──► Inicio
```

- [`main.dart`](lib/main.dart) crea el `ProviderScope` raíz con
  `appOverrides(...)` ([`bootstrap.dart`](lib/app/bootstrap.dart)) y la
  política de reintentos `reintentoLectura`.
- [`app_router.dart`](lib/app/router/app_router.dart) redirige según la
  sesión: mientras se restaura se queda en el splash; sin sesión, al login.
- [`MainShell`](lib/app/shell/main_shell.dart) activa los coordinadores de
  la sesión (recordatorios, avisos de vacaciones y de actualización), busca
  una versión nueva y recarga los datos al volver del segundo plano.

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
responsabilidad propia (por ejemplo, la lista de vacaciones y el formulario
de solicitud). No se crea un ViewModel por widget ni uno vacío que solo
reenvía un provider.

**Ejemplo real:** el formulario de solicitud de vacaciones.

| Pieza | Archivo | Qué hace |
|---|---|---|
| Reglas | [`borrador_solicitud.dart`](lib/features/vacaciones/domain/borrador_solicitud.dart) | Fechas, días hábiles, jornada, saldo proyectado y cómo reconocer una escritura incierta en el historial |
| ViewModel | [`solicitud_vacaciones_view_model.dart`](lib/features/vacaciones/presentation/solicitud_vacaciones_view_model.dart) | Borrador, envío con estado `sealed` (`SinEnviar`, `Enviando`, `EnvioRechazado`, `PorConfirmar`, `Confirmada`), envíos dobles, comprobación del historial y bloqueos |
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
  varias reglas o repositorios.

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

Ejemplos: [`recordatorios_sync.dart`](lib/features/perfil/presentation/recordatorios_sync.dart),
[`anunciar_vacaciones.dart`](lib/app/avisos/anunciar_vacaciones.dart),
[`anunciar_actualizacion.dart`](lib/app/avisos/anunciar_actualizacion.dart),
[`fuentes_de_avisos.dart`](lib/app/avisos/fuentes_de_avisos.dart).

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

Hoy lo tienen [`asistencias`](lib/features/asistencias/public/) y
[`vacaciones`](lib/features/vacaciones/public/). Cuando un módulo tiene
`public/`, los demás módulos y `app/` lo usan **solo desde ahí**; la
excepción es `app/router/`, que arma las páginas. Para usar algo que no está
expuesto, se agrega a su `show`: así queda a la vista qué depende de qué.
Los demás módulos (`auth`, `perfil`, `actualizacion`…) se importan
directamente hasta que necesiten su propio `public/`.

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
| `shared/domain/avisos/` y `shared/presentation/mascota/` no importan `features/` ni `app/` | 🧪 |
| Solo `mascota_avatar.dart` importa Blobatar | 🧪 |
| Una View no importa `data/` | 🧪 |
| Una View no usa servicios de infraestructura por medio de providers | 👁 |
| Un ViewModel no importa Views ni usa `BuildContext`, `WidgetRef` o `Navigator` | 🧪 |
| `domain/` no importa `data/`, `presentation/`, Riverpod ni Material | 🧪 |
| `data/` no importa `presentation/` | 🧪 |
| `core/` no importa capas superiores; `shared/` no importa `features/` ni `app/`; `features/` no importa `app/` | 🧪 |
| Un módulo no importa el `data/` ni las páginas de otro | 🧪 |
| Si un módulo tiene `public/`, los demás módulos y `app/` (salvo el router) lo usan solo desde ahí | 🧪 |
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
`sealed` en [`AccionAviso`](lib/shared/domain/avisos/accion_aviso.dart) y en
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
| HTTP 429 | 1, solo si `Retry-After` es de 30 s o menos |
| HTTP 401 y demás errores | Ninguno |

- El contenedor raíz mantiene una política explícita; los contenedores hijos
  la heredan.
- Los contenedores independientes definen su propia política. En `test/`,
  todo `ProviderScope` y `ProviderContainer` declara `retry`
  (`reintentoLectura`, o `(_, _) => null` si la prueba no trata de
  reintentos); la prueba de arquitectura lo comprueba.
- **Las escrituras** (crear, editar, anular) son acciones explícitas del
  ViewModel: no se ponen dentro de un provider que se recalcule y no se
  reintentan solas. Si se pierde la respuesta, el ViewModel comprueba el
  resultado antes de permitir un reenvío.

### 6.4. Formularios

- Mantener el borrador mientras la operación está pendiente y ante errores
  recuperables.
- Evitar envíos dobles.
- Validaciones visuales en la View; reglas de negocio en el dominio.
- Distinguir una operación **rechazada** (error del servidor) de una de
  **resultado desconocido** (se perdió la respuesta).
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
| Instante ISO de la API | `BusinessClock.fromInstant()` |
| Fecha `AAAA-MM-DD` de la API | `BusinessClock.parseDate()` · `BusinessClock.formatDate()` |
| Hora `HH:mm` de la API | `BusinessClock.parseTime()` → [`ClockTime`](lib/core/utils/clock_time.dart) (no `TimeOfDay`: es de Material) |
| Quitar la hora o comparar días | [`Dates.dateOnly()`](lib/core/utils/dates.dart) · `Dates.isSameDay()` (no `DateUtils`) |
| Cambio de día con la app abierta | `businessDayProvider` |
| Días hábiles | [`dias_habiles.dart`](lib/core/utils/dias_habiles.dart) |
| Mostrar fechas y duraciones | `Fmt` |

`DateTime.now()` solo para tiempos técnicos (retención, pausas, caché), nunca
para decidir algo de negocio.

### 6.6. Dependencias externas

Una dependencia nueva se justifica (qué resuelve que el proyecto no tenga) y
se documenta aquí si afecta la arquitectura. No se introducen BLoC, GetIt,
otro router ni generación de código sin una decisión explícita.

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
| Listas agrupadas y filas | `GroupedList`, `GroupedRow`, `GroupedTile`, `GroupedTextField` |
| Hoja modal | `showAppBottomSheet`, `BottomSheetLayout` |
| Confirmación | `showConfirmDialog` |
| Selector de fecha | `showAdaptiveDatePicker` (rueda en iOS, calendario en Android) |
| Carga, error y reintento | `AsyncValueView`, `ErrorMessage` |
| Superficie de vidrio y página | `GlassSurface`, `PageScaffold`, `PageScrollView` |
| Encabezados y textos | `SectionHeader`, `CaptionText`, `StatValue` |
| Otros | `SegmentedControl`, `StatusLabel`, `FeedbackBanner`, `InfoChipGrid`, `AppToggle`, `TapScale`, `ThemeToggle`, `AppLogo` |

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

**Toda pantalla nueva contempla:** tema claro y oscuro, pantallas pequeñas y
grandes, texto ampliado, lector de pantalla, reducir movimiento, estados de
carga, vacío y error, y el comportamiento de Android e iOS.

---

## 8. Navegación y plataformas

### 8.1. Rutas

- Rutas en [`app_routes.dart`](lib/app/router/app_routes.dart): `/`
  (splash), `/login`, `/inicio`, `/vacaciones`, `/asistencias`, `/perfil`.
- Pestañas en [`app_destinations.dart`](lib/app/router/app_destinations.dart):
  el router (`StatefulShellRoute.indexedStack`) y la barra se generan a partir
  de esa lista. Cada pestaña define su icono Material y su SF Symbol.
- Los módulos no conocen las rutas: si una página navega a otra pestaña,
  recibe la acción por constructor desde `app_destinations.dart` (por
  ejemplo `InicioPage(verAsistencias: …)`).
- Guardas de sesión en [`app_router.dart`](lib/app/router/app_router.dart).

### 8.2. Barra inferior

| Plataforma | Barra |
|---|---|
| Android | Barra propia de Flutter |
| iOS anterior a 26 | Barra propia de Flutter |
| iOS 26 o superior | Barra nativa Liquid Glass ([`packages/native_glass_navbar`](packages/native_glass_navbar/README_KAIS.md)) |

- **"Solicitar"** (el botón central) no es una pestaña: abre la hoja de
  solicitud de vacaciones. Se inserta en la mitad de las pestañas.
- En la barra nativa, "Solicitar" ocupa una posición. Con las 4 pestañas
  actuales, la barra nativa ya usa sus **5 posiciones**, el máximo del
  paquete. Ver [Agregar una pestaña](#125-agregar-una-pestaña).
- La mascota flota sobre la última pestaña (Perfil), alineada al borde
  derecho.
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
| `kais/actualizacion` | Android | versionCode, ABIs, permiso e instalación del APK, abrir el navegador (`MainActivity.kt`) |
| `MainActivity.onWindowFocusChanged` | Android | Vuelve a pedir los márgenes de las barras del sistema al recuperar el foco (ver 8.2) |
| Plugin `native_glass_navbar` | iOS | Barra Liquid Glass |

---

## 9. API, sesión y errores

| Endpoint | Uso en la app |
|---|---|
| `POST /auth/login` · `GET /auth/me` · `POST /auth/logout` | Login, restaurar sesión y salir |
| `GET /mis-asistencias` | Inicio (últimos 14 días) y Asistencias (mes elegido: el actual y los 11 anteriores) |
| `GET /mis-asistencias/marcaciones` | Marcaciones de hoy y pestaña "Marcaciones" (paginada) |
| `GET /vacaciones/mi-cuenta` | Saldo, periodos y movimientos |
| `GET /vacaciones/mis-solicitudes` | Lista y detalle de solicitudes |
| `POST /vacaciones/solicitudes` | Solicitar |
| `PATCH /vacaciones/mis-solicitudes/:id` | Editar una pendiente |
| `POST …/:id/anular` · `POST …/:id/reprogramar` | Anular / reprogramar |

- **Cliente:** todas las peticiones pasan por
  [`ApiClient`](lib/core/network/api_client.dart), que añade el token Bearer y
  convierte las respuestas de error en `ApiException`.
- **Sesión:** el `accessToken` se guarda en Keychain/Keystore
  (`flutter_secure_storage`). Al abrir la app se valida con `/auth/me`.
- **401:** cierra la sesión **solo si el token usado sigue siendo el vigente**
  ([`network_providers.dart`](lib/core/network/network_providers.dart)); un
  401 tardío de una sesión anterior no afecta a la nueva.
- **Aislamiento por cuenta:** cada inicio de sesión tiene un número
  (`sesionIdProvider`). Los datos privados lo observan, así que al entrar otra
  sesión se descartan su caché y sus respuestas pendientes. Lo que se guarda
  en el teléfono va con el id de la cuenta en la clave.
- **Permisos de vacaciones** (`PermisoVacaciones`):
  `vacaciones.personales.ver`, `.crear`, `.editar`, `.anular` y `.programar`.
  Sin `ver`, no se carga el historial (se puede tener permiso para solicitar
  sin poder consultar). Los botones de solicitar, editar, reprogramar y anular
  solo aparecen con su permiso y si la vacación no ha iniciado. El servidor
  tiene la última palabra.
- **Errores:** los mensajes de la API (`message`, `fieldErrors`) se muestran
  tal cual; 429 y 5xx tienen mensajes propios. Los reintentos siguen la
  [política de reintentos](#63-reintentos). Un error de red nunca se muestra
  como lista vacía o saldo cero.
- **Zona horaria:** todo se muestra en `America/La_Paz` (`BusinessClock`).
- **Pruebas:** [`test/support/fake_api_backend.dart`](test/support/fake_api_backend.dart)
  implementa el mismo contrato en memoria. Solo lo usan las pruebas; la app
  siempre llama a la API real.

---

## 10. Notificaciones, avisos y mascota

La app avisa por dos canales que comparten la misma idea de "evento":

| Canal | Qué es | Dónde vive |
|---|---|---|
| **Notificaciones del teléfono** | Recordatorios locales programados, cambios de estado de vacaciones y versión nueva | [`core/notifications/`](lib/core/notifications/), [`recordatorios_sync.dart`](lib/features/perfil/presentation/recordatorios_sync.dart), [`app/avisos/`](lib/app/avisos/) |
| **Mascota + bandeja de avisos** | La mascota de KAIS habla con una nube; tocar la cara abre la bandeja | [`features/avisos/`](lib/features/avisos/), [`shared/domain/avisos/`](lib/shared/domain/avisos/), [`shared/presentation/mascota/`](lib/shared/presentation/mascota/), [`app/avisos/`](lib/app/avisos/) |

### 10.1. Notificaciones del teléfono

- **Recordatorios** (Perfil → Recordatorios), programados con
  `flutter_local_notifications` cada semana, de lunes a viernes:
  - *Entrada*: 5 min antes del primer tramo del horario
    (`avisoEntradaAntes`).
  - *Almuerzo*: al inicio de la pausa entre tramos.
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
  - Cuando hay un aviso nuevo, cambia de expresión y lo dice en una nube
    durante 5 s. Con navegación accesible, la nube se queda hasta cerrarla.
  - Habla **una vez por visita** y **una vez por evento**. Una visita es abrir
    la app o volver tras 15 min o más en segundo plano. Los avisos
    **críticos** e **importantes** (por ejemplo, una versión nueva) pueden
    hablar aunque ya haya hablado en esa visita.
  - Si la frase no cabe completa, no habla y queda el contador.
  - Tocar la nube abre ese aviso; tocar la cara abre la **bandeja**.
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
  - Textos: `frase` (nube), `titulo` y `resumen` (bandeja).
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

### 12.7. Agregar una dependencia externa

Justifica qué resuelve, revisa su licencia y su mantenimiento, comprueba que
no choca con las versiones actuales y documéntala aquí si cambia la forma de
trabajar.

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
| Composición en `app/` | Que `app/` conecte lo que `shared/` declara (encabezado, refresco global) | [`test/app/`](test/app/) |
| Arquitectura | Reglas de dependencias, ciclos entre carpetas, nombres, excepciones y `retry` en las pruebas (ver [niveles](#52-niveles-de-las-reglas)) | [`test/arquitectura_test.dart`](test/arquitectura_test.dart) |
| Rendimiento | Tiempos de cuadro en un dispositivo real | [`integration_test/rendimiento_test.dart`](integration_test/rendimiento_test.dart) |

- Las dependencias se reemplazan con `overrideWith` / `overrideWithValue`; la
  API con el backend falso.
- Todo `ProviderScope` y `ProviderContainer` de las pruebas declara `retry`,
  normalmente `reintentoLectura`, para probar con la misma política que la app
  (ver [Reintentos](#63-reintentos)).

**Rendimiento** (dispositivo real, modo profile, con la sesión ya guardada en
el teléfono). Escribe los tiempos en `build/rendimiento.json`:

```powershell
flutter drive --profile --no-dds --keep-app-running --driver=test_driver/rendimiento_driver.dart --target=integration_test/rendimiento_test.dart --dart-define-from-file=.env -d ID_DEL_DISPOSITIVO
```

---

## 14. Compilación y distribución

### 14.1. Android

1. Sube la versión en `pubspec.yaml` (por ejemplo `1.0.8+9`). El build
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
| Pruebas, compilación o publicación | Este README (secciones 13 y 14) |
| Se corrige algo de la deuda o un problema conocido | Este README (sección 5.3) |
| Cambio en el Swift de la barra o en la conversión de índices | [`README_KAIS.md`](packages/native_glass_navbar/README_KAIS.md) |
| Cambio importante de navegación o de pestañas | Este README (sección 8) y `README_KAIS.md` |
| Actualizar el paquete original | Los dos README del paquete |
| Cambio de la pantalla de arranque de iOS | [README de LaunchImage](ios/Runner/Assets.xcassets/LaunchImage.imageset/README.md) |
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
