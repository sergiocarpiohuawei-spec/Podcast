// Internet Archive (archive.org): colecciones de audiolibros y poesía.
// Búsqueda: https://archive.org/advancedsearch.php
// Detalles y archivos: https://archive.org/metadata/{identificador}

import '../models/book.dart';
import 'net.dart';

class ArchiveSource {
  /// Solo audiolibros: la colección de LibriVox y la de audiolibros y poesía.
  static const _collections = 'collection:(librivoxaudio OR audio_bookspoetry)';

  /// Audios subidos por particulares fuera de esas colecciones pero marcados como
  /// audiolibro: en español duplican el catálogo.
  static const _spanishTags = 'subject:(audiolibro OR audiolibros OR "audio libro" OR audiocuento OR audiocuentos)'
      ' OR title:(audiolibro OR audiolibros OR audiocuento)';

  /// Qué audios cuentan como audiolibro en un idioma.
  /// [loose]: en las búsquedas también los que no indican idioma (casi todos están en
  /// español; en «Descubrir» no, porque se cuelan cuentos en italiano y archivos sueltos).
  String _scope(String lang, {bool loose = false}) {
    if (lang == 'es') {
      final strict = '($_collections OR $_spanishTags)${_langClause(lang)}';
      return loose ? '($strict) OR (($_spanishTags) AND NOT language:[* TO *])' : strict;
    }
    return '$_collections${_langClause(lang)}';
  }

  /// [themeTerms]: si se filtra por temática, solo libros con esos temas.
  Future<List<Book>> search(String query, String lang, {List<String>? themeTerms}) async {
    final q = query.trim().replaceAll(RegExp(r'[^\p{L}\p{N}\s]', unicode: true), ' ').trim();
    if (q.isEmpty) return [];
    return _advanced('($q) AND mediatype:audio AND (${_scope(lang, loose: true)})${_themeClause(themeTerms)}', rows: 40);
  }

  /// Libros de una temática (los más escuchados primero), por páginas.
  Future<List<Book>> byTheme(List<String> themeTerms, String lang, {int page = 1}) =>
      _advanced('mediatype:audio AND (${_scope(lang)})${_themeClause(themeTerms)}', rows: 45, page: page);

  String _themeClause(List<String>? terms) =>
      terms == null || terms.isEmpty ? '' : ' AND subject:(${terms.join(' OR ')})';

  /// Libros más escuchados en un idioma (para «Descubrir»).
  Future<List<Book>> popular(String lang, {int page = 1}) =>
      _advanced('mediatype:audio AND (${_scope(lang)})', rows: 30, page: page);

  /// Añadidos recientemente.
  Future<List<Book>> recent(String lang) =>
      _advanced('mediatype:audio AND (${_scope(lang)})', rows: 30, sort: 'addeddate desc');

  String _langClause(String lang) {
    if (lang == 'all') return '';
    final names = languageNames[lang]!.map((n) => '"$n"').join(' OR ');
    return ' AND language:($names)';
  }

  Future<List<Book>> _advanced(String q, {int rows = 30, int page = 1, String sort = 'downloads desc'}) async {
    final url = Uri.parse('https://archive.org/advancedsearch.php').replace(queryParameters: {
      'q': q,
      'fl[]': ['identifier', 'title', 'creator', 'language', 'description', 'addeddate', 'subject'],
      'sort[]': sort,
      'rows': '$rows',
      'page': '$page',
      'output': 'json',
    });
    final data = await getJson(url);
    final docs = (data?['response']?['docs'] as List?) ?? [];
    return [
      for (final d in docs.cast<Map>())
        Book(
          id: 'archive:${d['identifier']}',
          source: BookSource.archive,
          title: asText(d['title']).trim(),
          author: asText(d['creator']),
          language: asText(d['language']),
          description: stripHtml(asText(d['description'])),
          archiveId: d['identifier'].toString(),
          coverUrl: 'https://archive.org/services/img/${d['identifier']}',
          addedAt: DateTime.tryParse(asText(d['addeddate'])),
          genres: _subjects(d['subject']),
        ),
    ];
  }

  /// Carga los archivos de audio de un elemento de Archive.
  Future<Book> details(Book book) async {
    final id = book.archiveId!;
    final data = await getJson(Uri.parse('https://archive.org/metadata/$id'));
    if (data is! Map) return book;
    final meta = (data['metadata'] as Map?) ?? {};
    final files = ((data['files'] as List?) ?? []).cast<Map>();

    // Archive guarda varias copias de cada audio (calidades). Se elige una sola familia.
    const preferred = ['64Kbps MP3', 'VBR MP3', '128Kbps MP3', 'MP3', 'Ogg Vorbis'];
    List<Map> audio = [];
    for (final fmt in preferred) {
      audio = files.where((f) => f['format'] == fmt).toList();
      if (audio.isNotEmpty) break;
    }
    if (audio.isEmpty) {
      audio = files.where((f) => RegExp(r'\.(mp3|ogg|m4a|m4b|opus)$', caseSensitive: false)
          .hasMatch(f['name'].toString())).toList();
    }
    audio.sort((a, b) {
      final ta = int.tryParse(asText(a['track']).split('/').first);
      final tb = int.tryParse(asText(b['track']).split('/').first);
      if (ta != null && tb != null && ta != tb) return ta.compareTo(tb);
      return _natural(a['name'].toString(), b['name'].toString());
    });

    final tracks = [
      for (final f in audio)
        Track(
          title: asText(f['title']).isNotEmpty ? asText(f['title']) : _prettyName(f['name'].toString()),
          uri: 'https://archive.org/download/$id/${f['name'].toString().split('/').map(Uri.encodeComponent).join('/')}',
          duration: parseDuration(f['length']),
        ),
    ];
    final total = tracks.fold<Duration>(Duration.zero, (s, t) => s + (t.duration ?? Duration.zero));
    return book.copyWith(
      tracks: tracks,
      description: book.description?.isNotEmpty == true ? book.description : stripHtml(asText(meta['description'])),
      totalTime: total == Duration.zero ? null : total,
    );
  }
}

/// Archive da los temas como texto o lista, a veces separados por «;».
List<String> _subjects(Object? v) {
  final list = v is List ? v.map((e) => e.toString()) : (v == null ? const <String>[] : [v.toString()]);
  return [
    for (final s in list)
      for (final p in s.split(';'))
        if (p.trim().isNotEmpty && !const {'librivox', 'audiobook', 'audiobooks', 'audiolibro'}.contains(p.trim().toLowerCase())) p.trim(),
  ];
}

String _prettyName(String name) =>
    name.split('/').last.replaceAll(RegExp(r'\.[^.]+$'), '').replaceAll(RegExp(r'[_]+'), ' ');

/// Orden «natural»: «cap2» va antes que «cap10».
int _natural(String a, String b) {
  final re = RegExp(r'(\d+)|(\D+)');
  final pa = re.allMatches(a.toLowerCase()).map((m) => m.group(0)!).toList();
  final pb = re.allMatches(b.toLowerCase()).map((m) => m.group(0)!).toList();
  for (var i = 0; i < pa.length && i < pb.length; i++) {
    final na = int.tryParse(pa[i]), nb = int.tryParse(pb[i]);
    final c = (na != null && nb != null) ? na.compareTo(nb) : pa[i].compareTo(pb[i]);
    if (c != 0) return c;
  }
  return pa.length.compareTo(pb.length);
}

/// Disponible para otras partes de la app (carpetas locales).
int naturalCompare(String a, String b) => _natural(a, b);
