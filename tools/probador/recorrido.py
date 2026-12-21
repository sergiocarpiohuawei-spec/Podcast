#!/usr/bin/env python3
"""Recorrido automático de PodCarp en un móvil Android simulado.

Lo lanza GitHub Actions (.github/workflows/probar.yml) con el emulador ya
encendido y la app instalada. Usa la app como lo haría una persona: abre cada
pestaña, busca un libro, lo pone a sonar, prueba sin internet, con letra
grande, girando la pantalla y con toques al azar. Guarda capturas y los
errores del registro de Android en la carpeta de salida, más un informe.md
que luego lee el agente probador (.claude/agents/probador.md).

No falla aunque encuentre fallos: los apunta en el informe.
"""
import json
import os
import re
import subprocess
import sys
import time
import xml.etree.ElementTree as ET

PKG = "es.podcarp.app"
OUT = sys.argv[1] if len(sys.argv) > 1 else "salida"
SHOTS = os.path.join(OUT, "capturas")
os.makedirs(SHOTS, exist_ok=True)

pasos = []      # (nombre, ok, detalle)
capturas = []   # (archivo, descripción)
metricas = {}
pids = set()    # procesos de la app (para separar sus errores de los de Android)
_n = 0


def sh(cmd, timeout=120):
    """Ejecuta un comando en el ordenador (no en el móvil) y devuelve su salida."""
    try:
        r = subprocess.run(cmd, shell=True, capture_output=True, text=True, errors="replace", timeout=timeout)
        return r.stdout + r.stderr
    except subprocess.TimeoutExpired:
        return "TIMEOUT"


def adb(args, timeout=120):
    return sh(f"adb {args}", timeout)


def paso(nombre, ok, detalle=""):
    pasos.append((nombre, ok, detalle))
    print(("OK   " if ok else "FALLO ") + nombre + (f" — {detalle}" if detalle else ""), flush=True)


def captura(desc):
    global _n
    _n += 1
    base = os.path.join(SHOTS, f"{_n:02d}")
    png = base + ".png"
    sh(f"adb exec-out screencap -p > {png}")
    archivo = png
    try:  # más pequeña en JPG si hay Pillow
        from PIL import Image
        im = Image.open(png).convert("RGB")
        im.thumbnail((540, 1200))
        im.save(base + ".jpg", quality=80)
        os.remove(png)
        archivo = base + ".jpg"
    except Exception:
        pass
    capturas.append((os.path.basename(archivo), desc))


# ---------- leer la pantalla (árbol de accesibilidad) ----------

def nodos():
    # A veces Android devuelve la pantalla vacía (si está ocupado): se reintenta.
    for intento in range(5):
        res = _nodos()
        if len(res) > 5:
            return res
        time.sleep(2)
    return res


def _nodos():
    adb("shell rm -f /sdcard/ui.xml")
    adb("shell uiautomator dump /sdcard/ui.xml", 60)
    xml = adb("exec-out cat /sdcard/ui.xml", 30)
    i = xml.find("<?xml")
    if i < 0:
        return []
    try:
        root = ET.fromstring(xml[i:].strip())
    except ET.ParseError:
        return []
    res = []
    for n in root.iter("node"):
        m = re.findall(r"\d+", n.get("bounds", ""))
        if len(m) != 4:
            continue
        x1, y1, x2, y2 = map(int, m)
        res.append({
            "txt": (n.get("text", "") + " " + n.get("content-desc", "")).strip(),
            "click": n.get("clickable") == "true",
            "edit": "EditText" in n.get("class", ""),
            "b": (x1, y1, x2, y2),
        })
    return res


def buscar(texto, ns=None, abajo_de=0):
    """El elemento más pequeño que contiene el texto (así no se elige un contenedor grande)."""
    ns = ns if ns is not None else nodos()
    t = texto.lower()
    c = [n for n in ns if t in n["txt"].lower() and n["b"][1] >= abajo_de
         and n["b"][2] > n["b"][0] and n["b"][3] > n["b"][1]]
    if not c:
        return None
    return min(c, key=lambda n: (n["b"][2] - n["b"][0]) * (n["b"][3] - n["b"][1]))


