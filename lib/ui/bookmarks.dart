// Marcadores: guardar el punto actual con nota opcional y la lista para saltar a ellos.

import 'package:material_ui/material_ui.dart';

import '../models/book.dart';
import '../services/app_state.dart';
import '../services/catalog.dart';
import '../services/db.dart';
import 'theme.dart';

/// Guarda un marcador donde vas y ofrece escribir una nota (se puede dejar vacía).
Future<void> addBookmarkFlow(BuildContext context) async {
  final h = app.player;
  final i = h.player.currentIndex;
  final pos = h.player.position;
  final id = await app.addBookmarkHere('');
  if (id == null || !context.mounted) return;
  final ctrl = TextEditingController();
  final note = await showDialog<String>(
    context: context,
    builder: (c) => AlertDialog(
      icon: const Icon(Icons.bookmark_added, color: accent),
      title: Text('Marcador en cap. ${(i ?? 0) + 1} · ${formatClock(pos)}'),
      content: TextField(
        controller: ctrl,
        autofocus: true,
        maxLines: 3,
        minLines: 1,
        textCapitalization: TextCapitalization.sentences,
        decoration: const InputDecoration(hintText: 'Nota (opcional)'),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('Sin nota')),
        FilledButton(onPressed: () => Navigator.pop(c, ctrl.text.trim()), child: const Text('Guardar')),
      ],
    ),
  );
  if (note != null && note.isNotEmpty) {
    await app.db.updateBookmarkNote(id, note);
    app.bookmarksChanged.value++;
  }
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Marcador guardado'), duration: Duration(seconds: 2)));
  }
}

/// Lista de marcadores de un libro. Tocar = saltar; menú = editar nota o borrar.
class BookmarkList extends StatefulWidget {
  const BookmarkList({super.key, required this.book, this.maxItems, this.onOpen, this.dense = false});
  final Book book;

  /// Si se indica, se muestran como mucho estos y un botón «Ver todos».
  final int? maxItems;
  final VoidCallback? onOpen;
  final bool dense;

  @override
  State<BookmarkList> createState() => _BookmarkListState();
}

class _BookmarkListState extends State<BookmarkList> {
  List<Bookmark> items = [];

  @override
  void initState() {
    super.initState();
    _load();
    app.bookmarksChanged.addListener(_load);
  }

  @override
  void didUpdateWidget(BookmarkList old) {
    super.didUpdateWidget(old);
    if (old.book.id != widget.book.id) _load();
  }

  @override
  void dispose() {
    app.bookmarksChanged.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final l = await app.db.bookmarks(widget.book.id);
    if (mounted) setState(() => items = l);
  }

  String _trackTitle(Bookmark b) {
    final t = widget.book.tracks ?? b.book.tracks ?? const <Track>[];
    return b.track < t.length ? t[b.track].title : '';
  }

  Future<void> _edit(Bookmark b) async {
    final ctrl = TextEditingController(text: b.note);
    final note = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Nota del marcador'),
        content: TextField(controller: ctrl, autofocus: true, maxLines: 3, minLines: 1, textCapitalization: TextCapitalization.sentences),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(c, ctrl.text.trim()), child: const Text('Guardar')),
        ],
      ),
    );
    if (note != null) {
      await app.db.updateBookmarkNote(b.id, note);
      app.bookmarksChanged.value++;
    }
  }

  Future<void> _delete(Bookmark b) async {
    await app.db.deleteBookmark(b.id);
    app.bookmarksChanged.value++;
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: const Text('Marcador borrado'),
      action: SnackBarAction(
        label: 'Deshacer',
        onPressed: () async {
          await app.db.addBookmark(b.book, b.track, b.position, b.note);
          app.bookmarksChanged.value++;
        },
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    final shown = widget.maxItems == null ? items : items.take(widget.maxItems!).toList();
    final cs = Theme.of(context).colorScheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final b in shown)
        ListTile(
          dense: widget.dense,
          leading: const Icon(Icons.bookmark, color: accent),
          title: Text(
            'Cap. ${b.track + 1} · ${formatClock(b.position)}${b.note.isNotEmpty ? ' — «${b.note}»' : ''}',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: _trackTitle(b).isEmpty ? null : Text(_trackTitle(b), maxLines: 1, overflow: TextOverflow.ellipsis,
              style: TextStyle(color: cs.onSurface.withValues(alpha: 0.6))),
          onTap: () {
            app.playAt(widget.book, b.track, b.position);
            widget.onOpen?.call();
          },
          trailing: PopupMenuButton<String>(
            onSelected: (v) => v == 'edit' ? _edit(b) : _delete(b),
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'edit', child: Text('Editar nota')),
              PopupMenuItem(value: 'delete', child: Text('Borrar')),
            ],
          ),
        ),
      if (widget.maxItems != null && items.length > widget.maxItems!)
        TextButton(onPressed: () => showBookmarksSheet(context, widget.book), child: Text('Ver los ${items.length} marcadores')),
    ]);
  }
}

/// Hoja con todos los marcadores de un libro.
void showBookmarksSheet(BuildContext context, Book book) {
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    builder: (c) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.6,
      builder: (_, scroll) => ListView(controller: scroll, children: [
        const Padding(padding: EdgeInsets.all(16), child: Text('Marcadores', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold))),
        BookmarkList(book: book, onOpen: () => Navigator.pop(c)),
      ]),
    ),
  );
}
