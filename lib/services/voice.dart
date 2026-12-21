// Voz de Android: convierte cada trozo de texto en un archivo de audio justo antes de
// que suene. Así el reproductor de siempre (velocidad, marcadores, notificación,
// widget, temporizador) funciona igual con los libros leídos por la voz del móvil.

import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:path_provider/path_provider.dart';

import '../models/book.dart';
import '../sources/voice_books.dart';

/// Una voz instalada en el móvil.
class VoiceInfo {
  VoiceInfo(this.name, this.locale, {this.quality = '', this.network = false});
  final String name;
  final String locale;
  final String quality;
  final bool network;

  /// Nombre para mostrar: «Español (España) · voz 3 · alta calidad».
  String get label {
    final country = {'ES': 'España', 'US': 'EE. UU.', 'MX': 'México', 'AR': 'Argentina', 'CO': 'Colombia', 'CL': 'Chile'}[
            locale.split('-').length > 1 ? locale.split('-')[1].toUpperCase() : ''] ??
        locale;
    final q = {'very high': 'muy alta calidad', 'high': 'alta calidad'}[quality];
    return [country, _shortName(name), ?q, if (network) 'necesita Internet'].join(' · ');
  }

  static String _shortName(String n) {
    // Google: «es-es-x-eea-local» → «eea»
    final m = RegExp(r'-x-([a-z]+)-').firstMatch(n);
    return m != null ? 'voz ${m[1]!.toUpperCase()}' : n;
  }
}

class VoiceReader {
  final _tts = FlutterTts();
  bool _ready = false;
  String? voiceName;
  Future<void> _queue = Future.value();
  final _pending = <String, Future<bool>>{};

  static const _settings = MethodChannel('es.podcarp.app/settings');

  Future<void> _init() async {
    if (_ready) return;
    await _tts.awaitSynthCompletion(true);
    await _tts.awaitSpeakCompletion(true);
    _ready = true;
  }

  /// Voces instaladas para un idioma («es»).
  Future<List<VoiceInfo>> voices(String lang) async {
    await _init();
    final list = (await _tts.getVoices as List?) ?? [];
    final out = [
      for (final v in list.cast<Map>())
        if ((v['locale'] ?? '').toString().toLowerCase().startsWith(lang == 'all' ? 'es' : lang))
          VoiceInfo(v['name'].toString(), v['locale'].toString(),
              quality: (v['quality'] ?? '').toString(), network: v['network_required']?.toString() == '1'),
    ];
    // Primero las de España, las que no necesitan Internet y las de más calidad.
    int score(VoiceInfo v) =>
        (v.locale.toLowerCase().endsWith('es') ? 0 : 10) + (v.network ? 5 : 0) + (v.quality == 'very high' ? 0 : v.quality == 'high' ? 1 : 2);
    out.sort((a, b) => score(a).compareTo(score(b)));
    return out;
  }

  Future<void> _applyVoice(String lang) async {
    if (voiceName != null) {
      final v = (await voices(lang)).where((v) => v.name == voiceName).firstOrNull;
      if (v != null) {
        await _tts.setVoice({'name': v.name, 'locale': v.locale});
        return;
      }
    }
    await _tts.setLanguage(lang == 'all' || lang.isEmpty ? 'es-ES' : (lang == 'es' ? 'es-ES' : lang));
  }

  /// Lee una frase de prueba con la voz elegida.
  Future<void> sample(String lang) async {
    await _init();
    await _applyVoice(lang);
    await _tts.setSpeechRate(0.5);
    await _tts.speak('Hola. Esta es la voz con la que PodCarp leerá tus libros.');
  }

  Future<void> stopSample() => _tts.stop();

  /// Abre los ajustes de voz de Android (para descargar voces mejores).
  Future<void> openSystemSettings() => _settings.invokeMethod('openTtsSettings');

  /// Archivo de audio del trozo [index] (puede no existir todavía).
  Future<String> audioPath(Book book, int index) async {
    final dir = await _audioDir(book);
    return '${dir.path}/$index.wav';
  }

  Future<Directory> _audioDir(Book book) async {
    final base = await getTemporaryDirectory();
    return Directory('${base.path}/voice/${book.id.replaceAll(RegExp(r'[^\w]'), '_')}');
  }

  /// Se asegura de que el audio del trozo [index] exista (lo crea si hace falta).
  Future<bool> ensure(Book book, int index) {
    final key = '${book.id}#$index';
    return _pending[key] ??= _ensure(book, index).whenComplete(() => _pending.remove(key));
  }

  Future<bool> _ensure(Book book, int index) async {
    final out = File(await audioPath(book, index));
    if (await out.exists() && await out.length() > 2000) return true;
    final textFile = File('${(await VoiceSource.textDir(book)).path}/$index.txt');
    if (!await textFile.exists()) return false;
    final text = await textFile.readAsString();
    // Una sola conversión a la vez: la voz de Android no admite varias en paralelo.
    final done = Completer<bool>();
    _queue = _queue.then((_) async {
      try {
        await _init();
        await out.parent.create(recursive: true);
        await _applyVoice((book.language ?? 'es').split(',').first.trim());
        await _tts.setSpeechRate(0.5); // velocidad normal; la velocidad se cambia en el reproductor
        final tmp = File('${out.path}.tmp');
        if (await tmp.exists()) await tmp.delete();
        // Si la voz se queda colgada no debe bloquear todos los trozos siguientes.
        await _tts.synthesizeToFile(text, tmp.path, true).timeout(const Duration(seconds: 120));
        // La conversión termina un poco después de avisar en algunos móviles: se espera al archivo.
        for (var i = 0; i < 50 && (!await tmp.exists() || await tmp.length() < 2000); i++) {
          await Future.delayed(const Duration(milliseconds: 200));
        }
        if (await tmp.exists() && await tmp.length() >= 2000) {
          await tmp.rename(out.path);
          done.complete(true);
        } else {
          done.complete(false);
        }
      } catch (_) {
        if (!done.isCompleted) done.complete(false);
      }
    });
    return done.future;
  }

  int _turn = 0;

  /// Prepara los siguientes trozos y borra los que ya quedan lejos (ocupan bastante).
  Future<void> prepareAround(Book book, int index, {int ahead = 2}) async {
    final total = book.tracks?.length ?? 0;
    final turn = ++_turn;
    for (var i = index; i <= index + ahead && i < total; i++) {
      if (turn != _turn) return; // ya se saltó a otro sitio: no se prepara lo que no va a sonar
      await ensure(book, i);
    }
    if (turn != _turn) return;
    final dir = await _audioDir(book);
    if (!await dir.exists()) return;
    // El audio de otros libros ya no hace falta (unos 50 MB cada uno); se vuelve a crear si se retoman.
    await for (final d in dir.parent.list()) {
      if (d is Directory && d.path != dir.path) {
        try {
          await d.delete(recursive: true);
        } catch (_) {}
      }
    }
    await for (final f in dir.list()) {
      final n = int.tryParse(f.uri.pathSegments.last.split('.').first);
      if (n != null && (n < index - 1 || n > index + ahead + 1)) {
        try {
          await f.delete();
        } catch (_) {}
      }
    }
  }

  /// Borra todo el audio creado (al cambiar de voz, para que se use la nueva).
  Future<void> clearAudio() async {
    final dir = Directory('${(await getTemporaryDirectory()).path}/voice');
    if (await dir.exists()) await dir.delete(recursive: true);
  }
}