def toca(n):
    x1, y1, x2, y2 = n["b"]
    adb(f"shell input tap {(x1 + x2) // 2} {(y1 + y2) // 2}")


def toca_texto(texto, espera=2.5):
    n = buscar(texto)
    if not n:
        return False
    toca(n)
    time.sleep(espera)
    return True


def tamano_pantalla():
    m = re.search(r"(\d+)x(\d+)", adb("shell wm size"))
    return (int(m.group(1)), int(m.group(2))) if m else (1080, 2400)


def tamano_actual():
    """Ancho y alto de lo que se ve ahora (cambia al girar), medidos en una captura."""
    tmp = os.path.join(OUT, "_giro.png")
    sh(f"adb exec-out screencap -p > {tmp}")
    try:
        from PIL import Image
        with Image.open(tmp) as im:
            return im.size
    except Exception:
        return tamano_pantalla()
    finally:
        if os.path.exists(tmp):
            os.remove(tmp)


def desliza_arriba():
    w, h = tamano_pantalla()
    adb(f"shell input swipe {w // 2} {int(h * 0.75)} {w // 2} {int(h * 0.3)} 400")
    time.sleep(1.5)


def desliza_abajo():
    w, h = tamano_pantalla()
    adb(f"shell input swipe {w // 2} {int(h * 0.3)} {w // 2} {int(h * 0.8)} 400")
    time.sleep(1.5)


def atras(espera=2):
    adb("shell input keyevent KEYCODE_BACK")
    time.sleep(espera)


def cerrar_teclado():
    # Atrás solo si el teclado está abierto; si no, Atrás sacaría de la pestaña
    if "mInputShown=true" in adb("shell dumpsys input_method"):
        atras(1.5)


def app_viva():
    p = adb(f"shell pidof {PKG}").split()
    pids.update(x for x in p if x.isdigit())
    return bool(p)


def abrir_app(espera=10):
    out = adb(f"shell am start -W -n {PKG}/.MainActivity", 90)
    m = re.search(r"TotalTime:\s*(\d+)", out)
    time.sleep(espera)  # logo animado
    app_viva()
    return int(m.group(1)) if m else None


def quitar_avisos():
    """Si un aviso del sistema («no responde») tapa la pantalla, pulsa Esperar."""
    ns = nodos()
    if any("responding" in n["txt"] or "no responde" in n["txt"] for n in ns):
        b = buscar("Wait", ns) or buscar("Esperar", ns)
        if b:
            toca(b)
            time.sleep(2)


def pestana(nombre):
    quitar_avisos()
    # los botones de las pestañas están en la franja de abajo de la pantalla
    n = buscar(nombre, abajo_de=int(tamano_pantalla()[1] * 0.82))
    ok = n is not None
    if ok:
        toca(n)
        time.sleep(3)
    else:
        paso(f"Ir a la pestaña {nombre}", False, "no se encontró el botón de la pestaña")
    return ok


def estado_audio():
    """(estado, posición en ms) de lo que suena en PodCarp según Android. PLAYING = 3."""
    out = adb("shell dumpsys media_session", 30)
    for bloque in re.split(r"\n(?=\s{4}\S)", out):
        if PKG in bloque:
            m = re.search(r"state=PlaybackState \{state=(?:[A-Z_]+\()?(\d+)\)?, position=(-?\d+)", bloque)
            if m:
                return int(m.group(1)), int(m.group(2))
    m = re.search(PKG + r"[\s\S]*?state=PlaybackState \{state=(?:[A-Z_]+\()?(\d+)\)?, position=(-?\d+)", out)
    return (int(m.group(1)), int(m.group(2))) if m else (None, None)


def espera_audio(estados, segundos):
    """Espera a que el audio llegue a uno de esos estados. Devuelve el último visto."""
    fin = time.time() + segundos
    e = None
    while time.time() < fin:
        e = estado_audio()[0]
        if e in estados:
            break
        time.sleep(2)
    return e


