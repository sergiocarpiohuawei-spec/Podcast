// Base de datos local (SQLite). Guarda todo lo que la app recuerda:
// ajustes, carpetas, libros locales, progreso, favoritos, marcas de escuchado y descargas.

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../models/book.dart';

/// Progreso de escucha de un libro.
class Progress {
  Progress({required this.book, required this.track, required this.position, required this.updatedAt, this.finished = false});
  final Book book;
  final int track;
  final Duration position;
  final DateTime updatedAt;
  final bool finished;

  /// Capítulo por el que vas en una lista más nueva (los podcasts cambian de episodios).
  int? trackIn(List<Track>? now) => now == null ? track : relocateTrack(book.tracks, track, now);

  /// Porcentaje escuchado (0..1), aproximado con las duraciones de los capítulos.
  double get fraction {
    final tracks = book.tracks;
    if (finished) return 1;
    if (tracks == null || tracks.isEmpty) return 0;
    final known = tracks.every((t) => t.duration != null);
    if (!known) return track / tracks.length;
    final total = tracks.fold<int>(0, (s, t) => s + t.duration!.inMilliseconds);
    if (total == 0) return 0;
    final done = tracks.take(track).fold<int>(0, (s, t) => s + t.duration!.inMilliseconds) + position.inMilliseconds;
    return (done / total).clamp(0, 1).toDouble();
  }
}

class Db {
  late Database _db;

  Future<void> open() async {
    _db = await openDatabase(
      p.join(await getDatabasesPath(), 'podcarp.db'),
      version: 2,
      // v0.2: temática editable y marcadores. onUpgrade añade lo nuevo sin borrar nada.
      onUpgrade: (db, oldV, _) async {
        if (oldV < 2) await _createV2(db);
      },
      onCreate: (db, _) async {
        await db.execute('CREATE TABLE settings(k TEXT PRIMARY KEY, v TEXT)');
        await db.execute('CREATE TABLE folders(path TEXT PRIMARY KEY)');
        await db.execute('CREATE TABLE local_books(id TEXT PRIMARY KEY, json TEXT)');
        await db.execute('CREATE TABLE overrides(id TEXT PRIMARY KEY, title TEXT, author TEXT)');
        await db.execute('CREATE TABLE progress(id TEXT PRIMARY KEY, json TEXT, track INTEGER, pos INTEGER, updated INTEGER, finished INTEGER, hidden INTEGER DEFAULT 0)');
        await db.execute('CREATE TABLE favorites(id TEXT PRIMARY KEY, json TEXT, added INTEGER)');
        await db.execute('CREATE TABLE downloads(id TEXT PRIMARY KEY, json TEXT, dir TEXT, done INTEGER, total INTEGER, bytes INTEGER, added INTEGER)');
        await _createV2(db);
      },
    );
  }

  static Future<void> _createV2(Database db) async {
    await db.execute('ALTER TABLE overrides ADD COLUMN theme TEXT');
    await db.execute('CREATE TABLE bookmarks(id INTEGER PRIMARY KEY AUTOINCREMENT, book_id TEXT, json TEXT, track INTEGER, pos INTEGER, note TEXT, created INTEGER)');
  }

  // ---------- Ajustes ----------
  Future<Map<String, String>> allSettings() async {
    final rows = await _db.query('settings');
    return {for (final r in rows) r['k'] as String: r['v'] as String};
  }

  Future<void> setSetting(String k, String v) =>
      _db.insert('settings', {'k': k, 'v': v}, conflictAlgorithm: ConflictAlgorithm.replace);

  // ---------- Carpetas ----------
  Future<List<String>> folders() async =>
      (await _db.query('folders')).map((r) => r['path'] as String).toList();
  Future<void> addFolder(String path) =>
      _db.insert('folders', {'path': path}, conflictAlgorithm: ConflictAlgorithm.ignore);
  Future<void> removeFolder(String path) => _db.delete('folders', where: 'path = ?', whereArgs: [path]);

  // ---------- Libros locales (resultado del último escaneo) ----------
  Future<List<Book>> localBooks() async {
    final rows = await _db.query('local_books');
    final over = {for (final r in await _db.query('overrides')) r['id'] as String: r};
    return rows.map((r) {
      final b = Book.decode(r['json'] as String);
      final o = over[b.id];
      if (o != null) {
        if ((o['title'] as String?)?.isNotEmpty == true) b.title = o['title'] as String;
        if ((o['author'] as String?)?.isNotEmpty == true) b.author = o['author'] as String;
        if ((o['theme'] as String?)?.isNotEmpty == true) b.theme = o['theme'] as String;
      }
      return b;
    }).toList();
  }

  Future<void> replaceLocalBooks(List<Book> books) async {
    final batch = _db.batch()..delete('local_books');
    for (final b in books) {
      batch.insert('local_books', {'id': b.id, 'json': b.encode()});
    }
    await batch.commit(noResult: true);
  }

  /// Cambia a mano el título, el autor o la temática de un libro local.
  /// [theme] vacío = automática (según la etiqueta «género» del audio).
  Future<void> setOverride(String id, String title, String author, String theme) => _db.insert(
      'overrides', {'id': id, 'title': title, 'author': author, 'theme': theme},
      conflictAlgorithm: ConflictAlgorithm.replace);

