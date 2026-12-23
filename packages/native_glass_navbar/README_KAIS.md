# native_glass_navbar · Integración KAIS

Este documento explica por qué KAIS usa una copia local de este paquete, qué
se cambió y cómo se integra con la app. El [README.md](README.md) de esta
carpeta es la documentación original del autor (en inglés).

Para la arquitectura general de la app, ver el
[README principal](../../README.md).

## 1. Origen y licencia

- Paquete: [`native_glass_navbar`](https://github.com/TechSupportz/native_glass_navbar),
  versión **1.2.0**.
- Licencia MIT (ver [`LICENSE`](LICENSE)). Se conservan la autoría y la
  licencia originales.
- Dibuja la barra inferior con el `UITabBar` nativo de iOS mediante una
  *platform view* y un canal de métodos, para tener el material Liquid Glass
  del sistema.

## 2. Por qué una copia local y por qué la 1.x

- **La 1.x y no la 2.0:** la 2.0 lee el tema de `material_ui`, y KAIS usa el
  Material clásico de Flutter. Con la 2.0 la barra no veía el modo oscuro. La
  1.2.0 envía el modo a partir de `Theme.of(context).brightness`.
- **Copia local:** hace falta modificar el Swift (sección 4). Una dependencia
  de pub.dev no permite ese cambio.

## 3. Instalación

En el [`pubspec.yaml`](../../pubspec.yaml) de la app:

```yaml
native_glass_navbar:
  path: packages/native_glass_navbar
```

**No** se instala desde pub.dev (`native_glass_navbar: ^1.2.0`, como indica el
README original): se perderían los cambios de KAIS.

Compatibilidad:

| Requisito | Valor |
|---|---|
| Compilar para iOS | Xcode 27 o superior (requisito del paquete desde la 1.1.0) |
| Barra Liquid Glass | iOS 26 o superior (`LiquidGlassHelper.isLiquidGlassSupported`) |
| iOS 27 o superior | El paquete usa la API moderna de `UITab` de UIKit |
| Android | No aplica: la app usa su barra de Flutter |

## 4. Cambios respecto al original

Un solo cambio, marcado con un comentario `KAIS:` en
[`NativeTabBar.swift`](ios/native_glass_navbar/Sources/native_glass_navbar/NativeTabBar.swift),
en `configureAppearance()`:

- Fondo totalmente transparente (`configureWithTransparentBackground`,
  `backgroundColor = .clear`, `shadowColor = .clear`).
- **Sin** el `UIBlurEffect` que el original ponía encima del vidrio
  (`backgroundEffect = nil`). Ese desenfoque hacía ver la barra opaca; sin él
  solo queda el material Liquid Glass del sistema.

Para encontrar todos los cambios de KAIS, busca `KAIS:` en el código del
paquete. Todo cambio nuevo lleva ese comentario y se anota en esta sección.

## 5. Integración con la app

La barra se crea en [`MainShell`](../../lib/app/shell/main_shell.dart):

| Plataforma | Barra |
|---|---|
| Android | Barra propia de Flutter |
| iOS anterior a 26 | Barra propia de Flutter |
| iOS 26 o superior | `NativeGlassNavBar` (Liquid Glass) |
| Mientras se comprueba el soporte | Barra propia de Flutter |

- El soporte se consulta **una vez por arranque** (`liquidGlassProvider`).
  La barra nativa se crea **sin `fallback`**: el soporte ya se comprobó, y al
  recrearse no debe asomar la barra de Flutter ni un instante.
- **Una sola instancia:** la barra no se recrea al cambiar el tema; el
  paquete actualiza claro, oscuro y el color en vivo. Recrearla la devolvía a
  la primera pestaña.
- **Alto fijo:** 49 pt + la zona segura inferior, para que el contenido no
  salte.
- **Color:** `tintColor: context.colors.primary`.

### 5.1. "Solicitar" y conversión de índices

KAIS **no** usa el `actionButton` del paquete. "Solicitar" es un elemento más
de `tabs`, insertado en la mitad de las pestañas de
[`app_destinations.dart`](../../lib/app/router/app_destinations.dart). Al
tocarlo se abre la hoja de solicitud de vacaciones y la barra se reconstruye
para volver a marcar la pestaña actual.

Por eso los índices de la barra nativa no son los de la navegación:

| Elemento | Índice de navegación | Índice nativo |
|---|---:|---:|
| Inicio | 0 | 0 |
| Vacaciones | 1 | 1 |
| Solicitar | — | 2 |
| Asistencias | 2 | 3 |
| Perfil | 3 | 4 |

- Hacia la barra: `actual < mitad ? actual : actual + 1`.
- Desde la barra: si el índice es la mitad, es "Solicitar"; si no,
  `i < mitad ? i : i - 1`.

El paquete admite **5 elementos como máximo** (4 si se usa `actionButton`).
Con las 4 pestañas actuales y "Solicitar" ya están los 5. Agregar una pestaña
exige rediseñar la barra (ver *Agregar una pestaña* en el README principal).

### 5.2. Apariencia y transición de tema

- La barra nativa sigue el estilo de la **ventana** de iOS, no el tema de
  Flutter. La app envía el modo elegido (sistema, claro u oscuro) por el canal
  `kais/appearance`
  ([`native_appearance.dart`](../../lib/core/platform/native_appearance.dart) →
  `ios/Runner/AppDelegate.swift`, que fija `overrideUserInterfaceStyle` solo
  en las ventanas de esta app).
- Durante la transición líquida de tema, la barra se dibuja dentro de un
  `ThemeTransitionForeground` con la forma de la píldora Liquid Glass
  (`_pildoraLiquidGlass`: ~20 pt a los lados y ~19 pt sobre el borde inferior
  cuando hay indicador de inicio).
- Mientras la transición está en curso, los toques sobre la barra se ignoran:
  un cambio de pestaña en ese momento lo emite UIKit solo, no el usuario.

## 6. Actualizar o reemplazar el paquete

1. Revisa el [CHANGELOG](CHANGELOG.md) de la versión nueva y si sigue
   leyendo el tema del Material clásico.
2. Copia la versión nueva en esta carpeta conservando `LICENSE`.
3. Vuelve a aplicar cada cambio de la sección 4 (busca `KAIS:` en la copia
   anterior antes de reemplazarla).
4. Actualiza la versión en este documento y en la advertencia del
   [README.md](README.md).
5. Corre las pruebas y la revisión manual (sección 7).

## 7. Pruebas

```powershell
flutter test packages/native_glass_navbar/test
```

Las pruebas Dart del paquete comprueban la configuración que se envía al
canal (símbolos y datos de cada pestaña). `flutter analyze` de la app **no**
revisa este paquete (`packages/**` está excluido en `analysis_options.yaml`).

El comportamiento visual de UIKit solo se comprueba en un dispositivo o
simulador con iOS 26 o superior. Después de cualquier cambio:

- [ ] Cambiar entre todas las pestañas.
- [ ] Abrir y cerrar "Solicitar" desde cada pestaña; la pestaña marcada se
      conserva.
- [ ] Cambiar entre claro, oscuro y sistema, también con Perfil seleccionado.
- [ ] La transición de tema no deja la barra mal dibujada ni cambia de
      pestaña.
- [ ] La mascota sigue sobre Perfil y su vuelo a Perfil funciona.
- [ ] Perfil → «Ver tutorial»: la barra se oscurece con el resto y, en el paso
      4, el círculo iluminado queda sobre el "+".
- [ ] Equipos con y sin indicador de inicio (distintas zonas seguras).
- [ ] En iOS anterior a 26 y en Android aparece la barra de Flutter.
- [ ] VoiceOver lee y activa cada elemento.
