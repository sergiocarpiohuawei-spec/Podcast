// Biblioteca: tus carpetas, descargas y favoritos.

import 'package:material_ui/material_ui.dart';

import '../models/book.dart';
import '../models/themes.dart';
import '../services/app_state.dart';
import '../services/db.dart';
import '../services/downloads.dart';
import 'theme_icons.dart';
import 'widgets/common.dart';

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key});
  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  Map<String, Progress> progress = {};
  List<Book> favs = [];
  List<Map<String, Object?>> downloads = [];

  /// Filtro de temática en «Mis carpetas»: null = todas, '' = sin temática.
  String? themeFilter;

  @override
  void initState() {
    super.initState();
    _load();
    app.player.progressChanged.addListener(_load);
    app.favoritesChanged.addListener(_load);
    app.downloads.changed.addListener(_load);
  }

  @override
  void dispose() {
    app.player.progressChanged.removeListener(_load);
    app.favoritesChanged.removeListener(_load);
    app.downloads.changed.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final p = await app.db.allProgress();
    final f = await app.db.favorites();
    final d = await app.db.downloads();
    if (mounted) {
      setState(() {
        progress = p;
        favs = f;
        downloads = d;
      });
    }
  }

  Future<void> _addFolder() async {
    final err = await app.addFolder();
    if (err != null && mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
  }

  @override
  Widget build(BuildContext context) {
    // Se abre en «Mis carpetas» solo si tienes carpetas; si no, en Favoritos.
    return DefaultTabController(
      length: 3,
      initialIndex: app.folders.value.isEmpty ? 0 : 2,
      child: Scaffold(
        appBar: AppBar(
          title: const AppBrand(),
          toolbarHeight: 60,
          centerTitle: false,
          actions: [
            IconButton(icon: const Icon(Icons.create_new_folder_outlined), tooltip: 'Añadir carpeta', onPressed: _addFolder),
            IconButton(icon: const Icon(Icons.refresh), tooltip: 'Volver a escanear', onPressed: app.rescan),
          ],
          bottom: const TabBar(tabs: [Tab(text: 'Favoritos'), Tab(text: 'Descargas'), Tab(text: 'Mis carpetas')]),
        ),
        body: TabBarView(children: [_favorites(), _downloads(), _local()]),
      ),
    );
  }

  Widget _local() {
    return Column(children: [
      ValueListenableBuilder<String?>(
        valueListenable: app.scanning,
        builder: (_, s, _) => s == null
            ? const SizedBox.shrink()
            : Column(children: [
                const LinearProgressIndicator(),
                Padding(padding: const EdgeInsets.all(6), child: Text('Leyendo: $s', style: const TextStyle(fontSize: 12), maxLines: 1)),
              ]),
      ),
      Expanded(
        child: ValueListenableBuilder<List<Book>>(
          valueListenable: app.localBooks,
          builder: (_, books, _) {
            if (books.isEmpty) {
              return EmptyMessage(
                Icons.folder_open,
                app.folders.value.isEmpty
                    ? 'Añade la carpeta donde guardas tus audiolibros.\nCada subcarpeta se toma como un libro.'
                    : 'No se encontraron audiolibros en tus carpetas.',
                action: FilledButton.icon(onPressed: _addFolder, icon: const Icon(Icons.create_new_folder), label: const Text('Añadir carpeta')),
              );
            }
            // Temáticas presentes en tus libros, con cuántos hay de cada una.
            final counts = <String, int>{};
            var none = 0;
            for (final b in books) {
              final ts = themesOf(b);
              if (ts.isEmpty) none++;
              for (final t in ts) {
                counts[t.id] = (counts[t.id] ?? 0) + 1;
              }
            }
            final shown = themeFilter == null
                ? books
                : themeFilter!.isEmpty
                    ? books.where((b) => themesOf(b).isEmpty).toList()
                    : books.where((b) => bookHasTheme(b, themeFilter!)).toList();
            Widget chip(String? id, String label, int n, IconData? icon) => Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    avatar: icon == null ? null : Icon(icon, size: 16),
                    label: Text('$label ($n)'),
                    selected: themeFilter == id,
                    onSelected: (_) => setState(() => themeFilter = id),
                  ),
                );
            return Column(children: [
              if (counts.isNotEmpty)
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                  child: Row(children: [
                    chip(null, 'Todos', books.length, null),
                    for (final t in bookThemes)
                      if (counts.containsKey(t.id)) chip(t.id, t.name, counts[t.id]!, themeIcon(t.id)),
                    if (none > 0) chip('', 'Sin temática', none, Icons.help_outline),
                  ]),
                ),
              Expanded(
                child: RefreshIndicator(
                  onRefresh: app.rescan,
                  child: BookGrid(books: shown, progress: progress),
                ),
              ),
            ]);
          },
        ),
      ),
    ]);
  }

  Widget _downloads() {
    return ValueListenableBuilder<Map<String, DownloadState>>(
      valueListenable: app.downloads.active,
      builder: (_, active, _) {
        if (downloads.isEmpty && active.isEmpty) {
          return const EmptyMessage(Icons.download_for_offline_outlined, 'Aquí aparecen los libros que descargues para escuchar sin conexión.');
        }
        final total = downloads.fold<int>(0, (s, d) => s + ((d['bytes'] as int?) ?? 0));
        return ListView(children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text('Ocupan ${formatBytes(total)} en el móvil', style: const TextStyle(fontWeight: FontWeight.w600)),
          ),
          for (final d in downloads)
            Builder(builder: (context) {
              final b = Book.decode(d['json'] as String);
              final p = active[b.id];
              final done = d['done'] as int, all = d['total'] as int;
              return ListTile(
                leading: ClipRRect(borderRadius: BorderRadius.circular(6), child: SizedBox(width: 48, height: 48, child: CoverImage(b))),
                title: Text(b.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: p != null
                    ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(p.waiting ? (app.wifiOnly.value ? 'En espera de wifi o de su turno' : 'En espera') : 'Descargando · ${p.label}'),
                        const SizedBox(height: 4),
                        LinearProgressIndicator(value: p.progress),
                      ])
                    : Text('${formatBytes((d['bytes'] as int?) ?? 0)} · ${done == all ? 'completo' : '$done de $all capítulos'}'),
                trailing: IconButton(
                  icon: Icon(p != null ? Icons.close : Icons.delete_outline),
                  tooltip: p != null ? 'Cancelar' : 'Borrar',
                  onPressed: () => p != null ? app.downloads.cancel(b.id) : _confirmDelete(b),
                ),
                onTap: () => openBook(context, b),
              );
            }),
        ]);
      },
    );
  }

  Future<void> _confirmDelete(Book b) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Borrar descarga'),
        content: Text('¿Borrar «${b.title}» del móvil? Podrás seguir escuchándolo online.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Borrar')),
        ],
      ),
    );
    if (ok == true) await app.downloads.delete(b.id);
  }

  Widget _favorites() => favs.isEmpty
      ? const EmptyMessage(Icons.favorite_border, 'Pulsa el corazón en la ficha de un libro para guardarlo aquí.')
      : BookGrid(books: favs, progress: progress);
}
