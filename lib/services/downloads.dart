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

  /// Rutas de los capítulos ya descargados (índice → archivo).
  Future<Map<int, String>> localFiles(Book b) async {
    final row = await _db.download(b.id);
    if (row == null) return {};
    final dir = Directory(row['dir'] as String);
    if (!await dir.exists()) return {};
    final out = <int, String>{};
    for (final f in dir.listSync().whereType<File>()) {
      final name = p.basenameWithoutExtension(f.path);
      final i = int.tryParse(name);
      if (i != null && !f.path.endsWith('.part')) out[i] = f.path;
    }
    return out;
  }

  Future<void> download(Book b) async {
    final tracks = b.tracks ?? [];
    if (tracks.isEmpty || active.value.containsKey(b.id)) return;
    _cancelled.remove(b.id);
    final dir = await _dirFor(b);
    await dir.create(recursive: true);
    _set(b.id, 0);
    var bytes = 0;
    var done = 0;
    try {
      for (var i = 0; i < tracks.length; i++) {
        if (_cancelled.contains(b.id)) break;
        final ext = p.extension(Uri.parse(tracks[i].uri).path).isNotEmpty ? p.extension(Uri.parse(tracks[i].uri).path) : '.mp3';
        final file = File(p.join(dir.path, '$i$ext'));
        if (!await file.exists()) {
          final tmp = File('${file.path}.part');
          final res = await _client.send(http.Request('GET', Uri.parse(tracks[i].uri)));
          if (res.statusCode != 200) throw Exception('HTTP ${res.statusCode}');
          final total = res.contentLength ?? 0;
          var got = 0;
          final sink = tmp.openWrite();
          await for (final chunk in res.stream) {
            if (_cancelled.contains(b.id)) break;
            sink.add(chunk);
            got += chunk.length;
            if (total > 0) _set(b.id, (i + got / total) / tracks.length);
          }
          await sink.close();
          if (_cancelled.contains(b.id)) {
            await tmp.delete();
            break;
          }
          await tmp.rename(file.path);
        }
        bytes += await file.length();
        done++;
        _set(b.id, done / tracks.length);
        await _db.saveDownload(b, dir.path, done, tracks.length, bytes);
      }
    } finally {
      final m = Map<String, double>.from(active.value)..remove(b.id);
      active.value = m;
      changed.value++;
    }
  }

  void cancel(String id) => _cancelled.add(id);

  Future<void> delete(String id) async {
    cancel(id);
    final row = await _db.download(id);
    if (row != null) {
      final dir = Directory(row['dir'] as String);
      if (await dir.exists()) await dir.delete(recursive: true);
    }
    await _db.deleteDownload(id);
    changed.value++;
  }

  void _set(String id, double v) => active.value = {...active.value, id: v};
}

/// «123 MB».
String formatBytes(int bytes) {
  if (bytes >= 1 << 30) return '${(bytes / (1 << 30)).toStringAsFixed(1)} GB';
  if (bytes >= 1 << 20) return '${(bytes / (1 << 20)).round()} MB';
  return '${(bytes / 1024).round()} KB';
}
