// Descargas para escuchar sin conexión. Se guardan en el almacenamiento interno de la app.

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/book.dart';
import 'db.dart';

class Downloads {
  Downloads(this._db);
  final Db _db;
  final _client = http.Client();

  /// Descargas en curso: id del libro → progreso (0..1).
  final active = ValueNotifier<Map<String, double>>({});
  final _cancelled = <String>{};

  /// Cambia cada vez que termina o se borra una descarga.
  final changed = ValueNotifier<int>(0);

  Future<Directory> _dirFor(Book b) async {
    final base = await getApplicationSupportDirectory();
    return Directory(p.join(base.path, 'downloads', b.id.hashCode.toUnsigned(32).toString()));
  }

  /// Tamaño aproximado del libro (para avisar antes de descargar).
  Future<int?> estimateSize(Book b) async {
    final tracks = b.tracks ?? [];
    var total = 0;
    try {
      // Se consultan como mucho 6 capítulos y se extrapola, para no tardar demasiado.
      final sample = tracks.length <= 6 ? tracks : [for (var i = 0; i < tracks.length; i += (tracks.length / 6).ceil()) tracks[i]];
      var sampled = 0;
      for (final t in sample) {
        final r = await _client.head(Uri.parse(t.uri)).timeout(const Duration(seconds: 10));
        final len = int.tryParse(r.headers['content-length'] ?? '');
        if (len != null) {
          total += len;
          sampled++;
        }
      }
      if (sampled == 0) return null;
      return (total / sampled * tracks.length).round();
    } catch (_) {
      return null;
    }
  }

  /// Rutas de los capítulos ya descargados (índice en la lista actual del libro → archivo).
  Future<Map<int, String>> localFiles(Book b) async {
    final row = await _db.download(b.id);
    if (row == null) return {};
    final dir = Directory(row['dir'] as String);
    if (!await dir.exists()) return {};
    // Los archivos llevan el número que tenía el capítulo al descargarlo; en un podcast
    // la lista cambia, así que se busca su sitio en la lista de ahora.
    final before = Book.decode(row['json'] as String).tracks;
    final now = b.tracks ?? before ?? const <Track>[];
    final out = <int, String>{};
    await for (final f in dir.list()) {
      if (f is! File || f.path.endsWith('.part')) continue;
      final n = int.tryParse(p.basenameWithoutExtension(f.path));
      final i = n == null ? null : relocateTrack(before, n, now);
      if (i != null) out[i] = f.path;
    }
    return out;
  }

  /// Quita de la lista las descargas cuyos archivos ya no están (p. ej. al pasar la copia
  /// de seguridad a un móvil nuevo: vuelve la lista, pero no los audios).
  Future<void> forgetMissing() async {
    for (final row in await _db.downloads()) {
      if (!await Directory(row['dir'] as String).exists()) await _db.deleteDownload(row['id'] as String);
    }
  }

  /// Descarga los capítulos que falten. Devuelve false si se canceló.
  Future<bool> download(Book b) async {
    final tracks = b.tracks ?? [];
    if (tracks.isEmpty || active.value.containsKey(b.id)) return false;
    _cancelled.remove(b.id);
    _set(b.id, 0);
    bool stop() => _cancelled.contains(b.id);
    var done = 0;
    try {
      final old = await _db.download(b.id);
      final dir = old != null ? Directory(old['dir'] as String) : await _dirFor(b);
      await dir.create(recursive: true);
      await _reorder(dir, await localFiles(b));
      Future<int> size() async {
        var n = 0;
        await for (final f in dir.list()) {
          if (f is File && !f.path.endsWith('.part')) n += await f.length();
        }
        return n;
      }

      done = (await localFiles(b)).length;
      // Se apunta ya, para que aparezca en Biblioteca › Descargas desde el principio.
      await _db.saveDownload(b, dir.path, done, tracks.length, await size());
      changed.value++;
      for (var i = 0; i < tracks.length && !stop(); i++) {
        final have = await localFiles(b);
        if (!have.containsKey(i)) {
          final url = Uri.parse(tracks[i].uri);
          final ext = p.extension(url.path).isNotEmpty ? p.extension(url.path) : '.mp3';
          if (!await _fetch(url, File(p.join(dir.path, '$i$ext')), stop, (f) => _set(b.id, (i + f) / tracks.length))) break;
          done = have.length + 1;
        }
        if (stop()) break;
        _set(b.id, (i + 1) / tracks.length);
        await _db.saveDownload(b, dir.path, done, tracks.length, await size());
      }
      return !stop();
    } finally {
      final m = Map<String, double>.from(active.value)..remove(b.id);
      active.value = m;
      // Sin ningún capítulo entero no hay nada que enseñar; y si se borró, no debe reaparecer.
      final deleted = _deleted.remove(b.id);
      if (done == 0 || deleted) await _remove(b.id);
      changed.value++;
    }
  }

