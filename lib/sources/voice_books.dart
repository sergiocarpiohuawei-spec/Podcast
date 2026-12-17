// Libros de texto libres (Project Gutenberg) que lee la voz de Android.
// Catálogo: https://www.gutenberg.org/ebooks/search.opds/ (búsqueda «quijote l.es»).
// El texto se parte en trozos de unos 4 minutos; cada trozo es un «capítulo» del
// reproductor y se convierte en audio justo antes de sonar (ver services/voice.dart).

import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:xml/xml.dart';

import '../models/book.dart';
import 'net.dart';

class VoiceSource {
  /// Libros con texto en el idioma elegido.
  Future<List<Book>> search(String query, String lang) async {
    final q = query.trim();
    if (q.isEmpty) return [];
    return _opds(lang == 'all' ? q : '$q l.$lang');
  }

  /// Los más descargados (para «Descubrir»).
  Future<List<Book>> popular(String lang) => _opds(lang == 'all' ? '' : 'l.$lang', sortByDownloads: true);

  /// Catálogo oficial de Gutenberg en formato OPDS (rápido; Gutendex tarda más de un minuto).
  Future<List<Book>> _opds(String query, {bool sortByDownloads = false}) async {
    final url = Uri.parse('https://www.gutenberg.org/ebooks/search.opds/').replace(queryParameters: {
      'query': query,
      if (sortByDownloads) 'sort_order': 'downloads',
    });
    return parseOpds(await getText(url));
  }

  /// Descarga el texto, lo parte en trozos y los guarda en el móvil.
  Future<Book> details(Book book) async {
    final dir = await textDir(book);
    final index = File('${dir.path}/titles.txt');
    if (!await index.exists()) {
      final raw = await getText(Uri.parse(book.sourceUrl!));
      final parts = splitForVoice(cleanGutenberg(raw));
      if (parts.isEmpty) throw Exception('Libro sin texto');
      await dir.create(recursive: true);
      for (var i = 0; i < parts.length; i++) {
        await File('${dir.path}/$i.txt').writeAsString(parts[i].text);
      }
      await index.writeAsString(parts.map((p) => '${p.title}\t${p.text.length}').join('\n'));
    }
    final lines = (await index.readAsLines()).where((l) => l.isNotEmpty).toList();
    final tracks = [
      for (var i = 0; i < lines.length; i++)
        Track(
          title: lines[i].split('\t').first,
          uri: 'tts:$i',
          duration: estimateSpeech(int.tryParse(lines[i].split('\t').last) ?? 0),
        ),
    ];
    return book.copyWith(tracks: tracks).withTotal();
  }

  /// Carpeta donde se guarda el texto de un libro (se conserva entre sesiones).
  static Future<Directory> textDir(Book book) async {
    final base = await getApplicationSupportDirectory();
    return Directory('${base.path}/voice/${book.id.replaceAll(RegExp(r'[^\w]'), '_')}');
  }
}

/// Libros de una página OPDS de Gutenberg.
List<Book> parseOpds(String xml) {
  final out = <Book>[];
  for (final e in XmlDocument.parse(xml).findAllElements('entry')) {
    final id = RegExp(r'/ebooks/(\d+)').firstMatch(e.getElement('id')?.innerText ?? '')?.group(1);
    if (id == null) continue;
    final rawTitle = e.getElement('title')?.innerText.trim() ?? '';
    // «Don Quijote (Spanish)»: el idioma va entre paréntesis al final.
    final langs = RegExp(r'\s*\(([A-Z][a-z]+)\)').allMatches(rawTitle).map((m) => m[1]!).toList();
    if (langs.length > 1) continue; // libros bilingües o para aprender idiomas
    final title = rawTitle.replaceAll(RegExp(r'(\s*\([A-Z][a-z]+\))+$'), '').trim();
    if (RegExp(r'\b(Reader|Grammar|Lessons|Course|Primer)\b').hasMatch(title)) continue;
    out.add(Book(
      id: 'voice:gutenberg:$id',
      source: BookSource.voice,
      title: title,
      author: e.getElement('content')?.innerText.trim() ?? '',
      language: langs.isEmpty ? null : _langCode(langs.first),
      coverUrl: 'https://www.gutenberg.org/cache/epub/$id/pg$id.cover.medium.jpg',
      sourceUrl: 'https://www.gutenberg.org/ebooks/$id.txt.utf-8',
    ));
  }
  return out;
}

String _langCode(String name) =>
    const {'Spanish': 'es', 'English': 'en', 'French': 'fr', 'German': 'de', 'Italian': 'it', 'Portuguese': 'pt'}[name] ?? name;

/// Tiempo aproximado de lectura: la voz de Android dice unos 15 caracteres por segundo.
Duration estimateSpeech(int chars) => Duration(milliseconds: (chars / 15 * 1000).round());

