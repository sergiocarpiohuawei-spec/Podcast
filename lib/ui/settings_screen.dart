// Ajustes: aspecto, idioma, reproductor, carpetas y actualizaciones.

import 'package:material_ui/material_ui.dart';

import '../services/app_state.dart';
import '../services/voice.dart' show VoiceInfo;
import '../services/updater.dart';
import 'home_screen.dart' show languageName, pickLanguage;
import 'theme.dart';
import 'widgets/common.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const AppBrand(), toolbarHeight: 60),
      body: ListView(children: [
        const UpdateSection(),
        const Divider(),
        const _Header('Aspecto'),
        ValueListenableBuilder(
          valueListenable: app.themeMode,
          builder: (_, mode, _) => ListTile(
            leading: const Icon(Icons.dark_mode_outlined),
            title: const Text('Tema'),
            subtitle: Text(const {ThemeMode.dark: 'Oscuro', ThemeMode.light: 'Claro', ThemeMode.system: 'Como el sistema'}[mode]!),
            onTap: () => _choose(context, 'Tema', {
              ThemeMode.dark: 'Oscuro',
              ThemeMode.light: 'Claro',
              ThemeMode.system: 'Como el sistema',
            }, mode, app.setTheme),
          ),
        ),
        ValueListenableBuilder(
          valueListenable: app.colorStyle,
          builder: (_, c, _) => ListTile(
            leading: const Icon(Icons.palette_outlined),
            title: const Text('Colores'),
            subtitle: Text(c == ColorStyle.podcarp ? 'PodCarp (rojo)' : 'Material You (fondo de pantalla)'),
            onTap: () => _choose(context, 'Colores', {
              ColorStyle.podcarp: 'PodCarp (rojo)',
              ColorStyle.materialYou: 'Material You (fondo de pantalla)',
            }, c, app.setColorStyle),
          ),
        ),
        const _Header('Libros'),
        ValueListenableBuilder(
          valueListenable: app.language,
          builder: (_, lang, _) => ListTile(
            leading: const Icon(Icons.translate),
            title: const Text('Idioma de los libros'),
            subtitle: Text(languageName(lang)),
            onTap: () => pickLanguage(context),
          ),
        ),
        const _Header('Voz del móvil'),
        const _VoiceSection(),
        const _Header('Reproductor'),
        StatefulBuilder(
          builder: (context, setState) => Column(children: [
            ListTile(
              leading: const Icon(Icons.replay),
              title: const Text('Botón atrás'),
              subtitle: Text('${app.player.skipBackSeconds} segundos'),
              onTap: () => _choose(context, 'Botón atrás', {for (final s in [5, 10, 15, 30, 60]) s: '$s segundos'},
                  app.player.skipBackSeconds, (v) async {
                await app.setSkip(back: v);
                setState(() {});
              }),
            ),
            ListTile(
              leading: const Icon(Icons.refresh),
              title: const Text('Botón adelante'),
              subtitle: Text('${app.player.skipForwardSeconds} segundos'),
              onTap: () => _choose(context, 'Botón adelante', {for (final s in [10, 15, 30, 60, 90]) s: '$s segundos'},
                  app.player.skipForwardSeconds, (v) async {
                await app.setSkip(forward: v);
                setState(() {});
              }),
            ),
          ]),
        ),
        ValueListenableBuilder(
          valueListenable: app.rewindOnResume,
          builder: (_, v, _) => SwitchListTile(
            secondary: const Icon(Icons.history),
            title: const Text('Retroceder tras una pausa'),
            subtitle: const Text('Al volver después de un rato, repite unos segundos (de 10 a 30) para coger el hilo.'),
            value: v,
            onChanged: app.setRewindOnResume,
          ),
        ),
        const ListTile(
          leading: Icon(Icons.headphones),
          title: Text('Auriculares Bluetooth'),
          subtitle: Text('1 toque: play/pausa · 2 toques: adelante · 3 toques: atrás.\nAl desconectarlos se pausa.'),
        ),
        const _Header('Descargas'),
        ValueListenableBuilder(
          valueListenable: app.wifiOnly,
          builder: (_, v, _) => SwitchListTile(
            secondary: const Icon(Icons.wifi),
            title: const Text('Descargar solo con wifi'),
            subtitle: Text(v ? 'No gasta datos: si no hay wifi, espera a que vuelva.' : 'También con datos móviles.'),
            value: v,
            onChanged: app.setWifiOnly,
          ),
        ),
        const _Header('Carpetas de audiolibros'),
        ValueListenableBuilder<List<String>>(
          valueListenable: app.folders,
          builder: (context, folders, _) => Column(children: [
            for (final f in folders)
              ListTile(
                leading: const Icon(Icons.folder_outlined),
                title: Text(f.split('/').last),
                subtitle: Text(f, maxLines: 1, overflow: TextOverflow.ellipsis),
                trailing: IconButton(icon: const Icon(Icons.delete_outline), tooltip: 'Quitar', onPressed: () => app.removeFolder(f)),
              ),
            ListTile(
              leading: const Icon(Icons.create_new_folder_outlined, color: accent),
              title: const Text('Añadir carpeta'),
              onTap: () async {
                final err = await app.addFolder();
                if (err != null && context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
              },
            ),
          ]),
        ),
        const _Header('Acerca de'),
        const ListTile(
          leading: Icon(Icons.info_outline),
          title: Text('Fuentes'),
          subtitle: Text('Audiolibros de dominio público de LibriVox, Internet Archive y Project Gutenberg, y podcasts '
              'de audiolibros del catálogo de Apple. Gracias a sus voluntarios.'),
        ),
        const SizedBox(height: 24),
      ]),
    );
  }

  Future<void> _choose<T>(BuildContext context, String title, Map<T, String> options, T current, Future<void> Function(T) onPick) async {
    final v = await showOptions<T>(context, title, (c) => [
          for (final e in options.entries)
            ListTile(
              title: Text(e.value),
              trailing: e.key == current ? const Icon(Icons.check, color: accent) : null,
              onTap: () => Navigator.pop(c, e.key),
            ),
    ]);
    if (v != null) await onPick(v);
  }
}