def encender_wifi():
    """Enciende el wifi y espera a que conecte (el móvil simulado a veces se queda en 3G)."""
    adb("shell svc wifi enable")
    for i in range(20):
        time.sleep(3)
        if "Wifi is connected to" in adb("shell cmd wifi status", 20):
            return True
        if i % 5 == 4:
            adb("shell cmd wifi connect-network AndroidWifi open", 20)
    print("AVISO: el wifi del móvil simulado no conectó", flush=True)
    return False


def corte_de_internet():
    """Corta internet con un libro sonando y comprueba que sigue solo cuando vuelve."""
    nombre = "Seguir sonando tras un corte de internet"
    if estado_audio()[0] != 3:
        adb("shell cmd media_session dispatch play")
    if espera_audio({3}, 30) != 3:
        paso(nombre, False, f"no había nada sonando antes del corte (estado {estado_audio()[0]})")
        return
    adb("shell svc wifi disable")
    adb("shell svc data disable")
    time.sleep(3)
    for _ in range(20):  # saltos de 30 s, para pasar de lo que ya estaba descargado
        adb("shell cmd media_session dispatch next")
    time.sleep(25)
    cortado = estado_audio()[0]
    captura("Libro sonando y sin internet (debe avisar de que reintenta)")
    encender_wifi()
    adb("shell svc data enable")
    e = espera_audio({3}, 100)
    time.sleep(4)
    _, p1 = estado_audio()
    captura("Al volver internet (debe seguir sonando)")
    detalle = f"estado durante el corte: {cortado}; al volver: {e}, minuto {(p1 or 0) // 60000}"
    if cortado == 3:
        detalle += " (el corte no llegó a parar el audio: prueba no concluyente)"
    paso(nombre, e == 3 and cortado != 3, detalle)


def capitulos_descargados():
    out = adb(f"shell su 0 find /data/data/{PKG}/files/downloads -type f", 30)
    return sum(1 for l in out.splitlines() if re.search(r"/\d+\.\w+$", l.strip()))


