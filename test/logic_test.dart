import 'package:flutter_test/flutter_test.dart';
import 'package:podcarp/models/book.dart';
import 'package:podcarp/services/catalog.dart';
import 'package:podcarp/services/player.dart';
import 'package:podcarp/sources/net.dart';

Track t(String title, String uri) => Track(title: title, uri: uri);
List<Track> feed(List<int> n) => [for (final i in n) t('Episodio $i', 'https://x.com/$i.mp3?t=$i')];

void main() {
  test('el idioma se compara por palabras enteras', () {
    expect(languageMatches('Spanish', 'es'), isTrue);
    expect(languageMatches('spa', 'es'), isTrue);
    expect(languageMatches('Español', 'es'), isTrue);
    for (final otro in ['Portuguese', 'Japanese', 'Chinese']) {
      expect(languageMatches(otro, 'es'), isFalse, reason: otro);
    }
  });

  group('relocateTrack', () {
    test('sigue al episodio aunque entren otros antes', () {
      expect(relocateTrack(feed([2, 3, 4]), 1, feed([1, 2, 3, 4, 5])), 2);
    });
    test('mismo libro con otras direcciones: mismo capítulo', () {
      expect(relocateTrack([t('a', 'https://a.com/1'), t('b', 'https://a.com/2')], 1, [t('A', 'https://b.com/1'), t('B', 'https://b.com/2')]), 1);
    });
    test('el episodio ya no está', () => expect(relocateTrack(feed([1, 2, 3]), 0, feed([2, 3])), isNull));
    test('trozos de voz', () => expect(relocateTrack([t('a', 'tts:0'), t('b', 'tts:1')], 1, [t('a', 'tts:0'), t('b', 'tts:1')]), 1));
  });

  test('retrocede más cuanto más larga fue la pausa', () {
    expect(rewindAfter(const Duration(minutes: 1)), Duration.zero);
    expect(rewindAfter(const Duration(minutes: 5)), const Duration(seconds: 10));
    expect(rewindAfter(const Duration(hours: 2)), const Duration(seconds: 20));
    expect(rewindAfter(const Duration(days: 3)), const Duration(seconds: 30));
  });

  test('títulos en otros alfabetos no se juntan en uno', () {
    Book b(String id, String title) => Book(id: id, source: BookSource.librivox, title: title);
    final r = Catalog.merge([[b('1', 'Война и мир'), b('2', 'Идиот'), b('3', 'Don Quijote')]]);
    expect(r.length, 3);
  });
}
