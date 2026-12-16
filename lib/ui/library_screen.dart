// Biblioteca: tus carpetas, descargas y favoritos.

import 'package:material_ui/material_ui.dart';

import '../models/book.dart';
import '../services/app_state.dart';
import '../services/db.dart';
import '../services/downloads.dart';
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
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Biblioteca'),
          actions: [
            IconButton(icon: const Icon(Icons.create_new_folder_outlined), tooltip: 'Añadir carpeta', onPressed: _addFolder),
            IconButton(icon: const Icon(Icons.refresh), tooltip: 'Volver a escanear', onPressed: app.rescan),
          ],
          bottom: const TabBar(tabs: [Tab(text: 'Mis carpetas'), Tab(text: 'Descargas'), Tab(text: 'Favoritos')]),
        ),
        body: TabBarView(children: [_local(), _downloads(), _favorites()]),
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
            return RefreshIndicator(
              onRefresh: app.rescan,
              child: BookGrid(books: books, progress: progress),
            );
          },
        ),
      ),
    ]);
  }

  Widget _downloads() {
    return ValueListenableBuilder<Map<String, double>>(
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
                    ? LinearProgressIndicator(value: p)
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
