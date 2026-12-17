<p align="center"><img src="icon.png" width="160" alt="PodCarp"></p>

# PodCarp

App de audiolibros para Android (12 o superior), hecha con Flutter.
Reúne en una sola búsqueda los audiolibros libres de **LibriVox**, **Internet Archive** y **Project Gutenberg**, los **podcasts de audiolibros**, cientos de **clásicos en texto leídos por la voz del móvil** y los libros que tengas en carpetas del móvil.

## Instalar
Descarga [`apk/PodCarp.apk`](apk/PodCarp.apk) en el móvil y ábrelo (Android pedirá permitir instalar apps de «orígenes desconocidos»).

Las siguientes versiones se instalan desde la propia app: **Ajustes › Buscar actualizaciones**. Si hay una versión nueva, sale un punto rojo en la pestaña Ajustes.

## Funciones (v0.3)
- **Inicio**: Continuar escuchando (con aspa para quitar), Favoritos y Descubrir (más escuchados y añadidos recientemente en tu idioma).
- **Buscar**: una búsqueda en las 3 fuentes y en tus carpetas. Los libros repetidos se juntan en uno (prioridad LibriVox). Filtro de idioma (español por defecto).
- **Biblioteca**: tus carpetas, descargas y favoritos.
- **Ficha del libro**: portada desenfocada de fondo, capítulos, continuar donde lo dejaste, favorito y descarga (avisa del tamaño antes).
- **Reproductor**: velocidad de 0,5x a 3x, saltos de ±15/30 s (configurables), temporizador de apagado (minutos o al acabar el capítulo) y lista de capítulos.
- Sigue sonando con la pantalla apagada, con controles en la notificación y la pantalla de bloqueo.
- **Auriculares Bluetooth**: 1 toque play/pausa, 2 toques adelante, 3 toques atrás. Se pausa al desconectarlos.
- Etiquetas en las portadas: NUEVO, ✓ ESCUCHADO y barra de progreso.
- **Podcasts de audiolibros** (catálogo de podcasts de Apple): libros enteros leídos por personas, un capítulo por episodio.
- **Voz del móvil**: clásicos de Gutenberg en texto (Cervantes, Galdós, Bécquer…) leídos por la voz de Android. El texto se parte en trozos de unos 4 minutos que se convierten en audio justo antes de sonar, así funcionan la velocidad, los marcadores, el widget y el temporizador. La voz se elige y se prueba en **Ajustes › Voz del móvil**, donde también se abren los ajustes de Android para descargar voces más naturales.
- **Filtro «Lectura»** en Buscar: leídos por personas, por la voz de Android o todos.
- Tema oscuro con rojo (como CarpioTV); en Ajustes se puede cambiar a claro o a Material You.
- **Temáticas** (Novela, Aventuras, Misterio y crimen, Terror, Ciencia ficción y fantástico, Romance, Cuentos, Infantil, Poesía y teatro, Historia y biografía, Religión y filosofía, Humor): fila en Inicio, filtro en Buscar y agrupación en Biblioteca. En tus libros se toma de la etiqueta «género» del audio y se cambia con el lápiz.
- **Marcadores**: botón en el reproductor que guarda el punto exacto con una nota opcional. Se ven en el reproductor y en la ficha del libro; al tocar uno, salta allí.
- **Widget**: mantén pulsada la pantalla de inicio › Widgets › PodCarp. Muestra la portada, el capítulo y los botones ⟲15 · play/pausa · ⟳30. Si la app está cerrada, play la abre y continúa el último libro.

## Tus carpetas
En **Biblioteca › Añadir carpeta** eliges la carpeta donde guardas los audiolibros. La primera vez Android pide el permiso «Acceso a todos los archivos».

Organización recomendada, una subcarpeta por libro:
```
Audiolibros/
  El Quijote/
    cover.jpg        ← portada (opcional: cover, folder o portada)
    01.mp3
    02.mp3
  La Regenta.m4b     ← también vale un archivo suelto con capítulos dentro
```
El título y el autor salen de las etiquetas del audio (o del nombre de la carpeta); puedes corregirlos con el lápiz en la ficha del libro. Sirve cualquier formato que reproduzca Android: MP3, M4B/M4A/AAC, OGG, OPUS, FLAC, WAV…

## Publicar una versión nueva
1. Sube el número en `pubspec.yaml` (`version: 0.2.0+2`: lo que va tras el `+` es el código, que siempre debe crecer).
2. Compila las versiones por procesador (más pequeñas, las que baja la app al actualizar):
   `flutter build apk --release --split-per-abi --target-platform android-arm,android-arm64 --android-project-arg=force-version-code-ignoring-abi=true`
   y copia `app-arm64-v8a-release.apk` a `apk/PodCarp-arm64.apk` y `app-armeabi-v7a-release.apk` a `apk/PodCarp-arm.apk`.
3. Compila la completa: `flutter build apk --release --target-platform android-arm,android-arm64` y copia `app-release.apk` a `apk/PodCarp.apk` (para instalar la primera vez y para las versiones 0.3 y anteriores).
4. En `version.json`, pon el nuevo `versionCode`/`versionName` y añade una entrada al principio de `history` con las novedades.
5. Sube los cambios a `main`. Las apps instaladas lo verán en Ajustes › Buscar actualizaciones.

Todas las versiones se firman con `android/app/podcarp.keystore` (está en el repositorio a propósito, como en CarpioTV). Si se perdiera, habría que desinstalar y volver a instalar la app.

GitHub Actions compila el APK en cada cambio del código (pestaña **Actions**) para comprobar que todo compila.

## Estructura del código
```
lib/
  main.dart                 arranque, logo animado y pestañas
  models/book.dart          libro y capítulo
  models/themes.dart        las 12 temáticas y cómo se detectan
  sources/                  LibriVox, Internet Archive, Gutenberg, podcasts, voz del móvil y carpetas locales
  services/
    app_state.dart          punto central: ajustes y servicios
    catalog.dart            búsqueda unificada y duplicados
    player.dart             reproductor, notificación, Bluetooth, temporizador
    voice.dart              voz de Android: convierte el texto en audio por trozos
    downloads.dart          descargas sin conexión
    home_widget.dart        datos para el widget de la pantalla de inicio
    updater.dart            actualizaciones desde GitHub
    db.dart                 base de datos (progreso, favoritos…)
  ui/                       pantallas
android/app/src/main/kotlin/es/podcarp/app/MainActivity.kt   instalador de actualizaciones
android/app/src/main/kotlin/es/podcarp/app/PodcarpWidget.kt  widget de la pantalla de inicio
```

## Avisos
- Todo el catálogo online es de **dominio público** (según la ley de EE. UU.). Las grabaciones son de voluntarios y la calidad varía.
- Gutenberg tiene pocos audiolibros y casi todos en inglés.
