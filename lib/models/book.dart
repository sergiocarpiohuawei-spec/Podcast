// Modelos de datos: un libro (Book) y cada pista que se puede reproducir (Track).
//
// Un libro puede venir de LibriVox, Internet Archive, Project Gutenberg, un
// podcast de audiolibros, un texto leído por la voz de Android o una carpeta del móvil. Todas se convierten a este mismo
// formato para que el resto de la app no tenga que saber de dónde viene.

import 'dart:convert';

/// De dónde viene un libro.
enum BookSource {
  librivox('LibriVox'),
  archive('Archive'),
  gutenberg('Gutenberg'),
  podcast('Podcast'),
  voice('Voz Android'),
  local('Local');

  const BookSource(this.label);

  /// Nombre corto que se muestra en las etiquetas.
  final String label;
}

/// Una pista (capítulo) que se puede reproducir.
class Track {
  Track({
    required this.title,
    required this.uri,
    this.duration,
    this.clipStart,
    this.clipEnd,
  });

  /// Título del capítulo.
  final String title;

  /// Dirección del audio: una URL (https://…) o una ruta del móvil (/storage/…).
  final String uri;

  /// Duración, si se conoce.
  final Duration? duration;

  /// Para archivos .m4b con capítulos internos: dónde empieza y acaba el capítulo.
  final Duration? clipStart;
  final Duration? clipEnd;

  bool get isLocal => !uri.startsWith('http');

  Map<String, dynamic> toJson() => {
        't': title,
        'u': uri,
        if (duration != null) 'd': duration!.inMilliseconds,
        if (clipStart != null) 'cs': clipStart!.inMilliseconds,
        if (clipEnd != null) 'ce': clipEnd!.inMilliseconds,
      };

  static Track fromJson(Map<String, dynamic> j) => Track(
        title: j['t'] as String,
        uri: j['u'] as String,
        duration: _ms(j['d']),
        clipStart: _ms(j['cs']),
        clipEnd: _ms(j['ce']),
      );

  static Duration? _ms(Object? v) => v is int ? Duration(milliseconds: v) : null;
}

/// Busca en [now] el capítulo que era el número [index] de la lista [before].
/// Los podcasts añaden y retiran episodios, así que el número puede haber cambiado.
/// Devuelve null si ese capítulo ya no está.
int? relocateTrack(List<Track>? before, int index, List<Track> now) {
  if (before == null || index < 0 || index >= before.length) return index >= 0 && index < now.length ? index : null;
  final t = before[index];
  // Lo normal: sigue en su sitio.
  if (index < now.length && _sameAudio(t, now[index])) return index;
  final byAudio = now.indexWhere((x) => _sameAudio(t, x));
  if (byAudio >= 0) return byAudio;
  // Mismo número de capítulos: es el mismo libro con otras direcciones.
  if (before.length == now.length) return index;
  final byTitle = now.indexWhere((x) => x.title == t.title);
  return byTitle >= 0 ? byTitle : null;
}

/// Mismo audio, sin mirar lo que va tras «?» (cambia de una vez a otra).
bool _sameAudio(Track a, Track b) =>
    a.uri.split('?').first == b.uri.split('?').first && a.uri.length > 8 && a.clipStart == b.clipStart &&
    (a.uri == b.uri || a.title == b.title);

/// Un audiolibro.
class Book {
  Book({
    required this.id,
    required this.source,
    required this.title,
    this.author = '',
    this.coverUrl,
    this.description,
    this.language,
    this.archiveId,
    this.sourceUrl,
    this.totalTime,
    this.tracks,
    this.addedAt,
    this.genres = const [],
    this.theme,
  });

  /// Identificador único, por ejemplo «librivox:123» o «local:/storage/…/El Quijote».
  final String id;
  final BookSource source;
  String title;
  String author;

  /// Portada: URL de Internet o ruta de un archivo del móvil.
  String? coverUrl;
  String? description;
  String? language;

  /// Identificador en Internet Archive (sirve para detectar duplicados).
  String? archiveId;

  /// Feed RSS del podcast, o texto del libro que lee la voz de Android.
  String? sourceUrl;
  Duration? totalTime;

  /// Capítulos. Es null hasta que se cargan los detalles del libro.
  List<Track>? tracks;

  /// Cuándo se añadió (para los libros locales: etiqueta NUEVO).
  DateTime? addedAt;

  /// Géneros o temas tal como los da la fuente (sirven para las temáticas).
  List<String> genres;

  /// Temática elegida a mano (solo libros locales). Si es null se deduce de [genres].
  String? theme;

  bool get isLocal => source == BookSource.local;

  /// Libro de texto que lee la voz del móvil (no lo ha grabado una persona).
  bool get isVoice => source == BookSource.voice;

  /// Copia del libro con capítulos (los detalles se cargan aparte).
  Book copyWith({List<Track>? tracks, String? description, String? coverUrl, Duration? totalTime, List<String>? genres}) => Book(
        id: id,
        source: source,
        title: title,
        author: author,
        coverUrl: coverUrl ?? this.coverUrl,
        description: description ?? this.description,
        language: language,
        archiveId: archiveId,
        sourceUrl: sourceUrl,
        totalTime: totalTime ?? this.totalTime,
        tracks: tracks ?? this.tracks,
        addedAt: addedAt,
        genres: genres ?? this.genres,
        theme: theme,
      );

  /// Copia con la duración total calculada a partir de los capítulos.
  Book withTotal() {
    final total = (tracks ?? const <Track>[]).fold<Duration>(Duration.zero, (s, t) => s + (t.duration ?? Duration.zero));
    return total == Duration.zero ? this : copyWith(totalTime: total);
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'src': source.name,
        'title': title,
        'author': author,
        'cover': coverUrl,
        'desc': description,
        'lang': language,
        'ia': archiveId,
        if (sourceUrl != null) 'url': sourceUrl,
        if (totalTime != null) 'tt': totalTime!.inMilliseconds,
        if (tracks != null) 'tracks': tracks!.map((t) => t.toJson()).toList(),
        if (addedAt != null) 'added': addedAt!.millisecondsSinceEpoch,
        if (genres.isNotEmpty) 'genres': genres,
        if (theme != null) 'theme': theme,
      };

  static Book fromJson(Map<String, dynamic> j) => Book(
        id: j['id'] as String,
        source: BookSource.values.asNameMap()[j['src']] ?? BookSource.archive,
        title: j['title'] as String? ?? '',
        author: j['author'] as String? ?? '',
        coverUrl: j['cover'] as String?,
        description: j['desc'] as String?,
        language: j['lang'] as String?,
        archiveId: j['ia'] as String?,
        sourceUrl: j['url'] as String?,
        totalTime: j['tt'] is int ? Duration(milliseconds: j['tt'] as int) : null,
        tracks: (j['tracks'] as List?)
            ?.map((e) => Track.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
        addedAt: j['added'] is int ? DateTime.fromMillisecondsSinceEpoch(j['added'] as int) : null,
        genres: ((j['genres'] as List?) ?? const []).map((e) => e.toString()).toList(),
        theme: j['theme'] as String?,
      );

  String encode() => jsonEncode(toJson());
  static Book decode(String s) => fromJson(jsonDecode(s) as Map<String, dynamic>);
}
