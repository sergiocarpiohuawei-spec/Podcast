// Descargas para escuchar sin conexión. Se guardan en el almacenamiento interno de la app.
// Las hace Android en segundo plano (background_downloader), así que siguen aunque se cierre
// la app. Aquí se encargan, se sigue su progreso y se apunta en la base de datos lo que hay.

import 'dart:async';
import 'dart:io';

import 'package:background_downloader/background_downloader.dart' hide Database;
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/book.dart';
import 'db.dart';

/// Cómo va la descarga de un libro.
class DownloadState {
  const DownloadState(this.progress, {this.waiting = false});
  final double progress; // 0..1

  /// Encargada pero parada: espera al wifi, a que vuelva internet o a que acabe otra.
  final bool waiting;

  String get label => waiting ? 'En espera' : '${(progress * 100).round()} %';
}

/// Cómo terminó una descarga.
enum DownloadResult { done, cancelled, failed }

/// Un libro descargándose.
class _Job {
  _Job(this.book, this.dir);
  final Book book;
  final Directory dir;
  final pending = <int>{}; // capítulos que faltan
  final running = <int, double>{}; // capítulos bajando ahora y cuánto llevan
  final started = DateTime.now();
  /// Última vez que se vio avanzar mirando los archivos. Al cerrar y volver a abrir la app,
  /// Android puede seguir bajando sin mandar los avisos de progreso.
  DateTime? lastAdvance;
  int saved = -1; // capítulos enteros la última vez que se miró
  bool failed = false;
  bool cancelled = false;
  bool delete = false; // al parar, borrar también lo descargado
  final result = Completer<DownloadResult>();

  bool get advancing => lastAdvance != null && DateTime.now().difference(lastAdvance!) < const Duration(seconds: 25);

  DownloadState get state {
    final total = book.tracks?.length ?? 0;
    final done = total - pending.length + running.values.fold<double>(0, (a, b) => a + b);
    return DownloadState(total == 0 ? 0 : (done / total).clamp(0, 1).toDouble(), waiting: running.isEmpty && !advancing);
  }
}

class Downloads {
  Downloads(this._db);
  final Db _db;
  final _client = http.Client();
  final _fd = FileDownloader();
  final _jobs = <String, _Job>{};
  Timer? _tick;

  /// Descargas en curso: id del libro → cómo va.
  final active = ValueNotifier<Map<String, DownloadState>>({});

  /// En Android 14 o posterior, 0 = «descarga pedida por la persona»: no se corta al quitar
  /// la app de recientes. En los anteriores, prioridad normal (Android la retoma solo).
  int _priority = 5;

  /// Descargar solo con wifi (Ajustes › Descargas).
  bool wifiOnly = true;

  /// Cambia cada vez que termina o se borra una descarga.
  final changed = ValueNotifier<int>(0);

  /// Se llama al abrir la app: recoge lo que se haya descargado con ella cerrada.
  Future<void> init({required bool wifiOnly}) async {
    this.wifiOnly = wifiOnly;
    await _forgetMissing();
    await _fd.configure(globalConfig: [
      (Config.holdingQueue, (3, null, null)), // tres capítulos a la vez como mucho
      (Config.requestTimeout, const Duration(seconds: 30)),
      (Config.checkAvailableSpace, 200), // que no llene el móvil
    ]);
    if ((int.tryParse(await _fd.platformVersion()) ?? 0) >= 34) _priority = 0;
    _fd.updates.listen(_onUpdate);
    await _sync();
    // Solo si cambió: aplicarlo obliga a volver a encargar lo que esté en marcha.
    if (await _fd.getRequireWiFiSetting() != _wifi) await _applyWifi();
    await _fd.start(autoCleanDatabase: true);
    for (final row in await _db.downloads()) {
      final b = Book.decode(row['json'] as String);
      if (!_jobs.containsKey(b.id)) await _saveRow(b, Directory(row['dir'] as String));
    }
    changed.value++;
    // A los 5 s se vuelven a encargar las que Android hubiera perdido.
    Timer(const Duration(seconds: 10), _sync);
  }

  Future<void> setWifiOnly(bool v) async {
    wifiOnly = v;
    await _applyWifi();
    // Al cambiarlo, Android cancela y vuelve a encargar las descargas en curso.
    Timer(const Duration(seconds: 3), _sync);
  }

  RequireWiFi get _wifi => wifiOnly ? RequireWiFi.forAllTasks : RequireWiFi.forNoTasks;
  Future<void> _applyWifi() => _fd.requireWiFi(_wifi);

  Future<Directory> _dirFor(Book b) async {
    final base = await getApplicationSupportDirectory();
    return Directory(p.join(base.path, 'downloads', b.id.hashCode.toUnsigned(32).toString()));
  }

