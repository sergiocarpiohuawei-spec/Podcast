// Catálogo unificado: busca a la vez en LibriVox, Internet Archive, Gutenberg y
// en tus carpetas, y junta los resultados quitando duplicados.

import 'dart:async';

import '../models/book.dart';
import '../models/themes.dart';
import '../sources/archive.dart';
import '../sources/gutenberg.dart';
import '../sources/librivox.dart';
import '../sources/net.dart';

class SearchResult {
  SearchResult(this.books, this.errors, {this.pending = const []});

  /// Fuentes que aún no han respondido.
  final List<String> pending;
  final List<Book> books;

  /// Fuentes que fallaron (sin Internet, servicio caído…), para avisar sin romper la búsqueda.
  final List<String> errors;
}

class Catalog {
  final librivox = LibriVoxSource();
  final archive = ArchiveSource();
  final gutenberg = GutenbergSource();

  /// Busca en todas las fuentes. Emite resultados según va respondiendo cada una
  /// (Gutenberg es lento y no debe hacer esperar a las demás). [pending] dice qué fuentes faltan.
  /// [themeId]: si no es null, solo libros de esa temática.
  Stream<SearchResult> search(String query, String lang, List<Book> localBooks, {String? themeId}) async* {
    final errors = <String>[];
    final q = _norm(query);
    final theme = themeById(themeId);
    bool inTheme(Book b) => theme == null || bookHasTheme(b, theme.id);
    final local = localBooks.where((b) => _norm('${b.title} ${b.author}').contains(q) && inTheme(b)).toList();
    // Orden de prioridad para los duplicados: LibriVox, Archive, Gutenberg.
    final names = ['LibriVox', 'Internet Archive', 'Gutenberg'];
    final lists = List<List<Book>?>.filled(3, null);
    // Archive filtra por tema en el servidor; LibriVox y Gutenberg se filtran aquí con sus géneros.
    final futures = [
      librivox.search(query, lang).then((l) => l.where(inTheme).toList()),
      archive.search(query, lang, themeTerms: theme?.archiveTerms),
      gutenberg.search(query, lang).then((l) => l.where(inTheme).toList()),
    ];

    final controller = StreamController<int>();
    var remaining = futures.length;
    for (var i = 0; i < futures.length; i++) {
      () async {
        try {
          lists[i] = await futures[i];
        } catch (_) {
          lists[i] = [];
          errors.add(names[i]);
        }
        controller.add(i);
        if (--remaining == 0) await controller.close();
      }();
    }
    yield SearchResult(local, errors, pending: names);
    await for (final _ in controller.stream) {
      final pending = [for (var i = 0; i < 3; i++) if (lists[i] == null) names[i]];
      yield SearchResult([...local, ...merge([for (final l in lists) l ?? <Book>[]])], List.of(errors), pending: pending);
    }
  }

  /// Junta listas quitando repetidos. El orden de las listas marca la prioridad
  /// (LibriVox primero, que tiene mejores datos).
  static List<Book> merge(List<List<Book>> lists) {
    final out = <Book>[];
    final archiveIds = <String>{};
    final keys = <String>{};
    for (final list in lists) {
      for (final b in list) {
        final key = '${_norm(b.title)}|${_norm(b.author.split(',').first).split(' ').lastOrNull ?? ''}';
        if (b.archiveId != null && archiveIds.contains(b.archiveId)) continue;
        if (keys.contains(key)) continue;
        if (b.archiveId != null) archiveIds.add(b.archiveId!);
        keys.add(key);
        out.add(b);
      }
    }
    return out;
  }

  /// Carga capítulos y descripción completa de un libro.
  Future<Book> details(Book b) async {
    switch (b.source) {
      case BookSource.local:
        return b;
      case BookSource.librivox:
        if (b.tracks != null && b.tracks!.isNotEmpty) return b;
        final full = await librivox.details(b.id.split(':').last);
        if (full != null && (full.tracks?.isNotEmpty ?? false)) return full;
        return b.archiveId != null ? archive.details(b) : b;
      case BookSource.archive:
        return archive.details(b);
      case BookSource.gutenberg:
        return gutenberg.details(b);
    }
  }

  /// Libros de una temática en el idioma elegido (los más escuchados primero).
  Future<List<Book>> byTheme(String themeId, String lang, {int page = 1}) async {
    final t = themeById(themeId);
    if (t == null) return [];
    return archive.byTheme(t.archiveTerms, lang, page: page);
  }

  /// Para «Descubrir»: más escuchados y recientes en el idioma elegido.
  Future<(List<Book>, List<Book>)> discover(String lang) async {
    final r = await Future.wait([
      archive.popular(lang).catchError((_) => <Book>[]),
      archive.recent(lang).catchError((_) => <Book>[]),
    ]);
    return (r[0], r[1]);
  }

  static String _norm(String s) {
    const from = 'áàäâãéèëêíìïîóòöôõúùüûñç';
    const to = 'aaaaaeeeeiiiiooooouuuunc';
    final lower = s.toLowerCase();
    final buf = StringBuffer();
    for (final ch in lower.split('')) {
      final i = from.indexOf(ch);
      buf.write(i >= 0 ? to[i] : ch);
    }
    return buf.toString().replaceAll(RegExp(r'[^a-z0-9 ]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
  }
}

/// Texto legible de la duración: «3 h 25 min».
String formatTotal(Duration? d) {
  if (d == null || d == Duration.zero) return '';
  final h = d.inHours, m = d.inMinutes % 60;
  return h > 0 ? '$h h $m min' : '$m min';
}

/// «12:05» o «1:02:03».
String formatClock(Duration d) {
  final h = d.inHours, m = d.inMinutes % 60, s = d.inSeconds % 60;
  String two(int n) => n.toString().padLeft(2, '0');
  return h > 0 ? '$h:${two(m)}:${two(s)}' : '$m:${two(s)}';
}

/// Nombre del idioma para mostrarlo.
String languageLabel(String code) => languages[code] ?? code;
