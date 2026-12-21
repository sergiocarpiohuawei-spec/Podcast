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

/// Cuánto retroceder al volver, según el tiempo que lleva parado, para coger el hilo.
Duration rewindAfter(Duration away) => Duration(
    seconds: away >= const Duration(days: 1)
        ? 30
        : away >= const Duration(hours: 1)
            ? 20
            : away >= const Duration(minutes: 5)
                ? 10
                : 0);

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

  /// true cuando lo que tiene el reproductor es [currentBook] (no mientras carga).
  bool _loaded = false;

  /// La última carga falló o se cortó: hay que volver a cargar antes de sonar.
  bool _failed = false;

  /// Si al terminar de cargar tiene que sonar (false si se pulsó pausa mientras tanto).
  bool _wantPlay = false;

  // Punto por donde (volver a) empezar.
  int _targetTrack = 0;
  Duration _targetPosition = Duration.zero;
  Map<int, String> _localFiles = const {};

  Timer? _retry;
  int _retries = 0;
  DateTime? _lastFailure;

  /// true mientras se intenta recuperar el audio tras un corte (para avisar en pantalla).
  final reconnecting = ValueNotifier(false);

  /// Libro que está sonando (null si no hay ninguno).
  final currentBook = ValueNotifier<Book?>(null);
  final sleepTimer = ValueNotifier<SleepTimerState>(const SleepTimerState());

  /// Segundos que saltan los botones ⟲ y ⟳ (se cambian en Ajustes).
  int skipBackSeconds = 15;
  int skipForwardSeconds = 30;

  /// Retroceder un poco al volver de una pausa larga (se cambia en Ajustes).
  bool rewindOnResume = true;

  /// Desde cuándo está en pausa (null si suena o si se ha elegido otro punto a mano).
  DateTime? _pausedAt;

  /// [position] un poco más atrás si se dejó en [since] hace rato.
  Duration backUp(Duration position, DateTime? since) {
    if (!rewindOnResume || since == null) return position;
    final p = position - rewindAfter(DateTime.now().difference(since));
    return p.isNegative ? Duration.zero : p;
  }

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

    player.playbackEventStream.listen((_) => _broadcastState());
    player.errorStream.listen((_) => _onError());
    player.playingStream.listen((playing) {
      _broadcastState();
      _pausedAt = playing ? null : DateTime.now();
      if (playing) {
        _saveTimer ??= Timer.periodic(const Duration(seconds: 5), (_) => _savePosition());
      } else {
        _saveTimer?.cancel();
        _saveTimer = null;
        saveProgress();
      }
    });
    player.currentIndexStream.listen((i) {
      final book = currentBook.value;
      if (book == null || i == null || !_loaded) return;
      final q = queue.value;
      if (i < q.length) mediaItem.add(q[i]);
      // Libros leídos por la voz: se preparan los trozos siguientes.
      if (book.isVoice) voice.prepareAround(book, i);
      // Temporizador «al final del capítulo»: al empezar el siguiente, se pausa.
      if (sleepTimer.value.endOfChapter && _lastIndex != null && i != _lastIndex) {
        pause();
        player.seek(Duration.zero, index: i);
        sleepTimer.value = const SleepTimerState();
      }
      _lastIndex = i;
      saveProgress();
    });
    player.processingStateStream.listen((s) async {
      if (s == ProcessingState.completed) {
        await saveProgress(); // queda marcado como ✓ ESCUCHADO
        if (sleepTimer.value.endOfChapter) sleepTimer.value = const SleepTimerState();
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
    final saving = saveProgress(); // lo que sonaba hasta ahora
    final id = ++_loadId;
    // Desde aquí hasta que cargue no se guarda nada: si no, el capítulo y el minuto del
    // libro anterior se apuntarían en el nuevo.
    _loaded = false;
    _wantPlay = true;
    _cancelRetry();
    track = track.clamp(0, tracks.length - 1);
    _targetTrack = track;
    _targetPosition = position;
    _localFiles = localFiles;
    currentBook.value = book;
    await saving;
    // El libro anterior se calla ya, sin esperar a que cargue el nuevo.
    if (player.playing) await player.pause();
    if (id != _loadId) return;
    _pausedAt = null;

    final art = book.coverUrl == null || book.coverUrl!.isEmpty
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
    mediaItem.add(items[track]);
    await _load(id);
  }

  /// Carga [currentBook] en el punto apuntado en [_targetTrack] y [_targetPosition].
  Future<void> _load(int id) async {
    final book = currentBook.value!;
    final tracks = book.tracks!;
    final track = _targetTrack;
    try {
      var files = _localFiles;
      if (book.isVoice) {
        // El primer trozo tiene que estar listo antes de empezar; el resto se prepara sonando.
        preparingVoice.value = true;
        final bool ok;
        try {
          ok = await voice.ensure(book, track);
        } finally {
          if (id == _loadId) preparingVoice.value = false;
        }
        if (id != _loadId) return;
        if (!ok) throw Exception('La voz de Android no pudo leer el texto');
        files = {for (var i = 0; i < tracks.length; i++) i: await voice.audioPath(book, i)};
        voice.prepareAround(book, track);
      }

      final sources = <AudioSource>[];
      for (var i = 0; i < tracks.length; i++) {
        final t = tracks[i];
        final path = files[i];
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
      if (id != _loadId) return;
      await player.setAudioSources(sources, initialIndex: track, initialPosition: _targetPosition);
    } catch (_) {
      // Si mientras carga se pide otro libro, la carga anterior se corta con un error: no es un fallo.
      if (id != _loadId) return;
      _failed = true;
      rethrow;
    }
    if (id != _loadId) return;
    _failed = false;
    _loaded = true;
    _lastIndex = track;
    await _db.saveProgress(book, track, _targetPosition);
    progressChanged.value++;
    if (id == _loadId && _wantPlay) unawaited(player.play());
  }

  /// Algo se cortó mientras sonaba: internet, un archivo borrado o un trozo de voz sin preparar.
  /// Se recuerda el punto exacto y se vuelve a intentar solo, cada vez más espaciado.
  void _onError() {
    if (!_loaded || currentBook.value == null) return; // los fallos al cargar los trata _load
    _targetTrack = player.currentIndex ?? _targetTrack;
    _targetPosition = player.position;
    saveProgress();
    _loaded = false;
    _failed = true;
    _wantPlay = player.playing;
    if (!_wantPlay) return; // en pausa: se recargará al pulsar play
    // Si lleva un rato sonando bien, es un corte nuevo y se empieza a contar otra vez.
    if (_lastFailure == null || DateTime.now().difference(_lastFailure!) > const Duration(minutes: 2)) _retries = 0;
    _scheduleRetry();
  }

  static const _retryDelays = [0, 2, 5, 10, 15, 30, 30, 60, 60, 60];

  void _scheduleRetry() {
    _lastFailure = DateTime.now();
    if (_retries >= _retryDelays.length) {
      _cancelRetry();
      pause(); // se rinde: al pulsar play lo intenta otra vez desde el mismo punto
      return;
    }
    reconnecting.value = _retries > 0; // el primer intento es inmediato: no hace falta avisar
    final id = _loadId;
    _retry?.cancel();
    _retry = Timer(Duration(seconds: _retryDelays[_retries++]), () async {
      if (id != _loadId || !_failed) return;
      try {
        await _load(id);
        if (id == _loadId) reconnecting.value = false;
      } catch (_) {
        if (id == _loadId && _wantPlay) _scheduleRetry();
      }
    });
  }

  void _cancelRetry() {
    _retry?.cancel();
    _retry = null;
    _retries = 0;
    _lastFailure = null;
    reconnecting.value = false;
  }

  /// ¿Está este libro cargado y listo para seguir?
  bool isLoaded(Book book) => _loaded && currentBook.value?.id == book.id;

  /// Guarda dónde vas en la base de datos.
  Future<void> saveProgress() async {
    final book = currentBook.value;
    final i = player.currentIndex;
    if (book == null || i == null || !_loaded) return;
    final finished = player.processingState == ProcessingState.completed;
    await _db.saveProgress(book, finished ? 0 : i, finished ? Duration.zero : player.position, finished: finished);
    progressChanged.value++;
  }

  /// Cada 5 s mientras suena: solo apunta el minuto, sin refrescar pantallas (gasta menos batería).
  Future<void> _savePosition() async {
    final book = currentBook.value;
    final i = player.currentIndex;
    if (book == null || i == null || !_loaded || player.processingState == ProcessingState.completed) return;
    await _db.updatePosition(book.id, i, player.position);
  }

  // ---------- Controles (los usan la app, la notificación y los auriculares) ----------
  @override
  Future<void> play() async {
    if (currentBook.value == null) {
      await onResumeLast?.call();
      return;
    }
    _wantPlay = true;
    final since = _pausedAt;
    _pausedAt = null;
    if (_failed) {
      _targetPosition = backUp(_targetPosition, since);
      // Se cortó o no cargó: se vuelve a intentar desde el mismo punto.
      _cancelRetry();
      _scheduleRetry();
      return;
    }
    if (!_loaded) return; // está cargando: sonará al terminar
    // Libro terminado: play lo empieza de nuevo.
    if (player.processingState == ProcessingState.completed) {
      await player.seek(Duration.zero, index: 0);
    } else {
      final to = backUp(player.position, since);
      if (to != player.position) await player.seek(to);
    }
    await player.play();
  }

  @override
  Future<void> pause() {
    _wantPlay = false;
    _cancelRetry();
    return player.pause();
  }

  @override
  Future<void> stop() async {
    final saving = saveProgress();
    _loadId++;
    _loaded = false;
    _failed = false;
    _wantPlay = false;
    _cancelRetry();
    cancelSleep();
    await saving;
    await player.stop();
    currentBook.value = null;
    mediaItem.add(null);
    await super.stop();
  }

  @override
  Future<void> seek(Duration position) async {
    _pausedAt = null; // si se elige el punto a mano, no se retrocede
    if (!_loaded) {
      _targetPosition = position; // se aplicará al terminar de cargar
      return;
    }
    await player.seek(position);
  }

  @override
  Future<void> rewind() => _skip(-skipBackSeconds);

  @override
  Future<void> fastForward() => _skip(skipForwardSeconds);

  Future<void> _skip(int seconds) async {
    final d = player.duration;
    var target = player.position + Duration(seconds: seconds);
    if (target < Duration.zero) target = Duration.zero;
    if (d != null && target > d) target = d;
    await seek(target);
  }

  @override
  Future<void> skipToNext() async {
    _pausedAt = null;
    if (!player.hasNext) return;
    _lastIndex = null; // salto a mano: no cuenta como «final del capítulo»
    await player.seekToNext();
  }

  @override
  Future<void> skipToPrevious() async {
    _pausedAt = null;
    // Como en los reproductores normales: si llevas más de 5 s, vuelve al inicio del capítulo.
    if (player.position > const Duration(seconds: 5) || !player.hasPrevious) {
      await player.seek(Duration.zero);
    } else {
      _lastIndex = null;
      await player.seekToPrevious();
    }
  }

  @override
  Future<void> skipToQueueItem(int index) => skipTo(index);

  /// Va a un capítulo y a un punto dentro de él.
  Future<void> skipTo(int index, [Duration position = Duration.zero]) async {
    _pausedAt = null;
    if (!_loaded) {
      // Sin cargar (cargando o tras un corte): se vuelve a cargar en ese capítulo.
      final book = currentBook.value;
      if (book == null) return;
      try {
        await playBook(book, track: index, position: position, localFiles: _localFiles);
      } catch (_) {
        if (_failed && _wantPlay) _scheduleRetry();
      }
      return;
    }
    _lastIndex = null;
    await player.seek(position, index: index);
  }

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
      pause();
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