def descargar_con_la_app_cerrada():
    """Descarga un libro, cierra la app (como quitándola de recientes) y mira si sigue."""
    nombre = "Descargar con la app cerrada"
    if not encender_wifi():
        paso(nombre, False, "el móvil simulado no tenía wifi (fallo de la prueba, no de la app)")
        return
    if not pestana("Buscar"):
        return
    campo = next((n for n in nodos() if n["edit"] and n["b"][1] < 600), None)
    if not campo:
        paso(nombre, False, "no se encontró la caja de búsqueda")
        return
    toca(campo)
    time.sleep(1)
    adb("shell input text Quijote")
    adb("shell input keyevent KEYCODE_ENTER")
    time.sleep(20)
    cerrar_teclado()
    ns = nodos()
    chip = buscar("Lectura", ns)
    y = chip["b"][3] + 30 if chip else 400
    res = [n for n in ns if n["click"] and y < n["b"][1] < 1900 and (n["b"][3] - n["b"][1]) > 80]
    if not res:
        paso(nombre, False, "la búsqueda no dio resultados")
        return
    toca(res[0])
    time.sleep(6)
    if not toca_texto("Descargar", 1):
        paso(nombre, False, "no apareció el botón Descargar")
        return
    for _ in range(10):  # primero calcula el tamaño
        if buscar("¿Descargar"):
            break
        time.sleep(2)
    captura("Aviso antes de descargar")
    b = [n for n in nodos() if n["txt"].strip() == "Descargar" and n["click"]]
    if not b:
        paso(nombre, False, "no apareció el aviso de descarga")
        return
    toca(max(b, key=lambda n: n["b"][0]))
    for _ in range(30):
        time.sleep(2)
        if capitulos_descargados() >= 1:
            break
    captura("Descargando un libro")
    antes = capitulos_descargados()
    if not antes:
        paso(nombre, False, "la descarga no bajó ningún capítulo en un minuto")
        return
    adb("shell input keyevent KEYCODE_HOME")
    time.sleep(1)
    m = re.search(r"taskId=(\d+): " + re.escape(PKG), adb("shell am stack list")) \
        or re.search(r"#(\d+)[^\n]*" + re.escape(PKG), adb("shell dumpsys activity recents"))
    if m:
        adb(f"shell am stack remove {m.group(1)}")
    time.sleep(2)
    cerrada = f"{PKG}/.MainActivity" not in adb("shell am stack list")
    adb("shell cmd statusbar expand-notifications")
    time.sleep(2)
    captura("Aviso de descarga con la app cerrada")
    adb("shell cmd statusbar collapse")
    # Bajan 3 a la vez: con 4 más se sabe que no solo acaba lo que estaba a medias.
    t0, marcas, despues = time.time(), [], antes
    while time.time() - t0 < 180 and despues < antes + 4:
        time.sleep(5)
        n = capitulos_descargados()
        app_viva()  # apunta el proceso, para ver su registro
        if n != despues:
            despues = n
            marcas.append(f"{n} a los {int(time.time() - t0)} s")
    with open(os.path.join(OUT, "descargas_android.txt"), "w") as f:
        f.write(adb(f"shell dumpsys jobscheduler {PKG}"))
    adb("shell svc wifi disable")  # solo datos móviles: tiene que esperar al wifi
    abrir_app(10)
    if pestana("Biblioteca") and toca_texto("Descargas", 3):
        captura("Biblioteca, descargas, solo con datos móviles (debe esperar al wifi)")
    sin1 = capitulos_descargados()
    time.sleep(20)
    sin2 = capitulos_descargados()
    encender_wifi()
    for _ in range(30):
        time.sleep(3)
        if capitulos_descargados() > sin2:
            break
    fin = capitulos_descargados()
    pantalla = False
    for _ in range(12):  # la pantalla también tiene que enterarse
        pantalla = pantalla or bool(buscar("Descargando"))
        if pantalla:
            break
        time.sleep(2)
    captura("Descargas al volver el wifi")
    paso("La pantalla muestra el avance al reabrir la app", pantalla or not buscar("En espera"))
    paso(nombre, cerrada and despues >= antes + 4,
         f"capítulos: {antes} al cerrar; {', '.join(marcas) or 'ninguno más en 3 minutos'}" + ("" if cerrada else " (no se pudo cerrar la app)"))
    paso("Esperar al wifi para descargar", sin2 <= sin1 and fin > sin2,
         f"capítulos: {sin1} y {sin2} con datos móviles, {fin} al volver el wifi")


# ---------- el recorrido ----------

