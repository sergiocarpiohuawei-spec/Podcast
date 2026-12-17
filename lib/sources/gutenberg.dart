// Project Gutenberg: solo los audiolibros grabados por personas.
// Catálogo vía Gutendex (https://gutendex.com), una API pública sobre Gutenberg.
// Ojo: hay pocos audiolibros y casi todos en inglés.

import '../models/book.dart';
import 'archive.dart' show naturalCompare;
import 'net.dart';

class GutenbergSource {
  static final _audioExt = RegExp(r'\.(mp3|ogg|m4a|m4b|spx)$', caseSensitive: false);

  Future<List<Book>> search(String query, String lang) async {
    final q = query.trim();
    if (q.isEmpty) return [];
    final url = Uri.parse('https://gutendex.com/books/').replace(queryParameters: {
      'search': q,
      'mime_type': 'audio/',
      if (lang != 'all') 'languages': lang,
    });
    // Gutendex es lento (a veces más de 40 s).
    final data = await getJson(url, timeout: const Duration(seconds: 70));
    final results = ((data?['results'] as List?) ?? []).cast<Map>();
    return [for (final r in results) _parse(r)];
  }

  Book _parse(Map r) {
    final formats = Map<String, dynamic>.from((r['formats'] as Map?) ?? {});
    final authors = ((r['authors'] as List?) ?? [])
        .map((a) => _flipName((a as Map)['name']?.toString() ?? ''))
        .join(', ');
    final audio = [
      for (final e in formats.entries)
        if (e.key.startsWith('audio/') && _audioExt.hasMatch(e.value.toString())) e.value.toString(),
    ]..sort(naturalCompare);
    return Book(
      id: 'gutenberg:${r['id']}',
      source: BookSource.gutenberg,
      title: (r['title'] ?? '').toString(),
      author: authors,
      language: ((r['languages'] as List?) ?? []).join(', '),
      coverUrl: formats['image/jpeg']?.toString(),
      genres: [
        for (final x in [...(r['subjects'] as List? ?? []), ...(r['bookshelves'] as List? ?? [])]) x.toString(),
      ],
      tracks: audio.isEmpty
          ? null
          : [for (final u in audio) Track(title: _fileTitle(u), uri: https(u))],
    );
  }

  /// Completa los capítulos leyendo el listado de archivos del libro en gutenberg.org.
  Future<Book> details(Book book) async {
    final id = book.id.split(':').last;
    final found = <String>{...?book.tracks?.map((t) => t.uri)};
    // Los audiolibros están en carpetas como /files/ID/mp3/ (se deduce de las URLs del catálogo).
    final dirs = <String>{
      for (final u in found)
        if (u.toLowerCase().endsWith('.mp3')) u.substring(0, u.lastIndexOf('/') + 1),
      'https://www.gutenberg.org/files/$id/mp3/',
    };
    for (final dir in dirs) {
      try {
        final html = await getText(Uri.parse(dir));
        for (final m in RegExp(r'href="([^"?]+)"').allMatches(html)) {
          final href = m.group(1)!;
          if (_audioExt.hasMatch(href)) found.add(Uri.parse(dir).resolve(href).toString());
        }
        if (found.length > 1) break;
      } catch (_) {
        // Si la carpeta no existe, se prueba la siguiente.
      }
    }
    final urls = found.toList()..sort(naturalCompare);
    // Si hay MP3 y OGG del mismo capítulo, se quedan solo los MP3.
    final mp3 = urls.where((u) => u.toLowerCase().endsWith('.mp3')).toList();
    final chosen = mp3.isNotEmpty ? mp3 : urls;
    return book.copyWith(tracks: [for (final u in chosen) Track(title: _fileTitle(u), uri: https(u))]);
  }

  static String _fileTitle(String url) => Uri.decodeComponent(url.split('/').last)
      .replaceAll(RegExp(r'\.[^.]+$'), '')
      .replaceAll('_', ' ');

  /// Gutenberg escribe «Cervantes Saavedra, Miguel de» → «Miguel de Cervantes Saavedra».
  static String _flipName(String n) {
    final parts = n.split(', ');
    return parts.length == 2 ? '${parts[1]} ${parts[0]}' : n;
  }
}
