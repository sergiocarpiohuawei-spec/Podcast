// Ficha de un libro: portada desenfocada de fondo a pantalla completa (como CarpioTV),
// botones de escuchar, favorito y descargar, descripción y lista de capítulos.

import 'dart:ui';

import 'package:material_ui/material_ui.dart';

import '../models/book.dart';
import '../models/themes.dart';
import 'package:permission_handler/permission_handler.dart';

import '../services/app_state.dart';
import '../services/catalog.dart';
import '../services/db.dart';
import '../services/downloads.dart';
import 'bookmarks.dart';
import 'player_screen.dart';
import 'theme_screen.dart';
import 'theme.dart';
import 'widgets/common.dart';

class BookScreen extends StatefulWidget {
  const BookScreen({super.key, required this.book});
  final Book book;

  @override
  State<BookScreen> createState() => _BookScreenState();
}

class _BookScreenState extends State<BookScreen> {
  late Book book = widget.book;
  bool loading = true;
  String? error;
  bool favorite = false;
  Progress? progress;
  bool descExpanded = false;
  bool sizing = false; // calculando el tamaño antes de descargar
  Map<int, String> downloaded = {};

  @override
  void initState() {
    super.initState();
    _load();
    app.player.progressChanged.addListener(_refreshProgress);
    app.downloads.changed.addListener(_refreshDownloads);
  }

  @override
  void dispose() {
    app.player.progressChanged.removeListener(_refreshProgress);
    app.downloads.changed.removeListener(_refreshDownloads);
    super.dispose();
  }

  Future<void> _load() async {
    if (error != null) {
      setState(() {
        error = null;
        loading = true;
      });
    }
    favorite = await app.db.isFavorite(book.id);
    await _refreshProgress();
    try {
      final full = await app.details(book);
      if (!mounted) return;
      setState(() {
        book = full;
        loading = false;
      });
      await _refreshDownloads();
    } catch (e) {
      if (mounted) {
        setState(() {
          loading = false;
          error = 'No se pudieron cargar los capítulos. Comprueba la conexión.';
        });
      }
    }
  }

  Future<void> _refreshProgress() async {
    final p = await app.db.progress(book.id);
    if (mounted) setState(() => progress = p);
  }

  Future<void> _refreshDownloads() async {
    final d = await app.downloads.localFiles(book);
    if (mounted) setState(() => downloaded = d);
  }