class _Header extends StatelessWidget {
  const _Header(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
        child: Text(text.toUpperCase(), style: const TextStyle(color: accent, fontSize: 12, fontWeight: FontWeight.bold, letterSpacing: 1)),
      );
}

/// Buscar actualizaciones: descarga el APK desde GitHub e instala (como CarpioTV).
class UpdateSection extends StatefulWidget {
  const UpdateSection({super.key});
  @override
  State<UpdateSection> createState() => _UpdateSectionState();
}

class _UpdateSectionState extends State<UpdateSection> {
  String? msg;
  UpdateInfo? info;
  double? prog;

  @override
  void initState() {
    super.initState();
    // Si al abrir la app ya se detectó una versión nueva, se muestra directamente.
    _show();
    app.updateAvailable.addListener(_refresh);
  }

  @override
  void dispose() {
    app.updateAvailable.removeListener(_refresh);
    super.dispose();
  }

  void _show() {
    final u = app.updateAvailable.value;
    if (u == null) return;
    info = u;
    msg = 'Nueva versión v${u.versionName} disponible.\n\nNovedades:\n${u.notes}';
  }

  void _refresh() {
    if (mounted) setState(_show);
  }

  Future<void> _check() async {
    setState(() {
      msg = 'Buscando…';
      info = null;
    });
    try {
      final u = await app.updater.check();
      if (!mounted) return;
      if (u.versionCode > app.updater.currentCode) {
        app.updateAvailable.value = u;
        _refresh();
      } else {
        setState(() => msg = 'Ya tienes la última versión.');
      }
    } catch (_) {
      if (mounted) setState(() => msg = 'No se pudo comprobar. Mira si tienes internet y vuelve a intentarlo.');
    }
  }

