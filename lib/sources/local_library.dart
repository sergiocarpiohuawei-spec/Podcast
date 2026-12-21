// Libros de las carpetas del móvil.
//
// Estructura esperada: una subcarpeta por libro.
//   Audiolibros/
//     El Quijote/          ← un libro
//       cover.jpg          ← portada (opcional)
//       01.mp3, 02.mp3 …   ← capítulos
//     La Regenta.m4b       ← también vale un archivo suelto (con capítulos internos)

import 'dart:io';

import 'package:audio_metadata_reader/audio_metadata_reader.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/book.dart';
import 'archive.dart' show naturalCompare;

class LocalLibrary {
  static final audioExt = RegExp(r'\.(mp3|m4a|m4b|aac|ogg|oga|opus|flac|wav|wma|mka|3gp|amr)$', caseSensitive: false);
  static final _imageExt = RegExp(r'\.(jpe?g|png|webp)$', caseSensitive: false);
  static const _coverNames = ['cover', 'folder', 'portada', 'front', 'caratula', 'carátula'];

  /// Escanea las carpetas y devuelve los libros encontrados.
  /// [onProgress] recibe el nombre del libro que se está leyendo.
  /// Si una carpeta no se puede leer (tarjeta SD quitada), se conservan sus libros de [previous].
  Future<List<Book>> scan(List<String> folders, {List<Book> previous = const [], void Function(String)? onProgress}) async {
    final books = <Book>[];
    for (final root in folders) {
      final dir = Directory(root);
      final List<FileSystemEntity> entries;
      try {
        entries = await dir.list(followLinks: false).toList();
      } catch (_) {
        books.addAll(previous.where((b) => b.id.startsWith('local:$root/')));
        continue;
      }
      for (final e in entries) {
        try {
          if (e is Directory) {
            onProgress?.call(p.basename(e.path));
            final b = await _bookFromFolder(e);
            if (b != null) books.add(b);
          } else if (e is File && audioExt.hasMatch(e.path)) {
            onProgress?.call(p.basename(e.path));
            books.add(await _bookFromFile(e));
          }
        } catch (_) {
          // Un libro con un archivo dañado no debe parar el escaneo.
        }
      }
    }
    books.sort((a, b) => naturalCompare(a.title, b.title));
    return books;
  }

  Future<Book?> _bookFromFolder(Directory dir) async {
    // Se incluyen también los audios de subcarpetas (p. ej. «CD1», «CD2»).
    final files = await dir.list(recursive: true, followLinks: false).where((e) => e is File).cast<File>().toList();
    final audio = files.where((f) => audioExt.hasMatch(f.path)).toList()
      ..sort((a, b) => naturalCompare(p.relative(a.path, from: dir.path), p.relative(b.path, from: dir.path)));
    if (audio.isEmpty) return null;

    // Si es un solo .m4b con capítulos internos, se trata como archivo suelto.
    if (audio.length == 1) {
      final b = await _bookFromFile(audio.first, folderName: p.basename(dir.path));
      b.coverUrl = _findCover(files) ?? b.coverUrl;
      return b;
    }

    final first = _read(audio.first, image: true);
    final tracks = <Track>[];
    for (final f in audio) {
      final m = f == audio.first ? first : _read(f);
      final name = p.basenameWithoutExtension(f.path);
      tracks.add(Track(
        title: (m?.title?.trim().isNotEmpty ?? false) ? m!.title!.trim() : name,
        uri: f.path,
        duration: m?.duration,
      ));
    }
    final stat = await dir.stat();
    return Book(
      id: 'local:${dir.path}',
      source: BookSource.local,
      title: (first?.album?.trim().isNotEmpty ?? false) ? first!.album!.trim() : p.basename(dir.path),
      author: _author(first),
      coverUrl: _findCover(files) ?? await _embeddedCover(first, dir.path),
      tracks: tracks,
      totalTime: _sum(tracks),
      addedAt: stat.modified,
      genres: first?.genres ?? const [],
    );
  }

  Future<Book> _bookFromFile(File f, {String? folderName}) async {
    final m = _read(f, image: true);
    final name = folderName ?? p.basenameWithoutExtension(f.path);
    final List<Track> tracks;
    if (m != null && m.chapters.length > 1) {
      // Archivo con capítulos dentro (típico de .m4b).
      tracks = [
        for (var i = 0; i < m.chapters.length; i++)
          Track(
            title: m.chapters[i].title.isNotEmpty ? m.chapters[i].title : 'Capítulo ${i + 1}',
            uri: f.path,
            clipStart: m.chapters[i].start,
            clipEnd: i + 1 < m.chapters.length ? m.chapters[i + 1].start : null,
            duration: (i + 1 < m.chapters.length ? m.chapters[i + 1].start : m.duration ?? m.chapters[i].start) -
                m.chapters[i].start,
          ),
      ];
    } else {
      tracks = [Track(title: m?.title ?? name, uri: f.path, duration: m?.duration)];
    }
    final stat = await f.stat();
    return Book(
      id: 'local:${f.path}',
      source: BookSource.local,
      title: (m?.album?.trim().isNotEmpty ?? false) ? m!.album!.trim() : name,
      author: _author(m),
      coverUrl: await _embeddedCover(m, f.path),
      tracks: tracks,
      totalTime: m?.duration ?? _sum(tracks),
      addedAt: stat.modified,
      genres: m?.genres ?? const [],
    );
  }

  AudioMetadata? _read(File f, {bool image = false}) {
    try {
      return readMetadata(f, getImage: image);
    } catch (_) {
      return null;
    }
  }

  String _author(AudioMetadata? m) =>
      (m?.albumArtist?.trim().isNotEmpty ?? false) ? m!.albumArtist!.trim() : (m?.artist?.trim() ?? '');

  String? _findCover(List<File> files) {
    final images = files.where((f) => _imageExt.hasMatch(f.path)).toList();
    for (final n in _coverNames) {
      for (final f in images) {
        if (p.basenameWithoutExtension(f.path).toLowerCase() == n) return f.path;
      }
    }
    return images.isNotEmpty ? images.first.path : null;
  }

  /// Si el audio trae la portada dentro, se guarda en la caché de la app.
  Future<String?> _embeddedCover(AudioMetadata? m, String key) async {
    if (m == null || m.pictures.isEmpty) return null;
    final pic = m.pictures.firstWhere((x) => x.pictureType == PictureType.coverFront, orElse: () => m.pictures.first);
    final dir = Directory(p.join((await getApplicationSupportDirectory()).path, 'covers'));
    await dir.create(recursive: true);
    final ext = pic.mimetype.contains('png') ? 'png' : 'jpg';
    final file = File(p.join(dir.path, '${key.hashCode.toUnsigned(32)}.$ext'));
    await file.writeAsBytes(pic.bytes);
    return file.path;
  }

  Duration? _sum(List<Track> t) =>
      t.every((x) => x.duration != null) ? t.fold<Duration>(Duration.zero, (s, x) => s + x.duration!) : null;
}