  // ---------- Progreso ----------
  Future<void> saveProgress(Book book, int track, Duration pos, {bool finished = false}) => _db.insert(
        'progress',
        {
          'id': book.id,
          'json': book.encode(),
          'track': track,
          'pos': pos.inMilliseconds,
          'updated': DateTime.now().millisecondsSinceEpoch,
          'finished': finished ? 1 : 0,
          'hidden': 0,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );

  /// Solo el punto donde vas (el libro ya está guardado).
  Future<void> updatePosition(String id, int track, Duration pos) => _db.update(
      'progress', {'track': track, 'pos': pos.inMilliseconds, 'updated': DateTime.now().millisecondsSinceEpoch},
      where: 'id = ?', whereArgs: [id]);

  Future<Progress?> progress(String id) async {
    final r = await _db.query('progress', where: 'id = ?', whereArgs: [id]);
    return r.isEmpty ? null : _toProgress(r.first);
  }

  /// Todos los progresos (para las etiquetas ✓ ESCUCHADO y % en las portadas).
  Future<Map<String, Progress>> allProgress() async {
    final rows = await _db.query('progress');
    return {for (final r in rows) r['id'] as String: _toProgress(r)};
  }

  /// Libros a medias para «Continuar escuchando», el más reciente primero.
  Future<List<Progress>> continueListening() async {
    final rows = await _db.query('progress', where: 'finished = 0 AND hidden = 0', orderBy: 'updated DESC', limit: 20);
    return rows.map(_toProgress).toList();
  }

  /// Copia guardada de un libro con sus capítulos (de la descarga o de la última escucha).
  Future<Book?> savedBook(String id) async {
    for (final table in const ['downloads', 'progress', 'favorites']) {
      final r = await _db.query(table, columns: ['json'], where: 'id = ?', whereArgs: [id]);
      if (r.isEmpty) continue;
      final b = Book.decode(r.first['json'] as String);
      if (b.tracks?.isNotEmpty ?? false) return b;
    }
    return null;
  }

  /// El aspa de «Continuar escuchando»: lo oculta sin perder el progreso.
  Future<void> hideFromContinue(String id) =>
      _db.update('progress', {'hidden': 1}, where: 'id = ?', whereArgs: [id]);

  Progress _toProgress(Map<String, Object?> r) => Progress(
        book: Book.decode(r['json'] as String),
        track: r['track'] as int,
        position: Duration(milliseconds: r['pos'] as int),
        updatedAt: DateTime.fromMillisecondsSinceEpoch(r['updated'] as int),
        finished: r['finished'] == 1,
      );

  // ---------- Favoritos ----------
  Future<List<Book>> favorites() async {
    final rows = await _db.query('favorites', orderBy: 'added DESC');
    return rows.map((r) => Book.decode(r['json'] as String)).toList();
  }

  Future<bool> isFavorite(String id) async =>
      (await _db.query('favorites', where: 'id = ?', whereArgs: [id])).isNotEmpty;

  Future<void> setFavorite(Book b, bool fav) => fav
      ? _db.insert('favorites', {'id': b.id, 'json': b.encode(), 'added': DateTime.now().millisecondsSinceEpoch},
          conflictAlgorithm: ConflictAlgorithm.replace)
      : _db.delete('favorites', where: 'id = ?', whereArgs: [b.id]);

  // ---------- Descargas ----------
  Future<void> saveDownload(Book b, String dir, int done, int total, int bytes) => _db.insert(
        'downloads',
        {'id': b.id, 'json': b.encode(), 'dir': dir, 'done': done, 'total': total, 'bytes': bytes, 'added': DateTime.now().millisecondsSinceEpoch},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );

  Future<List<Map<String, Object?>>> downloads() => _db.query('downloads', orderBy: 'added DESC');

  Future<Map<String, Object?>?> download(String id) async {
    final r = await _db.query('downloads', where: 'id = ?', whereArgs: [id]);
    return r.isEmpty ? null : r.first;
  }

  Future<void> deleteDownload(String id) => _db.delete('downloads', where: 'id = ?', whereArgs: [id]);

  // ---------- Marcadores ----------
  Future<int> addBookmark(Book b, int track, Duration pos, String note) => _db.insert('bookmarks', {
        'book_id': b.id,
        'json': b.encode(),
        'track': track,
        'pos': pos.inMilliseconds,
        'note': note,
        'created': DateTime.now().millisecondsSinceEpoch,
      });

  /// Marcadores de un libro, en orden de escucha.
  Future<List<Bookmark>> bookmarks(String bookId) async {
    final rows = await _db.query('bookmarks', where: 'book_id = ?', whereArgs: [bookId], orderBy: 'track, pos');
    return rows.map(Bookmark.fromRow).toList();
  }

  Future<void> updateBookmarkNote(int id, String note) =>
      _db.update('bookmarks', {'note': note}, where: 'id = ?', whereArgs: [id]);

  Future<void> deleteBookmark(int id) => _db.delete('bookmarks', where: 'id = ?', whereArgs: [id]);
}

/// Un punto guardado de un libro, con nota opcional.
class Bookmark {
  Bookmark({required this.id, required this.book, required this.track, required this.position, required this.note, required this.created});
  final int id;
  final Book book;
  final int track;
  final Duration position;
  final String note;
  final DateTime created;

  static Bookmark fromRow(Map<String, Object?> r) => Bookmark(
        id: r['id'] as int,
        book: Book.decode(r['json'] as String),
        track: r['track'] as int,
        position: Duration(milliseconds: r['pos'] as int),
        note: (r['note'] as String?) ?? '',
        created: DateTime.fromMillisecondsSinceEpoch(r['created'] as int),
      );
}
