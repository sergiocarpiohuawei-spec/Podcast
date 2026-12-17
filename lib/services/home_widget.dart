// Widget de la pantalla de inicio: la app le envía qué libro suena (o el último escuchado)
// y el código Android (PodcarpWidget.kt) lo dibuja con sus botones.

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../models/book.dart';
import 'db.dart';
import 'player.dart';

const _channel = MethodChannel('es.podcarp.app/widget');

class HomeWidgetSync {
  HomeWidgetSync(this._db, this._player);
  final Db _db;
  final PodcarpAudioHandler _player;
  String? _coverFor;
  String? _coverPath;

  /// Envía al widget el estado actual. Se llama al cambiar de libro, capítulo o play/pausa.
  Future<void> update() async {
    try {
      Book? book = _player.currentBook.value;
      int track = _player.player.currentIndex ?? 0;
      if (book == null) {
        final last = await _db.continueListening();
        if (last.isNotEmpty) {
          book = last.first.book;
          track = last.first.track;
        }
      }
      final tracks = book?.tracks ?? const <Track>[];
      await _channel.invokeMethod('update', {
        'hasBook': book != null,
        'title': book?.title ?? 'PodCarp',
        'subtitle': book == null
            ? 'Toca para elegir un audiolibro'
            : (tracks.isEmpty ? book.author : 'Cap. ${track + 1} · ${tracks[track.clamp(0, tracks.length - 1)].title}'),
        'author': book?.author ?? '',
        'playing': _player.player.playing,
        'cover': book == null ? null : await _cover(book),
      });
    } catch (_) {
      // El widget es opcional: si falla, la app sigue funcionando.
    }
  }

  /// La portada como archivo del móvil (el widget no puede descargar de Internet).
  Future<String?> _cover(Book b) async {
    final url = b.coverUrl;
    if (url == null || url.isEmpty) return null;
    if (!url.startsWith('http')) return url;
    if (_coverFor == b.id && _coverPath != null) return _coverPath;
    final file = File('${(await getApplicationSupportDirectory()).path}/widget_cover.jpg');
    final r = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 15));
    if (r.statusCode != 200) return null;
    await file.writeAsBytes(r.bodyBytes);
    _coverFor = b.id;
    _coverPath = file.path;
    return file.path;
  }

  /// Escucha el «play» del widget cuando la app ya estaba abierta.
  static void listen(Future<void> Function() onResume) {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'resume') await onResume();
    });
  }

  /// Si la app se abrió desde el play del widget, devuelve 'resume'.
  static Future<String?> takeLaunchAction() async {
    try {
      return await _channel.invokeMethod<String>('takeLaunchAction');
    } catch (_) {
      return null;
    }
  }
}
