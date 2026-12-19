# Informe automático del probador — PodCarp v0.5.0

Fecha: 2026-12-19 14:43 UTC  
Móvil simulado: Pixel 6, Android 14  
Tiempo de arranque: 4800 ms  
Memoria usada al final: 138 MB  

**Resultado: 1 pasos fallidos, 0 cierres o cuelgues, 4 errores en el registro.**

## Pasos
- ✅ Arrancar la app — tardó 4800 ms en abrir
- ✅ Buscar «Quijote» da resultados — 9 resultados en pantalla
- ✅ Reproducir un libro
- ❌ Girar la pantalla — el móvil simulado no llegó a girar
- ✅ Usar la app sin internet
- ✅ 1200 toques al azar

## Errores del registro de Android

```
12-19 14:35:21.068  3028  3028 E es.podcarp.app: Not starting debugger since process cannot load the jdwp agent.
12-19 14:36:07.932  3028  3028 E FrameTracker: force finish cuj, time out: J<IME_INSETS_ANIMATION::0@1@es.podcarp.app>
12-19 14:36:09.571  3028  3028 E FrameTracker: force finish cuj, time out: J<IME_INSETS_ANIMATION::1@1@es.podcarp.app>
12-19 14:42:36.674  8280  8851 W MessageQueue: java.lang.IllegalStateException: Handler (android.media.MediaCodec$EventHandler) {d41cff1} sending message to a Handler on a dead thread
```

## Capturas

- `capturas/01.jpg` — Inicio nada más abrir
- `capturas/02.jpg` — Inicio, deslizando hacia abajo
- `capturas/03.jpg` — Inicio, más abajo
- `capturas/04.jpg` — Buscar «Quijote»
- `capturas/05.jpg` — Ficha del primer libro encontrado
- `capturas/06.jpg` — Ficha del libro, capítulos
- `capturas/07.jpg` — Tras pulsar Escuchar (20 s después)
- `capturas/08.jpg` — Biblioteca
- `capturas/09.jpg` — Ajustes
- `capturas/10.jpg` — Ajustes, más abajo
- `capturas/11.jpg` — Inicio con letra grande
- `capturas/12.jpg` — Ajustes con letra grande
- `capturas/13.jpg` — Pantalla girada (horizontal)
- `capturas/14.jpg` — Inicio sin internet
- `capturas/15.jpg` — Buscar sin internet
- `capturas/16.jpg` — Pantalla tras los toques al azar
