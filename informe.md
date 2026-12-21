# Informe automático del probador — PodCarp v0.6.0

Fecha: 2026-12-21 23:44 UTC  
Móvil simulado: Pixel 6, Android 14  
Tiempo de arranque: 5839 ms  
Memoria usada al final: 147 MB  

**Resultado: 0 pasos fallidos, 0 cierres o cuelgues, 12 errores en el registro.**

## Pasos
- ✅ Arrancar la app — tardó 5839 ms en abrir
- ✅ Buscar «Quijote» da resultados — 6 resultados en pantalla
- ✅ Reproducir un libro
- ✅ Seguir sonando tras un corte de internet — estado durante el corte: 0; al volver: 3, minuto 12
- ✅ La pantalla muestra el avance al reabrir la app
- ✅ Descargar con la app cerrada — capítulos: 2 al cerrar; 10 a los 5 s
- ✅ Esperar al wifi para descargar — capítulos: 10 y 10 con datos móviles, 14 al volver el wifi
- ✅ Girar la pantalla
- ✅ Usar la app sin internet
- ✅ 1200 toques al azar

## Errores del registro de Android

```
12-21 23:32:58.318  2786  2786 E es.podcarp.app: Not starting debugger since process cannot load the jdwp agent.
12-21 23:33:49.088  2786  2786 E FrameTracker: force finish cuj, time out: J<IME_INSETS_ANIMATION::0@1@es.podcarp.app>
12-21 23:33:51.923  2786  2786 E FrameTracker: force finish cuj, time out: J<IME_INSETS_ANIMATION::1@1@es.podcarp.app>
12-21 23:37:21.448  2786  6201 E ExoPlayerImplInternal: Playback error
12-21 23:37:21.448  2786  6201 E ExoPlayerImplInternal:   UnknownHostException (no network)
12-21 23:37:21.452  2786  2786 E AudioPlayer: TYPE_SOURCE: java.net.UnknownHostException: Unable to resolve host "archive.org": No address associated with hostname
12-21 23:40:18.665  7864  8579 I TaskRunner: Exception for taskId 202182322: java.net.SocketException: Software caused connection abort
12-21 23:40:18.665  7864  7901 I TaskRunner: Exception for taskId 2086872877: java.net.SocketException: Software caused connection abort
12-21 23:40:18.666  7864  8579 I TaskRunner: Exception for taskId 2571516121: java.net.SocketException: Software caused connection abort
12-21 23:40:19.152  7864  8579 E BackgroundDownloader: TransferWorker failed: e80: Job was cancelled; job=f80{Cancelling}@457dff5
12-21 23:40:19.193  7864  8588 E BackgroundDownloader: TransferWorker failed: e80: Job was cancelled; job=f80{Cancelling}@c25318a
12-21 23:40:19.193  7864  7901 E BackgroundDownloader: TransferWorker failed: e80: Job was cancelled; job=f80{Cancelling}@c3e6c18
```

## Capturas

- `capturas/01.jpg` — Inicio nada más abrir
- `capturas/02.jpg` — Inicio, deslizando hacia abajo
- `capturas/03.jpg` — Inicio, más abajo
- `capturas/04.jpg` — Buscar «Quijote»
- `capturas/05.jpg` — Ficha del primer libro encontrado
- `capturas/06.jpg` — Ficha del libro, capítulos
- `capturas/07.jpg` — Tras pulsar Escuchar (20 s después)
- `capturas/08.jpg` — Libro sonando y sin internet (debe avisar de que reintenta)
- `capturas/09.jpg` — Al volver internet (debe seguir sonando)
- `capturas/10.jpg` — Biblioteca
- `capturas/11.jpg` — Ajustes
- `capturas/12.jpg` — Ajustes, más abajo
- `capturas/13.jpg` — Inicio con letra grande
- `capturas/14.jpg` — Ajustes con letra grande
- `capturas/15.jpg` — Aviso antes de descargar
- `capturas/16.jpg` — Descargando un libro
- `capturas/17.jpg` — Aviso de descarga con la app cerrada
- `capturas/18.jpg` — Biblioteca, descargas, solo con datos móviles (debe esperar al wifi)
- `capturas/19.jpg` — Descargas al volver el wifi
- `capturas/20.jpg` — Pantalla girada (horizontal)
- `capturas/21.jpg` — Inicio sin internet
- `capturas/22.jpg` — Buscar sin internet
- `capturas/23.jpg` — Pantalla tras los toques al azar