  Future<void> _install() async {
    setState(() => prog = 0);
    try {
      await app.updater.downloadAndInstall((p) {
        if (mounted) setState(() => prog = p);
      });
      if (!mounted) return;
      setState(() {
        msg = 'Pulsa Instalar en la ventana de Android.';
        prog = null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        msg = 'No se pudo descargar la actualización. Mira si tienes internet y vuelve a intentarlo.';
        prog = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Text('Actualizaciones', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          if (info != null) ...[const SizedBox(width: 8), const Tag('NUEVA')],
        ]),
        Text('Versión instalada: v${app.updater.currentName}', style: TextStyle(fontSize: 12, color: cs.outline)),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: prog == null ? _check : null,
          icon: const Icon(Icons.system_update),
          label: const Text('Buscar actualizaciones'),
          style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(44)),
        ),
        if (info != null) ...[
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: prog == null ? _install : null,
            icon: const Icon(Icons.download),
            label: const Text('Descargar e instalar'),
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(44)),
          ),
        ],
        if (prog != null) Padding(padding: const EdgeInsets.only(top: 8), child: LinearProgressIndicator(value: prog)),
        if (msg != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(msg!, style: TextStyle(fontSize: 13, color: cs.secondary))),
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text('Si es la primera vez, Android pedirá permitir instalar apps desde PodCarp.',
              style: TextStyle(fontSize: 12, color: cs.outline)),
        ),
      ]),
    );
  }
}

/// Voz de Android para los libros en texto: elegirla, probarla y descargar voces mejores.
class _VoiceSection extends StatefulWidget {
  const _VoiceSection();
  @override
  State<_VoiceSection> createState() => _VoiceSectionState();
}

class _VoiceSectionState extends State<_VoiceSection> {
  String? _label;

  @override
  void initState() {
    super.initState();
    _loadLabel();
  }

  Future<void> _loadLabel() async {
    final name = app.player.voice.voiceName;
    if (name == null) {
      setState(() => _label = null);
      return;
    }
    try {
      final v = (await app.player.voice.voices(app.language.value)).where((v) => v.name == name).firstOrNull;
      if (mounted) setState(() => _label = v?.label ?? name);
    } catch (_) {}
  }

  Future<void> _pick() async {
    final voices = await app.player.voice.voices(app.language.value).catchError((_) => <VoiceInfo>[]);
    if (!mounted) return;
    final current = app.player.voice.voiceName;
    final picked = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (c) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(c).size.height * 0.75),
          child: ListView(shrinkWrap: true, children: [
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('Voz de lectura', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            ),
            if (voices.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: Text('No hay voces de este idioma instaladas. Descárgalas con «Descargar voces más naturales».'),
              ),
            ListTile(
              leading: const Icon(Icons.phone_android),
              title: const Text('La voz del sistema'),
              trailing: current == null ? const Icon(Icons.check, color: accent) : null,
              onTap: () => Navigator.pop(c, ''),
            ),
            for (final v in voices)
              ListTile(
                leading: IconButton(
                  icon: const Icon(Icons.play_circle_outline),
                  tooltip: 'Probar',
                  onPressed: () async {
                    final old = app.player.voice.voiceName;
                    app.player.voice.voiceName = v.name;
                    await app.player.voice.sample(app.language.value);
                    app.player.voice.voiceName = old;
                  },
                ),
                title: Text(v.label),
                trailing: current == v.name ? const Icon(Icons.check, color: accent) : null,
                onTap: () => Navigator.pop(c, v.name),
              ),
          ]),
        ),
      ),
    );
    await app.player.voice.stopSample();
    if (picked == null) return;
    await app.setVoice(picked.isEmpty ? null : picked);
    await _loadLabel();
  }

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      ListTile(
        leading: const Icon(Icons.record_voice_over_outlined),
        title: const Text('Voz de lectura'),
        subtitle: Text(_label ?? 'La voz del sistema'),
        onTap: _pick,
      ),
      ListTile(
        leading: const Icon(Icons.download_for_offline_outlined, color: accent),
        title: const Text('Descargar voces más naturales'),
        subtitle: const Text('Abre los ajustes de voz de Android. En «Servicios de voz de Google» › Instalar datos de voz › '
            'Español (España) puedes descargar voces nuevas, menos metálicas. Luego elígela aquí arriba.'),
        isThreeLine: true,
        onTap: () => app.player.voice.openSystemSettings(),
      ),
    ]);
  }
}