/// Quita la cabecera y el pie legales de Gutenberg y las marcas de formato.
String cleanGutenberg(String raw) {
  var t = raw.replaceAll('\r\n', '\n').replaceAll('\uFEFF', '');
  final start = RegExp(r'^\*\*\*\s*START OF.*$', multiLine: true, caseSensitive: false).firstMatch(t);
  if (start != null) t = t.substring(start.end);
  final end = RegExp(r'^\*\*\*\s*END OF.*$', multiLine: true, caseSensitive: false).firstMatch(t);
  if (end != null) t = t.substring(0, end.start);
  return t
      .replaceAll(RegExp(r'\[(Ilustración|Illustration|Nota|Footnote)[^\]]*\]', caseSensitive: false), '')
      .replaceAllMapped(RegExp(r'_([^_\n]+)_'), (m) => m[1]!)
      .replaceAll('_', '')
      .trim();
}

class VoicePart {
  VoicePart(this.title, this.text);
  final String title;
  final String text;
}

final _heading = RegExp(
  r'^((CAP[IÍ]TULO|Cap[ií]tulo|PARTE|Parte|LIBRO|Libro|ACTO|Acto|ESCENA|Escena|JORNADA|CANTO|Canto|TRATADO|PR[OÓ]LOGO|Pr[oó]logo|EP[IÍ]LOGO|INTRODUCCI[OÓ]N|PREFACIO)\b.*|[IVXLC]+\.?(\s.*)?)$',
);

/// Parte el texto en trozos de como mucho [maxChars] (la voz de Android admite unos
/// 4000 caracteres por petición). Cada título de capítulo empieza un trozo nuevo.
List<VoicePart> splitForVoice(String text, {int maxChars = 3200}) {
  // Párrafos: Gutenberg corta las líneas a 70 caracteres; se unen.
  final paragraphs = text
      .split(RegExp(r'\n\s*\n'))
      .map((p) => p.replaceAll(RegExp(r'\s*\n\s*'), ' ').trim())
      .where((p) => p.isNotEmpty)
      .toList();

  final parts = <VoicePart>[];
  var heading = '';
  var buf = StringBuffer();
  var piece = 0; // trozo dentro del capítulo actual
  var count = 0;

  void flush() {
    final t = buf.toString().trim();
    if (t.isEmpty) return;
    count++;
    piece++;
    final name = heading.isEmpty ? 'Parte $count' : (piece > 1 ? '$heading · $piece' : heading);
    parts.add(VoicePart(name, t));
    buf = StringBuffer();
  }

  var lastWasHeading = false;
  for (final p in paragraphs) {
    final isHeading = p.length <= 80 && _heading.hasMatch(p);
    if (isHeading) {
      if (lastWasHeading) {
        // Títulos seguidos («LIBRO I» + «CAPÍTULO I»): se juntan.
        heading = '$heading. ${_pretty(p)}';
      } else {
        if (buf.length > 600) flush();
        heading = _pretty(p);
        piece = 0;
      }
      buf.writeln('${_pretty(p)}.');
      lastWasHeading = true;
      continue;
    }
    lastWasHeading = false;
    for (final piece in _pieces(p, maxChars)) {
      if (buf.length + piece.length > maxChars) flush();
      buf.writeln(piece);
    }
  }
  flush();
  return parts;
}

/// «CAPÍTULO PRIMERO» → «Capítulo primero».
String _pretty(String h) {
  final letters = h.replaceAll(RegExp(r'[^A-Za-zÁÉÍÓÚÑáéíóúñ]'), '');
  if (letters.isEmpty || letters != letters.toUpperCase() || RegExp(r'^[IVXLC]+\.?$').hasMatch(h.trim())) return h.trim();
  final lower = h.trim().toLowerCase();
  return lower[0].toUpperCase() + lower.substring(1).replaceAllMapped(RegExp(r'\b([ivxlc]+)\b'), (m) => m[1]!.toUpperCase());
}

/// Un párrafo muy largo se corta por frases.
Iterable<String> _pieces(String p, int maxChars) sync* {
  if (p.length <= maxChars) {
    yield p;
    return;
  }
  var cur = StringBuffer();
  for (final s in p.split(RegExp(r'(?<=[.!?;:])\s+'))) {
    if (cur.length + s.length + 1 > maxChars && cur.isNotEmpty) {
      yield cur.toString();
      cur = StringBuffer();
    }
    if (s.length > maxChars) {
      for (var i = 0; i < s.length; i += maxChars) {
        yield s.substring(i, (i + maxChars).clamp(0, s.length));
      }
    } else {
      cur.write(cur.isEmpty ? s : ' $s');
    }
  }
  if (cur.isNotEmpty) yield cur.toString();
}
