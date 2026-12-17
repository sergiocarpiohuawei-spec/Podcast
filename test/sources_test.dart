import 'package:flutter_test/flutter_test.dart';
import 'package:podcarp/sources/podcasts.dart';
import 'package:podcarp/sources/voice_books.dart';

void main() {
  group('voz de Android', () {
    test('quita la cabecera y el pie de Gutenberg', () {
      const raw = 'Licencia...\n*** START OF THE PROJECT GUTENBERG EBOOK X ***\nTexto _bonito_ [Ilustración: x]\n*** END OF THE PROJECT GUTENBERG EBOOK X ***\nPie';
      expect(cleanGutenberg(raw), 'Texto bonito');
    });

    test('parte por capítulos y numera los trozos largos', () {
      final larga = List.filled(120, 'Una frase de prueba bastante larga para llenar.').join(' ');
      final text = 'CAPÍTULO PRIMERO\n\n$larga\n\n$larga\n\nCAPÍTULO II\n\nCorto pero con suficiente texto.';
      final parts = splitForVoice(text);
      expect(parts.first.title, 'Capítulo primero');
      expect(parts[1].title, 'Capítulo primero · 2');
      expect(parts.last.title, 'Capítulo II');
      expect(parts.every((p) => p.text.length <= 3200), isTrue);
      // No se pierde texto.
      final words = parts.fold<int>(0, (a, p) => a + 'Una frase'.allMatches(p.text).length);
      expect(words, 240);
    });

    test('lee el catálogo OPDS de Gutenberg', () {
      const xml = '''<feed xmlns="http://www.w3.org/2005/Atom">
<entry><id>https://www.gutenberg.org/ebooks/2000.opds</id><title>Don Quijote (Spanish)</title><content type="text">Miguel de Cervantes Saavedra</content></entry>
<entry><id>https://www.gutenberg.org/ebooks/1.opds</id><title>Entrevistas (Spanish) (French)</title></entry>
<entry><id>https://www.gutenberg.org/ebooks/2.opds</id><title>A First Spanish Reader (Spanish)</title></entry>
</feed>''';
      final books = parseOpds(xml);
      expect(books.length, 1);
      expect(books.first.title, 'Don Quijote');
      expect(books.first.language, 'es');
      expect(books.first.isVoice, isTrue);
      expect(books.first.sourceUrl, 'https://www.gutenberg.org/ebooks/2000.txt.utf-8');
    });
  });

  test('los episodios del podcast quedan en orden de publicación', () {
    const xml = '''<rss xmlns:itunes="http://www.itunes.com/dtds/podcast-1.0.dtd"><channel>
<item><title>Capítulo 2</title><pubDate>Tue, 03 Jun 2025 10:00:00 +0000</pubDate><enclosure url="http://x.com/2.mp3"/><itunes:duration>10:00</itunes:duration></item>
<item><title>Capítulo 1</title><pubDate>Mon, 02 Jun 2025 10:00:00 +0000</pubDate><enclosure url="https://x.com/1.mp3"/></item>
<item><title>Sin audio</title></item>
</channel></rss>''';
    final tracks = parseFeed(xml);
    expect(tracks.map((t) => t.title), ['Capítulo 1', 'Capítulo 2']);
    expect(tracks.last.uri, 'https://x.com/2.mp3');
    expect(tracks.last.duration, const Duration(minutes: 10));
  });
}