def recorrido():
    adb("logcat -G 16M")
    adb("logcat -c")
    adb(f"shell pm grant {PKG} android.permission.POST_NOTIFICATIONS")
    # Que los avisos de «X no responde» de otras apps del móvil simulado no tapen PodCarp
    # (los cierres de PodCarp se siguen detectando por el registro y los toques al azar).
    adb("shell settings put global hide_error_dialogs 1")

    # 1. Arranque
    t = abrir_app(12)
    metricas["arranque_ms"] = t
    paso("Arrancar la app", app_viva(), f"tardó {t} ms en abrir" if t else "")
    captura("Inicio nada más abrir")
    desliza_arriba()
    captura("Inicio, deslizando hacia abajo")
    desliza_arriba()
    captura("Inicio, más abajo")

    # 2. Buscar un libro
    if pestana("Buscar"):
        ns = nodos()
        campo = next((n for n in ns if n["edit"] and n["b"][1] < 600), None)
        if campo:
            toca(campo)
            time.sleep(1)
            adb("shell input text Quijote")
            adb("shell input keyevent KEYCODE_ENTER")
            time.sleep(25)  # las fuentes online tardan
            cerrar_teclado()
            captura("Buscar «Quijote»")
            ns = nodos()
            chip = buscar("Lectura", ns) or buscar("Temática", ns)
            nav = buscar("Inicio", ns)
            arriba = chip["b"][3] + 30 if chip else 400
            abajo = nav["b"][1] - 200 if nav else 2000
            res = [n for n in ns if n["click"] and arriba < n["b"][1] < abajo and (n["b"][3] - n["b"][1]) > 80]
            paso("Buscar «Quijote» da resultados", bool(res), f"{len(res)} resultados en pantalla")
            if res:
                toca(res[0])
                time.sleep(6)
                captura("Ficha del primer libro encontrado")
                desliza_arriba()
                captura("Ficha del libro, capítulos")
                desliza_abajo()
                desliza_abajo()
                if toca_texto("Escuchar", 20) or toca_texto("Continuar", 20):
                    captura("Tras pulsar Escuchar (20 s después)")
                    paso("Reproducir un libro", app_viva(), "")
                    # abrir el reproductor grande desde el mini reproductor si no se abrió solo
                    if buscar("Marcador"):
                        captura("Reproductor")
                        if toca_texto("Dormir", 2):
                            captura("Temporizador de apagado")
                            atras()
                        atras()
                else:
                    paso("Reproducir un libro", False, "no apareció el botón Escuchar")
                for _ in range(5):
                    if buscar("Biblioteca") or not app_viva():
                        break
                    atras()
        else:
            paso("Buscar «Quijote» da resultados", False, "no se encontró la caja de búsqueda")

    corte_de_internet()

    # 3. Biblioteca y Ajustes
    if pestana("Biblioteca"):
        captura("Biblioteca")
    if pestana("Ajustes"):
        captura("Ajustes")
        desliza_arriba()
        captura("Ajustes, más abajo")
        desliza_arriba()
        if toca_texto("Buscar actualizaciones", 8):
            captura("Tras pulsar Buscar actualizaciones")
    pestana("Inicio")

    # 4. Letra grande (como la usan muchos mayores)
    adb("shell settings put system font_scale 1.3")
    adb(f"shell am force-stop {PKG}")
    abrir_app(10)
    captura("Inicio con letra grande")
    if pestana("Ajustes"):
        captura("Ajustes con letra grande")
    adb("shell settings put system font_scale 1.0")

    adb(f"shell am force-stop {PKG}")
    abrir_app(10)
    descargar_con_la_app_cerrada()

    # 5. Pantalla girada
    adb("shell settings put system accelerometer_rotation 0")
    adb("shell wm user-rotation lock 1")
    adb("shell settings put system user_rotation 1")
    girada = False
    for i in range(10):  # esperar a que el móvil termine de girar
        if i == 3:
            adb("emu rotate")  # orden directa al emulador, por si no hace caso a la anterior
        time.sleep(1.5)
        w, h = tamano_actual()
        if w > h:
            girada = True
            break
    time.sleep(2)
    captura("Pantalla girada (horizontal)")
    if girada and tamano_actual()[0] > tamano_actual()[1]:
        for _ in range(3):
            adb("emu rotate")
    adb("shell wm user-rotation lock 0")
    adb("shell settings put system user_rotation 0")
    time.sleep(3)
    paso("Girar la pantalla", app_viva() and girada, "" if girada else "el móvil simulado no llegó a girar")

    # 6. Sin internet
    adb("shell svc wifi disable")
    adb("shell svc data disable")
    adb(f"shell am force-stop {PKG}")
    abrir_app(12)
    captura("Inicio sin internet")
    if pestana("Buscar"):
        ns = nodos()
        campo = next((n for n in ns if n["edit"] and n["b"][1] < 600), None)
        if campo:
            toca(campo)
            time.sleep(1)
            adb("shell input keyevent KEYCODE_MOVE_END")
            for _ in range(20):
                adb("shell input keyevent KEYCODE_DEL")
            adb("shell input text Galdos")
            adb("shell input keyevent KEYCODE_ENTER")
            time.sleep(15)
            cerrar_teclado()
            captura("Buscar sin internet")
    paso("Usar la app sin internet", app_viva())
    encender_wifi()
    adb("shell svc data enable")
    time.sleep(5)

    # 7. Toques al azar (monkey): busca cierres inesperados
    adb(f"shell am force-stop {PKG}")
    abrir_app(8)
    out = adb(f"shell monkey -p {PKG} --pct-syskeys 0 --pct-appswitch 0 --throttle 300 -s 42 -v 1200", 600)
    with open(os.path.join(OUT, "toques_al_azar.txt"), "w") as f:
        f.write(out)
    crash = f"CRASH: {PKG}" in out or f"ANR in {PKG}" in out
    paso("1200 toques al azar", not crash, "la app se cerró o se colgó" if crash else "")
    adb("shell cmd statusbar collapse")
    abrir_app(5)
    captura("Pantalla tras los toques al azar")

    # 8. Memoria
    mem = adb(f"shell dumpsys meminfo {PKG}")
    m = re.search(r"TOTAL PSS:\s*(\d+)", mem) or re.search(r"TOTAL\s+(\d+)", mem)
    if m:
        metricas["memoria_mb"] = round(int(m.group(1)) / 1024)


