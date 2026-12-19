// Reproductor: usa just_audio para sonar y audio_service para la notificación,
// la pantalla de bloqueo y los botones de los auriculares Bluetooth.

import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

import '../models/book.dart';
import 'db.dart';
import 'voice.dart';

/// Temporizador de apagado: minutos o «al final del capítulo».
class SleepTimerState {
  const SleepTimerState({this.endsAt, this.endOfChapter = false});
  final DateTime? endsAt;
  final bool endOfChapter;
  bool get active => endsAt != null || endOfChapter;
}

class PodcarpAudioHandler extends BaseAudioHandler with SeekHandler {
  PodcarpAudioHandler(this._db) {
    _init();
  }

  final Db _db;
  final player = AudioPlayer();

  /// Voz de Android para los libros de texto.
  final voice = VoiceReader();

  /// true mientras la voz prepara el primer trozo de un libro.
  final preparingVoice = ValueNotifier(false);
/// Cuenta las cargas de libros, para saber si una ya quedó anticuada.
  int _loadId = 0;
    bool _recovering = false;

  /// Libro que está sonando (null si no hay ninguno).
  final currentBook = ValueNotifier<Book?>(null);
  final sleepTimer = ValueNotifier<SleepTimerState>(const SleepTimerState());

  /// Segundos que saltan los botones ⟲ y ⟳ (se cambian en Ajustes).
  int skipBackSeconds = 15;
  int skipForwardSeconds = 30;

  /// Se llama cuando cambia el progreso guardado (para refrescar pantallas).
  final progressChanged = ValueNotifier<int>(0);

  /// Qué hacer si se pulsa play sin libro cargado (widget, auriculares): continuar el último.
  Future<void> Function()? onResumeLast;

  /// Avisa al widget de la pantalla de inicio de cada cambio.
  void Function()? onStateChanged;

  Timer? _saveTimer;
  Timer? _sleep;

  Future<void> _init() async {
    final session = await AudioSession.instance;
    await session.configure(const AudioSessionConfiguration.speech());
    // Pausa al desconectar los auriculares.
    session.becomingNoisyEventStream.listen((_) => pause());

    player.playbackEventStream.listen((_) => _broadcastState(), onError: (Object e, StackTrace st) => _onError());
    player.playingStream.listen((playing) {
      _broadcastState();
      if (playing) {
        _saveTimer ??= Timer.periodic(const Duration(seconds: 5), (_) => saveProgress());
      } else {
        _saveTimer?.cancel();
        _saveTimer = null;
        saveProgress();
      }
    });
    player.currentIndexStream.listen((i) {
      final book = currentBook.value;
      if (book == null || i == null) return;
      final q = queue.value;
      if (i < q.length) mediaItem.add(q[i]);
      // Libros leídos por la voz: se preparan los trozos siguientes.
      if (book.isVoice) voice.prepareAround(book, i);
      // Temporizador «al final del capítulo»: al empezar el siguiente, se pausa.
      if (sleepTimer.value.endOfChapter && _lastIndex != null && i != _lastIndex) {
        player.pause();
        player.seek(Duration.zero, index: i);
        sleepTimer.value = const SleepTimerState();
      }
      _lastIndex = i;
      saveProgress();
    });
    player.processingStateStream.listen((s) async {
      if (s == ProcessingState.completed) {
        await saveProgress(); // queda marcado como ✓ ESCUCHADO
        await player.pause();
      }
    });
    player.durationStream.listen((d) {
      final item = mediaItem.value;
      if (item != null && d != null && item.duration != d) mediaItem.add(item.copyWith(duration: d));
    });
  }

  int? _lastIndex;

  /// Empieza a reproducir un libro desde el capítulo [track] y la posición [position].
  /// [localFiles] sustituye URLs por archivos descargados (índice → ruta).
  Future<void> playBook(Book book, {int track = 0, Duration position = Duration.zero, Map<int, String> localFiles = const {}}) async {
    final tracks = book.tracks ?? [];
    if (tracks.isEmpty) return;
    await saveProgress();
    currentBook.value = book;
    _lastIndex = null;

    final art = book.coverUrl == null
        ? null
        : (book.coverUrl!.startsWith('http') ? Uri.parse(book.coverUrl!) : Uri.file(book.coverUrl!));
    final items = [
      for (var i = 0; i < tracks.length; i++)
        MediaItem(
          id: '${book.id}#$i',
          title: tracks[i].title,
          album: book.title,
          artist: book.author,
          artUri: art,
          duration: tracks[i].duration,
        ),
    ];
    queue.add(items);
    mediaItem.add(items[track.clamp(0, items.length - 1)]);

    if (book.isVoice) {
      // El primer trozo tiene que estar listo antes de empezar; el resto se prepara sonando.
      preparingVoice.value = true;
      final ok = await voice.ensure(book, track).whenComplete(() => preparingVoice.value = false);
      if (!ok) throw Exception('La voz de Android no pudo leer el texto');
      localFiles = {for (var i = 0; i < tracks.length; i++) i: await voice.audioPath(book, i)};
      voice.prepareAround(book, track);
    }

    final sources = <AudioSource>[];
    for (var i = 0; i < tracks.length; i++) {
      final t = tracks[i];
      final path = localFiles[i];
      AudioSource src = book.isVoice
          ? AudioSource.file(path!)
          : path != null && File(path).existsSync()
          ? AudioSource.file(path)
          : (t.isLocal ? AudioSource.file(t.uri) : AudioSource.uri(Uri.parse(t.uri)));
      if (t.clipStart != null) {
        src = ClippingAudioSource(child: src as UriAudioSource, start: t.clipStart, end: t.clipEnd);
      }
      sources.add(src);
    }
    // Si mientras carga se pide otro libro, la carga anterior se corta con un error: no es un fallo.
    final id = ++_loadId;
    try {
      await player.setAudioSources(sources, initialIndex: track.clamp(0, sources.length - 1), initialPosition: position);
    } catch (_) {
      if (id != _loadId) return;
      rethrow;
    }
    if (id != _loadId) return;
    play();
  }