  /// Tamaño aproximado del libro (para avisar antes de descargar). Tarda 6 s como mucho.
  Future<int?> estimateSize(Book b) async {
    final tracks = b.tracks ?? [];
    if (tracks.isEmpty) return null;
    // Se consultan a la vez unos 6 capítulos y se extrapola con los que respondan.
    final step = (tracks.length / 6).ceil();
    final sizes = await Future.wait([
      for (var i = 0; i < tracks.length; i += step)
        _client
            .head(Uri.parse(tracks[i].uri))
            .timeout(const Duration(seconds: 6))
            .then<int?>((r) => r.statusCode == 200 ? int.tryParse(r.headers['content-length'] ?? '') : null)
            .catchError((_) => null),
    ]);
    final known = sizes.whereType<int>().where((n) => n > 0).toList();
    if (known.isEmpty) return null;
    return (known.reduce((a, b) => a + b) / known.length * tracks.length).round();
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
  Future<void> _forgetMissing() async {
    for (final row in await _db.downloads()) {
      if (!await Directory(row['dir'] as String).exists()) await _db.deleteDownload(row['id'] as String);
    }
  }

  /// Apunta en la base de datos los capítulos que hay de verdad en la carpeta.
  Future<int> _saveRow(Book b, Directory dir) async {
    var done = 0, bytes = 0;
    await for (final f in dir.list()) {
      if (f is! File || int.tryParse(p.basenameWithoutExtension(f.path)) == null || f.path.endsWith('.part')) continue;
      done++;
      bytes += await f.length();
    }
    await _db.saveDownload(b, dir.path, done, b.tracks?.length ?? 0, bytes);
    return done;
  }

  /// Encarga a Android los capítulos que falten. Termina cuando acaba la descarga
  /// (si se cierra la app, sigue sola).
  Future<DownloadResult> download(Book b) async {
    final tracks = b.tracks ?? [];
    final now = _jobs[b.id];
    if (now != null) return now.result.future;
    if (tracks.isEmpty) return DownloadResult.failed;
    final old = await _db.download(b.id);
    final dir = old != null ? Directory(old['dir'] as String) : await _dirFor(b);
    if (_jobs.containsKey(b.id)) return _jobs[b.id]!.result.future;
    final job = _jobs[b.id] = _Job(b, dir);
    try {
      await dir.create(recursive: true);
      await _reorder(dir, await localFiles(b));
      // Se apunta ya, para que aparezca en Biblioteca › Descargas desde el principio.
      await _saveRow(b, dir);
      final have = await localFiles(b);
      job.pending.addAll([for (var i = 0; i < tracks.length; i++) if (!have.containsKey(i)) i]);
      _publish();
      changed.value++;
      final group = p.basename(dir.path);
      _fd.configureNotificationForGroup(
        group,
        running: TaskNotification(b.title, 'Descargando: {numFinished} de {numTotal} capítulos'),
        complete: TaskNotification(b.title, 'Descargado. Ya puedes escucharlo sin internet.'),
        error: TaskNotification(b.title, 'No se pudieron descargar {numFailed} capítulos.'),
        progressBar: true,
        groupNotificationId: group,
      );
      final ok = await _fd.enqueueAll([
        for (final i in job.pending)
          DownloadTask(
            url: tracks[i].uri,
            filename: '$i${_ext(tracks[i].uri)}',
            directory: 'downloads/$group',
            baseDirectory: BaseDirectory.applicationSupport,
            group: group,
            metaData: b.id,
            updates: Updates.statusAndProgress,
            retries: 8,
            priority: _priority,
            allowPause: true, // los capítulos muy largos se bajan por tramos
          ),
      ]);
      if (ok.contains(false)) job.failed = true;
      if (job.pending.isEmpty || !ok.contains(true)) {
        await _finish(b.id);
      } else if (job.cancelled) {
        await _stop(b.id); // se canceló mientras se encargaba
      } else {
        _tick ??= Timer.periodic(const Duration(seconds: 8), (_) => _sync());
      }
    } catch (_) {
      job.failed = true;
      await _finish(b.id);
    }
    return job.result.future;
  }

  static String _ext(String uri) {
    final e = p.extension(Uri.parse(uri).path);
    return e.isEmpty ? '.mp3' : e;
  }

  Future<void> _onUpdate(TaskUpdate u) async {
    final id = u.task.metaData;
    final job = _jobs[id];
    final i = int.tryParse(p.basenameWithoutExtension(u.task.filename));
    if (job == null || i == null) return; // lo recoge _sync o ya se apuntó al abrir
    switch (u) {
      case TaskProgressUpdate(:final progress):
        // Los negativos son avisos de estado, no avance.
        if (progress < 0 || !job.pending.contains(i)) return;
        job.running[i] = progress;
      case TaskStatusUpdate(:final status):
        switch (status) {
          case TaskStatus.running:
            if (job.pending.contains(i)) job.running.putIfAbsent(i, () => 0);
          case TaskStatus.complete:
            job.running.remove(i);
            job.pending.remove(i);
            if (!job.cancelled) {
              await _saveRow(job.book, job.dir);
              changed.value++;
            }
          case TaskStatus.failed || TaskStatus.notFound:
            job.running.remove(i);
            job.pending.remove(i);
            job.failed = true;
          case TaskStatus.canceled:
            job.running.remove(i);
            // No lo canceló la persona (p. ej. al cambiar «solo con wifi»): se mira qué queda.
            if (!job.cancelled) Timer(const Duration(seconds: 3), _sync);
          case TaskStatus.enqueued || TaskStatus.waitingToRetry || TaskStatus.paused:
            job.running.remove(i);
        }
    }
    if (_jobs[id] != job) return;
    if (job.pending.isEmpty && !job.cancelled) {
      await _finish(id);
    } else {
      _publish();
    }
  }

  /// Pone al día la lista con lo que Android tiene encargado de verdad.
  Future<void> _sync() async {
    final Map<String, Set<int>> tasks = {};
    for (final t in await _fd.allTasks(allGroups: true)) {
      final i = int.tryParse(p.basenameWithoutExtension(t.filename));
      if (i != null && t.metaData.isNotEmpty) (tasks[t.metaData] ??= {}).add(i);
    }
    for (final e in tasks.entries) {
      final id = e.key;
      final row = await _db.download(id);
      if (row == null) {
        if (!_jobs.containsKey(id)) await _cancelTasks(id); // de un libro ya borrado
        continue;
      }
      final job = _jobs[id] ??= _Job(Book.decode(row['json'] as String), Directory(row['dir'] as String));
      if (job.cancelled) continue;
      final have = await localFiles(job.book);
      job.pending
        ..clear()
        ..addAll(e.value.where((i) => !have.containsKey(i)));
      job.running.removeWhere((i, _) => !job.pending.contains(i));
      if (have.length != job.saved) {
        if (job.saved >= 0 && have.length > job.saved) job.lastAdvance = DateTime.now();
        job.saved = have.length;
        await _saveRow(job.book, job.dir);
        changed.value++;
      }
    }
    for (final id in _jobs.keys.toList()) {
      final job = _jobs[id];
      if (job == null || job.cancelled || tasks.containsKey(id)) continue;
      if (DateTime.now().difference(job.started) < const Duration(seconds: 20)) continue; // aún encargándose
      // Ya no queda nada en marcha: o se terminó sin avisar o Android lo dejó.
      final have = await localFiles(job.book);
      if (have.length < (job.book.tracks?.length ?? 0)) job.failed = true;
      await _finish(id);
    }
    _publish();
    if (_jobs.isNotEmpty) _tick ??= Timer.periodic(const Duration(seconds: 8), (_) => _sync());
  }

  /// Cierra la descarga de un libro: apunta lo que hay y quita lo que no sirve.
  Future<void> _finish(String id) async {
    final job = _jobs.remove(id);
    if (job == null) return;
    final done = await job.dir.exists() ? await _saveRow(job.book, job.dir) : 0;
    // Sin ningún capítulo entero no hay nada que enseñar.
    if (done == 0 || job.delete) await _remove(id);
    _publish();
    changed.value++;
    job.result.complete(job.cancelled
        ? DownloadResult.cancelled
        : job.failed
            ? DownloadResult.failed
            : DownloadResult.done);
  }

  void _publish() {
    active.value = {for (final e in _jobs.entries) e.key: e.value.state};
    if (_jobs.isEmpty) {
      _tick?.cancel();
      _tick = null;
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

  /// Para la descarga. Los capítulos que ya estén enteros se quedan.
  Future<void> cancel(String id) async {
    final job = _jobs[id];
    if (job == null || job.cancelled) return;
    job.cancelled = true;
    await _stop(id);
  }

  Future<void> _stop(String id) async {
    await _cancelTasks(id);
    await _finish(id);
  }

  Future<void> _cancelTasks(String id) async {
    final ids = [for (final t in await _fd.allTasks(allGroups: true)) if (t.metaData == id) t.taskId];
    if (ids.isNotEmpty) await _fd.cancelTasksWithIds(ids);
  }

  Future<void> delete(String id) async {
    final job = _jobs[id];
    if (job != null) {
      job.delete = true;
      await cancel(id);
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

}

/// «123 MB».
String formatBytes(int bytes) {
  if (bytes >= 1 << 30) return '${(bytes / (1 << 30)).toStringAsFixed(1)} GB';
  if (bytes >= 1 << 20) return '${(bytes / (1 << 20)).round()} MB';
  return '${(bytes / 1024).round()} KB';
}
