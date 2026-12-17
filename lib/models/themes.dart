// Temáticas: agrupan los libros por tema a partir de los géneros que traen
// LibriVox, Internet Archive, Gutenberg o las etiquetas de tus audios.

import 'book.dart';

class BookTheme {
  const BookTheme(this.id, this.name, this.keywords, this.archiveTerms);

  final String id;
  final String name;

  /// Palabras que, si aparecen en los géneros de un libro, lo colocan en este tema.
  final List<String> keywords;

  /// Términos para buscar este tema en Internet Archive (campo «subject»).
  final List<String> archiveTerms;
}

/// La lista corta de 12 temáticas. El orden es el de la fila de Inicio.
const bookThemes = <BookTheme>[
  BookTheme('novela', 'Novela', ['general fiction', 'literary fiction', 'historical fiction', 'novel', 'novela', 'fiction', 'ficción', 'ficcion', 'literatura', 'literature'],
      ['novela', 'novel', 'fiction', 'ficción', 'literatura', 'literature']),
  BookTheme('aventuras', 'Aventuras', ['adventure', 'aventura', 'sea stories', 'nautical', 'western', 'viajes', 'travel', 'action'],
      ['aventuras', 'adventure', 'viajes', 'travel']),
  BookTheme('misterio', 'Misterio y crimen', ['mystery', 'misterio', 'detective', 'crime', 'crimen', 'policiaca', 'policíaca', 'sherlock', 'suspense', 'thriller'],
      ['misterio', 'mystery', 'detective', 'crimen', 'crime', 'policiaca']),
  BookTheme('terror', 'Terror', ['horror', 'terror', 'supernatural', 'ghost', 'fantasma', 'gothic', 'gótic', 'miedo', 'vampir'],
      ['terror', 'horror', 'ghost', 'fantasmas', 'supernatural']),
  BookTheme('scifi', 'Ciencia ficción y fantástico', ['science fiction', 'ciencia ficción', 'ciencia ficcion', 'fantasy', 'fantastic', 'fantástic', 'fantasia', 'fantasía', 'utopia', 'dystopia'],
      ['"ciencia ficción"', '"science fiction"', 'fantasy', 'fantástico', 'fantasia']),
  BookTheme('romance', 'Romance', ['romance', 'romántic', 'romantic', 'love', 'amor'],
      ['romance', 'amor', 'love', 'romántica']),
  BookTheme('cuentos', 'Cuentos', ['short stor', 'cuento', 'relato', 'tales', 'fábula', 'fabula', 'fables', 'leyenda', 'legend'],
      ['cuentos', '"short stories"', 'relatos', 'fábulas', 'fables', 'leyendas']),
  BookTheme('infantil', 'Infantil', ["children", 'infantil', 'niños', 'fairy', 'hadas', 'juvenil', 'young adult', 'nursery', 'grimm', 'andersen'],
      ['infantil', 'children', '"cuentos de hadas"', '"fairy tales"', 'juvenil']),
  BookTheme('poesia', 'Poesía y teatro', ['poetry', 'poesía', 'poesia', 'poem', 'poema', 'verso', 'drama', 'play', 'teatro', 'comedia', 'tragedia', 'dramatic'],
      ['poesía', 'poesia', 'poetry', 'teatro', 'drama', 'plays']),
  BookTheme('historia', 'Historia y biografía', ['history', 'historia', 'histórico', 'biograph', 'biografía', 'biografia', 'memoir', 'memorias', 'autobiograf', 'war', 'guerra'],
      ['historia', 'history', 'biografía', 'biography', 'memorias']),
  BookTheme('religion', 'Religión y filosofía', ['religion', 'religión', 'philosoph', 'filosof', 'bible', 'biblia', 'dios', 'god', 'christian', 'cristian', 'spiritual', 'espiritual', 'ética', 'ethics'],
      ['religión', 'religion', 'filosofía', 'philosophy', 'biblia']),
  BookTheme('humor', 'Humor', ['humor', 'humour', 'comedy', 'comic', 'cómic', 'satire', 'sátira', 'satira', 'parod'],
      ['humor', 'humour', 'comedy', 'sátira', 'satire']),
];

BookTheme? themeById(String? id) {
  for (final t in bookThemes) {
    if (t.id == id) return t;
  }
  return null;
}

/// Temas de un libro. Si lo elegiste a mano (libros locales), manda ese.
/// «Novela» solo se pone si no encaja en ningún tema más concreto.
List<BookTheme> themesOf(Book b) {
  final manual = themeById(b.theme);
  if (manual != null) return [manual];
  final text = b.genres.join(' | ').toLowerCase();
  if (text.isEmpty) return const [];
  final found = [
    for (final t in bookThemes)
      if (t.id != 'novela' && t.keywords.any(text.contains)) t,
  ];
  if (found.isEmpty && bookThemes.first.keywords.any(text.contains)) return [bookThemes.first];
  return found;
}

bool bookHasTheme(Book b, String themeId) => themesOf(b).any((t) => t.id == themeId);