  /// Si el reproductor llega a un trozo de voz que aún no está listo, espera y sigue.
  Future<void> _onError() async {
    final book = currentBook.value;
    final i = player.currentIndex;
    if (book == null || !book.isVoice || i == null || _recovering) return;
    _recovering = true;
    try {
      if (await voice.ensure(book, i)) await playBook(book, track: i);
    } catch (_) {
    } finally {
      _recovering = false;
    }
  }

  /// Guarda dónde vas en la base de datos.
  Future<void> saveProgress() async {
    final book = currentBook.value;
    final i = player.currentIndex;
    if (book == null || i == null) return;
    final finished = player.processingState == ProcessingState.completed;
    await _db.saveProgress(book, finished ? 0 : i, finished ? Duration.zero : player.position, finished: finished);
    progressChanged.value++;
  }

  // ---------- Controles (los usan la app, la notificación y los auriculares) ----------
  @override
  Future<void> play() async {
    if (currentBook.value == null) {
      await onResumeLast?.call();
      return;
    }
    await player.play();
  }

  @override
  Future<void> pause() => player.pause();

  @override
  Future<void> stop() async {
    await saveProgress();
    await player.stop();
    currentBook.value = null;
    mediaItem.add(null);
    await super.stop();
  }

  @override
  Future<void> seek(Duration position) => player.seek(position);

  @override
  Future<void> rewind() => _skip(-skipBackSeconds);

  @override
  Future<void> fastForward() => _skip(skipForwardSeconds);

  Future<void> _skip(int seconds) async {
    final d = player.duration;
    var target = player.position + Duration(seconds: seconds);
    if (target < Duration.zero) target = Duration.zero;
    if (d != null && target > d) target = d;
    await player.seek(target);
  }

  @override
  Future<void> skipToNext() => player.hasNext ? player.seekToNext() : Future.value();

  @override
  Future<void> skipToPrevious() async {
    // Como en los reproductores normales: si llevas más de 5 s, vuelve al inicio del capítulo.
    if (player.position > const Duration(seconds: 5) || !player.hasPrevious) {
      await player.seek(Duration.zero);
    } else {
      await player.seekToPrevious();
    }
  }

  @override
  Future<void> skipToQueueItem(int index) => player.seek(Duration.zero, index: index);

  @override
  Future<void> setSpeed(double speed) => player.setSpeed(speed);

  /// Botones de los auriculares Bluetooth: un toque = play/pausa, dos = adelante, tres = atrás.
  @override
  Future<void> click([MediaButton button = MediaButton.media]) async {
    switch (button) {
      case MediaButton.media:
        player.playing ? await pause() : await play();
      case MediaButton.next:
        await fastForward();
      case MediaButton.previous:
        await rewind();
    }
  }

  // ---------- Temporizador de apagado ----------
  void setSleepMinutes(int minutes) {
    _sleep?.cancel();
    final end = DateTime.now().add(Duration(minutes: minutes));
    sleepTimer.value = SleepTimerState(endsAt: end);
    _sleep = Timer(Duration(minutes: minutes), () {
      player.pause();
      sleepTimer.value = const SleepTimerState();
    });
  }

  void setSleepEndOfChapter() {
    _sleep?.cancel();
    sleepTimer.value = const SleepTimerState(endOfChapter: true);
  }

  void cancelSleep() {
    _sleep?.cancel();
    sleepTimer.value = const SleepTimerState();
  }

  /// Envía el estado a la notificación y a la pantalla de bloqueo.
  bool _lastPlaying = false;
  int? _lastIdx;

  void _broadcastState() {
    final playing = player.playing;
    if (playing != _lastPlaying || player.currentIndex != _lastIdx) {
      _lastPlaying = playing;
      _lastIdx = player.currentIndex;
      onStateChanged?.call();
    }
    playbackState.add(playbackState.value.copyWith(
      controls: [
        MediaControl.rewind,
        if (playing) MediaControl.pause else MediaControl.play,
        MediaControl.fastForward,
        MediaControl.skipToNext,
      ],
      systemActions: const {
        MediaAction.seek,
        MediaAction.seekForward,
        MediaAction.seekBackward,
        MediaAction.skipToQueueItem,
      },
      androidCompactActionIndices: const [0, 1, 2],
      processingState: const {
        ProcessingState.idle: AudioProcessingState.idle,
        ProcessingState.loading: AudioProcessingState.loading,
        ProcessingState.buffering: AudioProcessingState.buffering,
        ProcessingState.ready: AudioProcessingState.ready,
        ProcessingState.completed: AudioProcessingState.completed,
      }[player.processingState]!,
      playing: playing,
      updatePosition: player.position,
      bufferedPosition: player.bufferedPosition,
      speed: player.speed,
      queueIndex: player.currentIndex,
    ));
  }
}
