// Piezas reutilizables: marca (logo + «PodCarp»), portadas con etiquetas y rejilla de libros.

import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../models/book.dart';
import '../../services/app_state.dart';
import '../../services/db.dart';
import '../book_screen.dart';
import '../theme.dart';

/// Logo + «Pod» blanco + «Carp» rojo, con la versión debajo a la derecha (como CarpioTV).
class AppBrand extends StatelessWidget {
  const AppBrand({super.key, this.showVersion = true});
  final bool showVersion;

  @override
  Widget build(BuildContext context) {
    final onSurface = Theme.of(context).colorScheme.onSurface;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Row(mainAxisSize: MainAxisSize.min, children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(7),
            child: Image.asset('assets/logo.png', width: 32, height: 32),
          ),
          const SizedBox(width: 8),
          Text('Pod', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 20, color: onSurface)),
          const Text('Carp', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 20, color: accent)),
        ]),
        if (showVersion)
          Text('v${app.updater.currentName}', style: TextStyle(fontSize: 10, color: onSurface.withValues(alpha: 0.5))),
      ],
    );
  }
}

/// Imagen de portada: de Internet, del móvil, o un marcador con la inicial.
class CoverImage extends StatelessWidget {
  const CoverImage(this.book, {super.key, this.fit = BoxFit.cover});
  final Book book;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    final url = book.coverUrl;
    final placeholder = _Placeholder(book);
    if (url == null || url.isEmpty) return placeholder;
    if (url.startsWith('http')) {
      return Image.network(url, fit: fit, errorBuilder: (_, _, _) => placeholder,
          loadingBuilder: (c, child, p) => p == null ? child : placeholder);
    }
    return Image.file(File(url), fit: fit, errorBuilder: (_, _, _) => placeholder);
  }
}

class _Placeholder extends StatelessWidget {
  const _Placeholder(this.book);
  final Book book;
  @override
  Widget build(BuildContext context) {
    // Colores del estilo Carpio: grises oscuros con detalle rojo.
    const colors = [Color(0xFF22252D), Color(0xFF1C1F27), Color(0xFF2A1F22), Color(0xFF262A33)];
    return Container(
      color: colors[book.title.hashCode.abs() % colors.length],
      padding: const EdgeInsets.all(8),
      alignment: Alignment.center,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Icon(Icons.headphones, color: accent, size: 22),
        const SizedBox(height: 6),
        Flexible(
          child: Text(book.title, textAlign: TextAlign.center, maxLines: 3, overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.bold, fontSize: 13)),
        ),
      ]),
    );
  }
}

/// Portada con etiquetas: NUEVO, ✓ ESCUCHADO, % escuchado y la fuente.
class BookCard extends StatelessWidget {
  const BookCard(this.book, {super.key, this.progress, this.onLongPress, this.showSource = true});
  final Book book;
  final Progress? progress;
  final VoidCallback? onLongPress;
  final bool showSource;

  @override
  Widget build(BuildContext context) {
    final isNew = book.addedAt != null && DateTime.now().difference(book.addedAt!).inDays < 30 && progress == null;
    final finished = progress?.finished ?? false;
    final frac = progress?.fraction ?? 0;
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () => openBook(context, book),
      onLongPress: onLongPress,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        AspectRatio(
          aspectRatio: 1,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Stack(fit: StackFit.expand, children: [
              Hero(tag: 'cover-${book.id}', child: CoverImage(book)),
              if (finished) Container(color: Colors.black45),
              Positioned(
                top: 4,
                left: 4,
                child: Wrap(spacing: 4, children: [
                  if (finished) const Tag('✓ ESCUCHADO', color: Color(0xFF2E7D32)),
                  if (isNew) const Tag('NUEVO'),
                ]),
              ),
              if (showSource)
                Positioned(bottom: frac > 0 && !finished ? 8 : 4, right: 4, child: Tag(book.source.label, color: Colors.black87)),
              if (frac > 0 && !finished)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: LinearProgressIndicator(value: frac, minHeight: 4, color: accent, backgroundColor: Colors.black54),
                ),
            ]),
          ),
        ),
        const SizedBox(height: 4),
        Text(book.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
        if (book.author.isNotEmpty)
          Text(book.author, maxLines: 1, overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11, color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.6))),
      ]),
    );
  }
}

/// Etiqueta pequeña sobre las portadas.
class Tag extends StatelessWidget {
  const Tag(this.text, {super.key, this.color = accent});
  final String text;
  final Color color;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(4)),
        child: Text(text, style: const TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.bold)),
      );
}

/// Rejilla de portadas: 3 por fila en vertical (como CarpioTV en el móvil).
class BookGrid extends StatelessWidget {
  const BookGrid({super.key, required this.books, this.progress = const {}, this.onLongPress, this.shrinkWrap = false});
  final List<Book> books;
  final Map<String, Progress> progress;
  final void Function(Book)? onLongPress;
  final bool shrinkWrap;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final perRow = width > 900 ? 6 : (width > 600 ? 5 : 3);
    return GridView.builder(
      shrinkWrap: shrinkWrap,
      physics: shrinkWrap ? const NeverScrollableScrollPhysics() : null,
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: perRow,
        crossAxisSpacing: 10,
        mainAxisSpacing: 12,
        childAspectRatio: 0.62,
      ),
      itemCount: books.length,
      itemBuilder: (_, i) => BookCard(books[i],
          progress: progress[books[i].id], onLongPress: onLongPress == null ? null : () => onLongPress!(books[i])),
    );
  }
}

/// Abre la ficha de un libro.
void openBook(BuildContext context, Book book) {
  Navigator.of(context).push(MaterialPageRoute(builder: (_) => BookScreen(book: book)));
}

/// Título de sección («Continuar escuchando», «Favoritos»…).
class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 8, 4),
        child: Row(children: [
          Expanded(child: Text(text, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold))),
          ?trailing,
        ]),
      );
}

/// Mensaje centrado para listas vacías o errores.
class EmptyMessage extends StatelessWidget {
  const EmptyMessage(this.icon, this.text, {super.key, this.action});
  final IconData icon;
  final String text;
  final Widget? action;
  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 56, color: Theme.of(context).colorScheme.outline),
            const SizedBox(height: 12),
            Text(text, textAlign: TextAlign.center),
            if (action != null) ...[const SizedBox(height: 16), action!],
          ]),
        ),
      );
}

/// Panel de opciones que sube desde abajo. Se puede deslizar si no cabe
/// (pantallas pequeñas o letra grande).
Future<T?> showOptions<T>(BuildContext context, String title, List<Widget> Function(BuildContext) options) =>
    showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (c) => SafeArea(
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Padding(padding: const EdgeInsets.all(16), child: Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold))),
            ...options(c),
          ]),
        ),
      ),
    );