def errores_del_registro():
    log = adb("logcat -d -v threadtime", 120)
    # Solo las líneas de la app (por su número de proceso) y los avisos de cierre que la nombran.
    propias = []
    for l in log.splitlines():
        c = l.split()
        if (len(c) > 4 and c[2] in pids) or (PKG in l and ("FATAL" in l or "ANR in" in l or "has died" in l or "Process:" in l)):
            propias.append(l)
    with open(os.path.join(OUT, "registro_app.txt"), "w") as f:
        f.write("\n".join(propias))
    graves = (" E ", " F ", "FATAL", "ANR in", "has died", "Exception", "Error")
    lineas = [l for l in propias if any(k in l for k in graves)]
    # quitar repetidos manteniendo el orden
    vistos, unicas = set(), []
    for l in lineas:
        clave = re.sub(r"^\S+ \S+\s+\d+\s+\d+ ", "", l)
        if clave not in vistos:
            vistos.add(clave)
            unicas.append(l)
    return unicas


def informe(errores):
    version = os.environ.get("VERSION", "?")
    fallos = [p for p in pasos if not p[1]]
    cierres = [e for e in errores if "FATAL EXCEPTION" in e or f"ANR in {PKG}" in e or "has died" in e]
    r = [f"# Informe automático del probador — PodCarp v{version}", ""]
    r.append(f"Fecha: {time.strftime('%Y-%m-%d %H:%M UTC', time.gmtime())}  ")
    r.append("Móvil simulado: Pixel 6, Android 14  ")
    if metricas.get("arranque_ms"):
        r.append(f"Tiempo de arranque: {metricas['arranque_ms']} ms  ")
    if metricas.get("memoria_mb"):
        r.append(f"Memoria usada al final: {metricas['memoria_mb']} MB  ")
    r += ["", f"**Resultado: {len(fallos)} pasos fallidos, {len(cierres)} cierres o cuelgues, {len(errores)} errores en el registro.**", ""]
    r.append("## Pasos")
    for nombre, ok, det in pasos:
        r.append(f"- {'✅' if ok else '❌'} {nombre}" + (f" — {det}" if det else ""))
    r += ["", "## Errores del registro de Android", ""]
    if errores:
        r.append("```")
        r += errores[:150]
        r.append("```")
    else:
        r.append("Ninguno.")
    r += ["", "## Capturas", ""]
    for archivo, desc in capturas:
        r.append(f"- `capturas/{archivo}` — {desc}")
    with open(os.path.join(OUT, "informe.md"), "w") as f:
        f.write("\n".join(r) + "\n")
    with open(os.path.join(OUT, "resumen.json"), "w") as f:
        json.dump({"version": version, "pasos": pasos, "metricas": metricas,
                   "errores": len(errores), "cierres": len(cierres)}, f, ensure_ascii=False, indent=1)


if __name__ == "__main__":
    try:
        recorrido()
    except Exception as e:  # el informe se escribe siempre
        paso("El recorrido se interrumpió", False, repr(e))
    try:
        errores = errores_del_registro()
    except Exception as e:
        errores = [f"(no se pudo leer el registro de Android: {e!r})"]
    informe(errores)
    print(open(os.path.join(OUT, "informe.md")).read())
