// Audiolibros publicados como podcast: muchos lectores suben libros enteros, un
// capítulo por episodio. Se buscan en el catálogo de podcasts de Apple (gratis, sin
// clave: https://itunes.apple.com/search) y los capítulos salen del feed RSS de cada uno.

import 'package:xml/xml.dart';

import '../models/book.dart';
import 'net.dart';

class PodcastSource {
  /// Tienda de Apple de cada idioma (los podcasts se buscan por país).
  static const _country = {'es': 'es', 'en': 'us', 'fr': 'fr', 'de': 'de', 'it': 'it', 'pt': 'br', 'all': 'es'};

  /// Palabra que usan los podcasts de audiolibros en cada idioma.
  static const _word = {
    'es': 'audiolibro', 'en': 'audiobook', 'fr': 'livre audio', 'de': 'hörbuch',
    'it': 'audiolibro', 'pt': 'audiolivro', 'all': 'audiolibro',
  };

  /// Categoría «Libros» del catálogo de Apple.
  static const _booksGenre = '1482';

  Future<List<Book>> search(String query, String lang) async {
    final q = query.trim();
    if (q.isEmpty) return [];
    final word = _word[lang] ?? 'audiolibro';
    final lists = await Future.wait([
      _itunes('$q $word', lang),
      _itunes(q, lang),
    ]);
    final out = <Book>[];
    final seen = <String>{};
    void add(Map r) {
      final b = _parse(r, lang);
      if (b != null && seen.add(b.id)) out.add(b);
    }

    lists[0].forEach(add);
    // En la búsqueda sin la palabra «audiolibro» salen podcasts de todo tipo: solo los de libros.
    for (final r in lists[1]) {
      final name = asText(r['collectionName']).toLowerCase();
      final genres = ((r['genreIds'] as List?) ?? []).map((e) => e.toString());
      final count = r['trackCount'] is int ? r['trackCount'] as int : 0;
      final named = name.contains(word) || name.contains('audiolibro') || name.contains('audiobook');
      // Con menos de 5 episodios suelen ser trabajos de clase, no libros leídos.
      if (named || (genres.contains(_booksGenre) && count >= 5)) add(r);
    }
    return out;
  }

  /// Podcasts de audiolibros más destacados (para «Descubrir»).
  Future<List<Book>> popular(String lang) async {
    final word = _word[lang] ?? 'audiolibro';
    final r = await _itunes(lang == 'es' ? 'audiolibros completos' : word, lang);
    return [for (final x in r) ?_parse(x, lang)];
  }

  Future<List<Map>> _itunes(String term, String lang) async {
    final url = Uri.parse('https://itunes.apple.com/search').replace(queryParameters: {
      'term': term,
      'media': 'podcast',
      'country': _country[lang] ?? 'es',
      'limit': '50',
    });
    final data = await getJson(url);
    return ((data?['results'] as List?) ?? []).cast<Map>();
  }

  Book? _parse(Map r, String lang) {
    final feed = asText(r['feedUrl']);
    final count = r['trackCount'] is int ? r['trackCount'] as int : 0;
    if (feed.isEmpty || count == 0) return null;
    return Book(
      id: 'podcast:${r['collectionId']}',
      source: BookSource.podcast,
      title: _cleanTitle(asText(r['collectionName'])),
      author: asText(r['artistName']),
      coverUrl: asText(r['artworkUrl600']).isNotEmpty ? asText(r['artworkUrl600']) : asText(r['artworkUrl100']),
      language: lang == 'all' ? null : lang,
      sourceUrl: feed,
      genres: ((r['genres'] as List?) ?? []).map((e) => e.toString()).where((g) => g != 'Podcasts').toList(),
    );
  }

  /// Quita coletillas como « - Audiolibro en español» del título.
  static String _cleanTitle(String t) {
    final cleaned = t
        .replaceAll(RegExp(r'\s*[-–|:(]\s*audio\s?libros?\b[^)]*\)?\s*$', caseSensitive: false), '')
        .replaceAll(RegExp(r'^\s*audio\s?libros?\s*[-–|:.]\s*', caseSensitive: false), '')
        .trim();
    return cleaned.isEmpty ? t : cleaned;
  }

  /// Lee el feed del podcast: cada episodio es un capítulo, del más antiguo al más nuevo.
  Future<Book> details(Book book) async {
    final xml = await getText(Uri.parse(https(book.sourceUrl!)));
    return book.copyWith(
      tracks: parseFeed(xml),
      description: book.description?.isNotEmpty == true ? book.description : _channelDescription(xml),
    ).withTotal();
  }

  static String? _channelDescription(String xml) {
    try {
      final channel = XmlDocument.parse(xml).findAllElements('channel').first;
      final d = channel.getElement('itunes:summary')?.innerText ?? channel.getElement('description')?.innerText;
      return d == null ? null : stripHtml(d);
    } catch (_) {
      return null;
    }
  }
}

/// Episodios del feed como capítulos, en orden de publicación (el feed va del más nuevo al más viejo).
List<Track> parseFeed(String xml) {
  final doc = XmlDocument.parse(xml);
  final items = <(DateTime?, int, Track)>[];
  var i = 0;
  for (final item in doc.findAllElements('item')) {
    final url = item.getElement('enclosure')?.getAttribute('url');
    if (url == null || url.isEmpty) continue;
    final title = item.getElement('title')?.innerText.trim() ?? 'Episodio ${i + 1}';
    items.add((
      _parseDate(item.getElement('pubDate')?.innerText),
      i++,
      Track(title: title, uri: https(url), duration: parseDuration(item.getElement('itunes:duration')?.innerText)),
    ));
  }
  items.sort((a, b) {
    final da = a.$1, db = b.$1;
    if (da != null && db != null && da != db) return da.compareTo(db);
    return b.$2.compareTo(a.$2); // misma fecha: se invierte el orden del feed
  });
  return [for (final x in items) x.$3];
}

/// Fechas RSS: «Tue, 03 Jun 2025 10:00:00 +0000».
DateTime? _parseDate(String? s) {
  if (s == null) return null;
  final m = RegExp(r'(\d{1,2})\s+(\w{3})\w*\s+(\d{4})\s+(\d{1,2}):(\d{2})(?::(\d{2}))?').firstMatch(s);
  if (m == null) return DateTime.tryParse(s.trim());
  const months = ['jan', 'feb', 'mar', 'apr', 'may', 'jun', 'jul', 'aug', 'sep', 'oct', 'nov', 'dec'];
  final mon = months.indexOf(m.group(2)!.toLowerCase()) + 1;
  if (mon == 0) return null;
  return DateTime.utc(int.parse(m.group(3)!), mon, int.parse(m.group(1)!), int.parse(m.group(4)!),
      int.parse(m.group(5)!), int.parse(m.group(6) ?? '0'));
}
