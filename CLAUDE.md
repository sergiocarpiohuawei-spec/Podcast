# PodCarp: notas para Claude

El usuario habla español y no programa: explícale todo sin jerga y haz tú el trabajo técnico. Los pasos para publicar una versión están en README.md («Publicar una versión nueva»).

## Antes de publicar: probar en una rama
Sube la versión nueva a una rama `prueba/vX.Y.Z` (no a `main`): el probador la prueba igual y deja las capturas en la rama `pruebas`. Enséñale al usuario las capturas (le gusta ver cómo queda antes) y publica en `main` solo cuando dé el visto bueno.

## Probador automático (después de publicar cada versión)
1. Al subir a `main` un `version.json` nuevo, GitHub Actions («Probar en móvil simulado», `.github/workflows/probar.yml`) instala la app en un Android simulado, hace el recorrido de `tools/probador/recorrido.py` y deja el informe y las capturas en la rama `pruebas`. Tarda unos 15–25 minutos.
2. Espera a que esa rama tenga el informe de la versión nueva (`git fetch --depth 1 origin pruebas` y mira la primera línea de `informe.md`, o el mensaje del commit).
3. Lanza el agente **probador** (`.claude/agents/probador.md`) para que revise el informe y las capturas.
4. Enséñale al usuario la lista de fallos y deja que **él elija** qué se arregla en la siguiente versión. No arregles nada por tu cuenta ni encadenes versiones solo porque el probador lo pida.

Pendiente: el paso «Girar la pantalla» aún no se ha visto funcionar en el móvil simulado; si sigue fallando, es del recorrido, no de la app.

Si cambian pantallas o textos de los botones (Inicio, Buscar, Biblioteca, Ajustes, Escuchar…), actualiza también `tools/probador/recorrido.py`, que los busca por su texto.
