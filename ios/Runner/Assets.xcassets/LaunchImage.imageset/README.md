# Pantalla de arranque de iOS

Al abrir KAIS en iOS se ven dos pantallas seguidas, o tres si se activó el
acceso con huella o rostro:

```text
Toque en el icono
      │
      ▼
LaunchScreen.storyboard   (nativa: la muestra iOS mientras carga la app)
      │
      ▼
DesbloqueoPage            (Flutter: solo con el acceso con huella o rostro activado)
      │
      ▼
SplashPage                (Flutter: logo de KAIS mientras se restaura la sesión)
      │
      ├──► Login
      └──► Inicio
```

## Cómo está hoy

- [`LaunchScreen.storyboard`](../../Base.lproj/LaunchScreen.storyboard) tiene
  fondo **blanco** (también en modo oscuro) y la imagen `LaunchImage`
  centrada. `Info.plist` la indica en `UILaunchStoryboardName`.
- Las imágenes de esta carpeta (`LaunchImage.png`, `@2x` y `@3x`) son de
  **1 × 1 px y transparentes**: en la práctica la pantalla nativa es solo el
  fondo blanco.
- [`Contents.json`](Contents.json) declara las tres escalas (1x, 2x, 3x).
- Después aparece [`SplashPage`](../../../../lib/features/auth/presentation/splash_page.dart):
  el logo de KAIS (`AppLogo`) y un indicador de carga, con el tema de la app.
  Si no se puede recuperar la sesión, muestra el error con «Reintentar» e «Ir
  al inicio de sesión».
- Con el acceso con huella o rostro activado y una sesión guardada, antes se ve
  [`DesbloqueoPage`](../../../../lib/features/auth/presentation/desbloqueo_page.dart);
  la sesión no se restaura hasta desbloquear. «Usar contraseña» va directo al
  Login. Ver la sección 6.9 del
  [README principal](../../../../README.md).

## Qué archivo cambiar

| Quiero cambiar… | Archivo |
|---|---|
| La imagen de la pantalla nativa | Las tres PNG de esta carpeta (mismos nombres) |
| El fondo de la pantalla nativa | `LaunchScreen.storyboard` (`backgroundColor` de la vista) |
| El icono de la app | `ios/Runner/Assets.xcassets/AppIcon.appiconset/` |
| El logo que se ve dentro de la app (splash, login) | `assets/images/kais_logo_light.png` y `kais_logo_dark.png` (los usa [`AppLogo`](../../../../lib/core/widgets/app_logo.dart)) |

## Cómo modificarla

- **Imágenes:** reemplaza las tres PNG conservando sus nombres, con el mismo
  dibujo a 1x, 2x y 3x. También se puede hacer en Xcode: abre
  `ios/Runner.xcworkspace`, selecciona `Runner/Assets.xcassets` →
  `LaunchImage` y arrastra las imágenes.
- **Fondo:** cámbialo en Xcode abriendo `LaunchScreen.storyboard`. Para que
  coincida con el modo oscuro, usa un color de *Asset Catalog* con variante
  oscura en vez de un color fijo.
- **Comprobar:** iOS guarda en caché la pantalla de arranque. Borra la app del
  dispositivo o simulador antes de instalarla de nuevo para ver el cambio.