  Future<void> _play({int? track}) async {
    if (book.isVoice) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Preparando la voz del móvil…'), duration: Duration(seconds: 3)));
    }
    try {
      await app.play(book, track: track);
      if (mounted) Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PlayerScreen()));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No se pudo reproducir este libro.')));
    }
  }

  Future<void> _download() async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => sizing = true);
    final size = await app.downloads.estimateSize(book);
    if (!mounted) return;
    setState(() => sizing = false);
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Descargar libro'),
        content: Text(size != null
            ? 'Ocupará unos ${formatBytes(size)} (${book.tracks?.length ?? 0} capítulos). ¿Descargar?'
            : 'No se pudo calcular el tamaño (${book.tracks?.length ?? 0} capítulos). ¿Descargar igualmente?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Descargar')),
        ],
      ),
    );
    if (ok != true) return;
    await Permission.notification.request(); // para ver el avance con la app cerrada
    messenger.showSnackBar(const SnackBar(content: Text('Descargando. Puedes cerrar la app: seguirá sola.')));
    final r = await app.downloads.download(book);
    if (!messenger.mounted) return;
    if (r == DownloadResult.done) {
      messenger.showSnackBar(SnackBar(content: Text('«${book.title}» descargado.')));
    } else if (r == DownloadResult.failed) {
      messenger.showSnackBar(const SnackBar(content: Text('No se pudo descargar todo. Pulsa Descargar para seguir.')));
    }
  }

  Future<void> _deleteDownload() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Borrar descarga'),
        content: const Text('Se borrará el audio guardado en el móvil. El punto por donde vas no se pierde.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Borrar')),
        ],
      ),
    );
    if (ok == true) await app.downloads.delete(book.id);
  }

  Future<void> _edit() async {
    final t = TextEditingController(text: book.title), a = TextEditingController(text: book.author);
    var theme = book.theme ?? '';
    // Temática que se pondría sola según la etiqueta «género» del audio.
    final auto = themesOf(Book(id: '', source: book.source, title: '', genres: book.genres));
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setD) => AlertDialog(
          title: const Text('Editar datos'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: t, decoration: const InputDecoration(labelText: 'Título')),
            TextField(controller: a, decoration: const InputDecoration(labelText: 'Autor')),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: theme,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Temática'),
              items: [
                DropdownMenuItem(
                  value: '',
                  child: Text(auto.isEmpty ? 'Automática (sin detectar)' : 'Automática (${auto.map((x) => x.name).join(', ')})',
                      overflow: TextOverflow.ellipsis),
                ),
                for (final th in bookThemes) DropdownMenuItem(value: th.id, child: Text(th.name)),
              ],
              onChanged: (v) => setD(() => theme = v ?? ''),
            ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Guardar')),
          ],
        ),
      ),
    );
    if (ok == true) {
      await app.editLocalBook(book, t.text.trim(), a.text.trim(), theme);
      setState(() {
        book.title = t.text.trim();
        book.author = a.text.trim();
        book.theme = theme.isEmpty ? null : theme;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tracks = book.tracks ?? [];
    // Capítulo por el que vas (null si no se ha empezado o si ese episodio ya no está).
    final at = progress == null || progress!.finished ? null : progress!.trackIn(book.tracks);
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.black.withValues(alpha: 0.25),
        foregroundColor: Colors.white,
        elevation: 0,
        shape: const Border(), // sin línea roja sobre la portada
        actions: [
          if (book.isLocal) IconButton(onPressed: _edit, icon: const Icon(Icons.edit), tooltip: 'Editar'),
          IconButton(
            tooltip: favorite ? 'Quitar de favoritos' : 'Añadir a favoritos',
            icon: Icon(favorite ? Icons.favorite : Icons.favorite_border, color: favorite ? accent : null),
            onPressed: () async {
              await app.toggleFavorite(book);
              setState(() => favorite = !favorite);
            },
          ),
        ],
      ),
      body: Stack(children: [
        // Fondo: portada desenfocada a pantalla completa.
        Positioned.fill(
          child: ImageFiltered(
            imageFilter: ImageFilter.blur(sigmaX: 30, sigmaY: 30),
            child: CoverImage(book),
          ),
        ),
        Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Colors.black.withValues(alpha: 0.35), cs.surfaceContainerLowest.withValues(alpha: 0.92), cs.surfaceContainerLowest],
                stops: const [0, 0.45, 0.8],
              ),
            ),
          ),
        ),
        // La lista empieza bajo la barra de arriba y se recorta ahí: al bajar,
        // los botones no pasan por debajo de la flecha, el corazón ni la hora.
        Positioned.fill(
          top: MediaQuery.paddingOf(context).top + kToolbarHeight,
          child: ClipRect(
            child: ListView(
          padding: const EdgeInsets.only(top: 8, bottom: 96),
          children: [
            Center(
              child: SizedBox(
                width: 200,
                height: 200,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Hero(tag: 'cover-${book.id}', child: CoverImage(book)),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Column(children: [
                Text(book.title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: Colors.white)),
                if (book.author.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(book.author, textAlign: TextAlign.center, style: const TextStyle(fontSize: 15, color: Colors.white70)),
                  ),
                const SizedBox(height: 8),
                Wrap(spacing: 6, alignment: WrapAlignment.center, children: [
                  Tag(book.source.label, color: Colors.black54),
                  if (formatTotal(book.totalTime).isNotEmpty) Tag(formatTotal(book.totalTime), color: Colors.black54),
                  if (tracks.isNotEmpty) Tag('${tracks.length} capítulos', color: Colors.black54),
                  if (downloaded.isNotEmpty && downloaded.length == tracks.length) const Tag('DESCARGADO', color: Color(0xFF2E7D32)),
                  if (progress?.finished ?? false) const Tag('✓ ESCUCHADO', color: Color(0xFF2E7D32)),
                ]),
                if (themesOf(book).isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Wrap(spacing: 6, runSpacing: 6, alignment: WrapAlignment.center, children: [
                      for (final th in themesOf(book))
                        ActionChip(
                          visualDensity: VisualDensity.compact,
                          label: Text(th.name, style: const TextStyle(fontSize: 12)),
                          onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ThemeScreen(themeId: th.id))),
                        ),
                    ]),
                  ),
              ]),
            ),
            const SizedBox(height: 16),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: _buttons(tracks, at),
            ),
            if (book.description?.isNotEmpty ?? false)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
                child: InkWell(
                  onTap: () => setState(() => descExpanded = !descExpanded),
                  child: Text(book.description!, maxLines: descExpanded ? null : 4,
                      overflow: descExpanded ? null : TextOverflow.ellipsis, style: TextStyle(color: cs.onSurface.withValues(alpha: 0.8))),
                ),
              ),
            ValueListenableBuilder(
              valueListenable: app.bookmarksChanged,
              builder: (_, _, _) => FutureBuilder(
                future: app.db.bookmarks(book.id),
                builder: (_, snap) => (snap.data?.isEmpty ?? true)
                    ? const SizedBox.shrink()
                    : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        const SectionTitle('Marcadores'),
                        BookmarkList(book: book, dense: true),
                      ]),
              ),
            ),
            const SectionTitle('Capítulos'),
            if (loading) const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
            if (error != null) Padding(
                padding: const EdgeInsets.all(20),
                child: Column(children: [
                  Text(error!, textAlign: TextAlign.center),
                  const SizedBox(height: 12),
                  FilledButton.icon(onPressed: _load, icon: const Icon(Icons.refresh), label: const Text('Reintentar')),
                ]),
              ),
            if (!loading && error == null && tracks.isEmpty)
              const Padding(padding: EdgeInsets.all(20), child: Text('Este libro no tiene audio disponible.')),
            ValueListenableBuilder(
              valueListenable: app.player.currentBook,
              builder: (_, current, _) => StreamBuilder<int?>(
                stream: app.player.player.currentIndexStream,
                builder: (_, snap) {
                  final playingIdx = current?.id == book.id ? snap.data : null;
                  return Column(children: [
                    for (var i = 0; i < tracks.length; i++)
                      ListTile(
                        dense: true,
                        leading: playingIdx == i
                            ? const Icon(Icons.graphic_eq, color: accent)
                            : Text('${i + 1}', style: TextStyle(color: cs.outline)),
                        title: Text(tracks[i].title, maxLines: 2, overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: playingIdx == i ? accent : null,
                                fontWeight: at == i ? FontWeight.bold : null)),
                        subtitle: at == i ? Text('Vas por ${formatClock(progress!.position)}') : null,
                        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                          if (downloaded.containsKey(i)) Icon(Icons.download_done, size: 16, color: cs.outline),
                          if (tracks[i].duration != null) Text(' ${formatClock(tracks[i].duration!)}', style: TextStyle(color: cs.outline, fontSize: 12)),
                        ]),
                        onTap: () => _play(track: i),
                      ),
                  ]);
                },
              ),
            ),
          ],
            ),
          ),
        ),
      ]),
    );
  }

  Widget _buttons(List<Track> tracks, int? at) {
    final dl = book.isLocal || book.isVoice // la voz se prepara sola mientras suena
        ? null
        : ValueListenableBuilder(
            valueListenable: app.downloads.active,
            builder: (_, active, _) {
              final p = active[book.id];
              if (p != null) {
                return OutlinedButton.icon(
                  onPressed: () => app.downloads.cancel(book.id),
                  icon: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(value: p.waiting ? null : p.progress, strokeWidth: 2)),
                  label: Text(p.label),
                );
              }
              if (sizing) {
                return OutlinedButton.icon(
                  onPressed: null,
                  icon: const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                  label: const Text('Calculando…'),
                );
              }
              final complete = tracks.isNotEmpty && downloaded.length == tracks.length;
              return OutlinedButton.icon(
                onPressed: tracks.isEmpty
                    ? null
                    : complete
                        ? _deleteDownload
                        : _download,
                icon: Icon(complete ? Icons.delete_outline : Icons.download),
                label: Text(complete ? 'Borrar descarga' : 'Descargar'),
              );
            },
          );
    return Row(children: [
      Expanded(
        child: FilledButton.icon(
          style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 14)),
          onPressed: tracks.isEmpty ? null : () => _play(),
          icon: const Icon(Icons.play_arrow),
          label: Text(at != null ? 'Continuar · cap. ${at + 1}' : 'Escuchar'),
        ),
      ),
      if (dl != null) ...[const SizedBox(width: 10), dl],
    ]);
  }
}