  /// Baja un archivo, con hasta 4 intentos si la conexión falla o se queda parada.
  /// Devuelve false si se canceló.
  Future<bool> _fetch(Uri url, File file, bool Function() stop, void Function(double) progress) async {
    final tmp = File('${file.path}.part');
    for (var attempt = 1;; attempt++) {
      IOSink? sink;
      try {
        final res = await _client.send(http.Request('GET', url)).timeout(const Duration(seconds: 30));
        if (res.statusCode != 200) throw HttpException('HTTP ${res.statusCode}');
        final total = res.contentLength ?? 0;
        var got = 0;
        sink = tmp.openWrite();
        await for (final chunk in res.stream.timeout(const Duration(seconds: 30))) {
          if (stop()) break;
          sink.add(chunk);
          got += chunk.length;
          if (total > 0) progress(got / total);
        }
        await sink.close();
        sink = null;
        if (stop()) {
          if (await tmp.exists()) await tmp.delete();
          return false;
        }
        if (total > 0 && got < total) throw const HttpException('Descarga incompleta');
        await tmp.rename(file.path);
        return true;
      } catch (_) {
        try {
          await sink?.close();
        } catch (_) {}
        if (stop()) return false;
        if (attempt >= 4) rethrow;
        await Future<void>.delayed(Duration(seconds: attempt * 3));
      }
    }
  }

  /// Pone a cada archivo el número que tiene ahora su capítulo.
  Future<void> _reorder(Directory dir, Map<int, String> files) async {
    final moves = {for (final e in files.entries) if (p.basenameWithoutExtension(e.value) != '${e.key}') e.key: e.value};
    // En dos pasos, para que ningún archivo pise a otro.
    for (final e in moves.entries) {
      await File(e.value).rename('${e.value}.mv');
    }
    // Los que ya no están en la lista se borran: su número es ahora de otro capítulo.
    final keep = {for (final e in files.entries) if (!moves.containsKey(e.key)) e.value};
    for (final f in await dir.list().toList()) {
      if (f is File && !f.path.endsWith('.mv') && !keep.contains(f.path)) await f.delete();
    }
    for (final e in moves.entries) {
      await File('${e.value}.mv').rename(p.join(dir.path, '${e.key}${p.extension(e.value)}'));
    }
  }

  void cancel(String id) => _cancelled.add(id);

  final _deleted = <String>{};

  Future<void> delete(String id) async {
    if (active.value.containsKey(id)) {
      // Está bajando: se para y se borra al terminar el trozo en curso.
      _deleted.add(id);
      cancel(id);
      return;
    }
    await _remove(id);
    changed.value++;
  }

  Future<void> _remove(String id) async {
    final row = await _db.download(id);
    if (row != null) {
      final dir = Directory(row['dir'] as String);
      if (await dir.exists()) await dir.delete(recursive: true);
    }
    await _db.deleteDownload(id);
  }

  void _set(String id, double v) => active.value = {...active.value, id: v};
}

/// «123 MB».
String formatBytes(int bytes) {
  if (bytes >= 1 << 30) return '${(bytes / (1 << 30)).toStringAsFixed(1)} GB';
  if (bytes >= 1 << 20) return '${(bytes / (1 << 20)).round()} MB';
  return '${(bytes / 1024).round()} KB';
}
