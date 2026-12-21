// LibriVox: audiolibros de dominio público leídos por voluntarios.
// API: https://librivox.org/api/info  (no necesita clave)

import '../models/book.dart';
import 'net.dart';

class LibriVoxSource {
  static const _base = 'https://librivox.org/api/feed/audiobooks';

  /// Busca por título y por autor (son dos búsquedas distintas en la API).
  Future<List<Book>> search(String query, String lang) async {
    final q = query.trim();
    if (q.isEmpty) return [];
    // La API de LibriVox busca por el principio del título («^») y por apellido del autor.
    final words = q.split(RegExp(r'\s+'));
    final results = await Future.wait([
      _fetch({'title': '^$q'}),
      if (words.length > 1 && words.first.length <= 3) _fetch({'title': '^${words.skip(1).join(' ')}'}),
      _fetch({'author': words.last}),
    ].map((f) => f.then<List<Book>?>((l) => l).catchError((_) => null)));
    // Que falle una de las dos no importa; si fallan todas, hay que decirlo.
    if (results.every((l) => l == null)) throw Exception('LibriVox no responde');
    final seen = <String>{};
    return [
      for (final list in results)
        for (final b in list ?? const <Book>[])
          if (seen.add(b.id) && languageMatches(b.language, lang)) b,
    ];
  }

  /// Detalles completos (con capítulos) de un libro.
  Future<Book?> details(String librivoxId) async {
    final list = await _fetch({'id': librivoxId});
    return list.isEmpty ? null : list.first;
  }

  Future<List<Book>> _fetch(Map<String, String> params) async {
    final url = Uri.parse(_base).replace(queryParameters: {
      ...params,
      'format': 'json',
      'extended': '1',
      'coverart': '1',
      'limit': '40',
    });
    final data = await getJson(url);
    if (data is! Map || data['books'] is! List) return [];
    return [for (final b in data['books'] as List) _parse(b as Map)];
  }

  Book _parse(Map b) {
    final authors = (b['authors'] as List? ?? [])
        .map((a) => '${a['first_name'] ?? ''} ${a['last_name'] ?? ''}'.trim())
        .where((s) => s.isNotEmpty)
        .join(', ');
    final sections = (b['sections'] as List? ?? []).cast<Map>().toList()
      ..sort((x, y) => (int.tryParse('${x['section_number']}') ?? 0)
          .compareTo(int.tryParse('${y['section_number']}') ?? 0));
    final tracks = [
      for (final s in sections)
        if ((s['listen_url'] ?? '').toString().isNotEmpty)
          Track(
            title: (s['title'] ?? 'Capítulo ${s['section_number']}').toString(),
            uri: https(s['listen_url'].toString()),
            duration: parseDuration(s['playtime']),
          ),
    ];
    final ia = (b['url_iarchive'] ?? '').toString();
    final cover = (b['coverart_jpg'] ?? b['coverart_thumbnail'] ?? '').toString();
    return Book(
      id: 'librivox:${b['id']}',
      source: BookSource.librivox,
      title: (b['title'] ?? '').toString().trim(),
      author: authors,
      description: stripHtml(b['description']?.toString()),
      language: b['language']?.toString(),
      archiveId: ia.isEmpty ? null : Uri.tryParse(ia)?.pathSegments.lastOrNull,
      coverUrl: cover.isNotEmpty
          ? https(cover)
          : (ia.isNotEmpty ? 'https://archive.org/services/img/${Uri.parse(ia).pathSegments.last}' : null),
      totalTime: parseDuration(b['totaltimesecs']),
      tracks: tracks.isEmpty ? null : tracks,
      genres: [for (final g in (b['genres'] as List? ?? [])) if (g is Map && g['name'] != null) g['name'].toString()],
    );
  }
}
