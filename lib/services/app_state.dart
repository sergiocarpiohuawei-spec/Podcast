// Punto central de la app: reúne todos los servicios y los ajustes.
// Las pantallas acceden con `app.algo` (por ejemplo `app.player`).

import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:material_ui/material_ui.dart' show ThemeMode;

import '../models/book.dart';
import '../sources/local_library.dart';
import 'catalog.dart';
import 'db.dart';
import 'downloads.dart';
import 'home_widget.dart';
import 'player.dart';
import 'updater.dart';

late final AppState app;

/// Combinación de colores elegida en Ajustes.
enum ColorStyle { podcarp, materialYou }

class AppState {
  final db = Db();
  final catalog = Catalog();
  final updater = Updater();
  final library = LocalLibrary();
  late final Downloads downloads;
  late final PodcarpAudioHandler player;
  late final HomeWidgetSync homeWidget;

  // Ajustes (se guardan en la base de datos al cambiarlos).
  final themeMode = ValueNotifier(ThemeMode.dark);
  final colorStyle = ValueNotifier(ColorStyle.podcarp);
  final language = ValueNotifier('es');
  final speed = ValueNotifier(1.0);
  final wifiOnly = ValueNotifier(true); // descargar solo con wifi
  final rewindOnResume = ValueNotifier(true); // retroceder un poco tras una pausa larga

  // Estado compartido.
  final localBooks = ValueNotifier<List<Book>>([]);
  final folders = ValueNotifier<List<String>>([]);
  final scanning = ValueNotifier<String?>(null); // nombre del libro que se escanea
  final updateAvailable = ValueNotifier<UpdateInfo?>(null);
  final favoritesChanged = ValueNotifier(0);
  final bookmarksChanged = ValueNotifier(0);

  static Future<void> init() async {
    final a = AppState._();
    app = a;
    await a.db.open();
    a.downloads = Downloads(a.db);
    a.player = await AudioService.init(
      builder: () => PodcarpAudioHandler(a.db),
      config: const AudioServiceConfig(
        androidNotificationChannelId: 'es.podcarp.app.audio',
        androidNotificationChannelName: 'Reproducción',
        androidNotificationIcon: 'drawable/ic_stat_podcarp',
        androidNotificationOngoing: true,
        androidStopForegroundOnPause: true,
        rewindInterval: Duration(seconds: 15),
        fastForwardInterval: Duration(seconds: 30),
      ),
    );
    a.homeWidget = HomeWidgetSync(a.db, a.player);
    a.player.onResumeLast = a.resumeLast;
    a.player.onStateChanged = a.homeWidget.update;
    a.player.currentBook.addListener(a.homeWidget.update);
    await a._loadSettings();
    // Sin esperar: la app se abre igual aunque el gestor de descargas tarde o falle.
    unawaited(a.downloads.init(wifiOnly: a.wifiOnly.value).catchError((Object e) => log(e)));
    a.localBooks.value = await a.db.localBooks();
    a.folders.value = await a.db.folders();
    await a.updater.init();
    a.homeWidget.update();
    HomeWidgetSync.listen(a.resumeLast);
    // Si se abrió desde el play del widget, continúa el último libro.
    if (await HomeWidgetSync.takeLaunchAction() == 'resume') a.resumeLast();
    // Comprobación silenciosa de actualizaciones (punto rojo en Ajustes).
    a.updater.check().then((u) {
      if (u.versionCode > a.updater.currentCode) a.updateAvailable.value = u;
    }).catchError((_) {});
  }

  AppState._();

  Future<void> _loadSettings() async {
    final s = await db.allSettings();
    themeMode.value = ThemeMode.values.asNameMap()[s['theme']] ?? ThemeMode.dark;
    colorStyle.value = ColorStyle.values.asNameMap()[s['color']] ?? ColorStyle.podcarp;
    language.value = s['lang'] ?? 'es';
    speed.value = double.tryParse(s['speed'] ?? '') ?? 1.0;
    wifiOnly.value = s['wifiOnly'] != '0';
    rewindOnResume.value = player.rewindOnResume = s['rewindResume'] != '0';
    player.skipBackSeconds = int.tryParse(s['skipBack'] ?? '') ?? 15;
    player.skipForwardSeconds = int.tryParse(s['skipFwd'] ?? '') ?? 30;
    player.voice.voiceName = (s['voice'] ?? '').isEmpty ? null : s['voice'];
    await player.setSpeed(speed.value);
  }

  Future<void> setTheme(ThemeMode m) async {
    themeMode.value = m;
    await db.setSetting('theme', m.name);
  }

  Future<void> setColorStyle(ColorStyle c) async {
    colorStyle.value = c;
    await db.setSetting('color', c.name);
  }

  Future<void> setLanguage(String code) async {
    language.value = code;
    await db.setSetting('lang', code);
  }

  Future<void> setWifiOnly(bool v) async {
    wifiOnly.value = v;
    await db.setSetting('wifiOnly', v ? '1' : '0');
    await downloads.setWifiOnly(v);
  }

  Future<void> setRewindOnResume(bool v) async {
    rewindOnResume.value = player.rewindOnResume = v;
    await db.setSetting('rewindResume', v ? '1' : '0');
  }

  Future<void> setSpeed(double v) async {
    speed.value = v;
    await player.setSpeed(v);
    await db.setSetting('speed', '$v');
  }

  /// Voz de Android para los libros de texto (null = la del sistema).
  Future<void> setVoice(String? name) async {
    player.voice.voiceName = name;
    await db.setSetting('voice', name ?? '');
    await player.voice.clearAudio(); // lo ya preparado se vuelve a crear con la voz nueva
  }

  Future<void> setSkip({int? back, int? forward}) async {
    if (back != null) {
      player.skipBackSeconds = back;
      await db.setSetting('skipBack', '$back');
    }
    if (forward != null) {
      player.skipForwardSeconds = forward;
      await db.setSetting('skipFwd', '$forward');
    }
  }

  // ---------- Carpetas locales ----------

  /// Pide permiso para leer archivos. En Android 11+ es «Acceso a todos los archivos».
  Future<bool> ensureStoragePermission() async {
    if (await Permission.manageExternalStorage.isGranted) return true;
    final r = await Permission.manageExternalStorage.request();
    return r.isGranted;
  }

  /// Abre el selector de carpetas y añade la elegida. Devuelve un mensaje de error o null.
  Future<String?> addFolder() async {
    if (!await ensureStoragePermission()) {
      return 'Sin permiso para leer archivos. Actívalo en Ajustes del móvil › Apps › PodCarp › Permisos.';
    }
    // ignore: deprecated_member_use
    final path = await FilePicker.getDirectoryPath(dialogTitle: 'Elige la carpeta de audiolibros');
    if (path == null) return null;
    await db.addFolder(path);
    folders.value = await db.folders();
    await rescan();
    return null;
  }

  Future<void> removeFolder(String path) async {
    await db.removeFolder(path);
    folders.value = await db.folders();
    await rescan();
  }

  Future<void> rescan() async {
    if (scanning.value != null) return;
    scanning.value = '';
    try {
      // Sin permiso no se puede mirar: se deja la biblioteca como estaba en vez de vaciarla.
      if (folders.value.isNotEmpty && !await ensureStoragePermission()) return;
      final books = await library.scan(folders.value, previous: localBooks.value, onProgress: (n) => scanning.value = n);
      await db.replaceLocalBooks(books);
      localBooks.value = await db.localBooks();
    } finally {
      scanning.value = null;
    }
  }

  /// [theme]: id de la temática, o vacío para «automática».
  Future<void> editLocalBook(Book b, String title, String author, String theme) async {
    await db.setOverride(b.id, title, author, theme);
    localBooks.value = await db.localBooks();
  }

  // ---------- Reproducir ----------

  /// Capítulos de un libro. Sin internet se usan los guardados al descargarlo o al escucharlo.
  Future<Book> details(Book book) async {
    try {
      final full = await catalog.details(book);
      if (full.tracks?.isNotEmpty ?? false) return full;
    } catch (_) {
      final saved = await db.savedBook(book.id);
      if (saved == null) rethrow;
      return saved;
    }
    return await db.savedBook(book.id) ?? book;
  }

  /// Abre un libro donde lo dejaste (o en el capítulo [track] si se indica).
  Future<void> play(Book book, {int? track}) async {
    // Si ya es el libro cargado, sigue sin volver a cargarlo.
    if (track == null && player.isLoaded(book)) {
      await player.setSpeed(speed.value);
      unawaited(player.play());
      return;
    }
    final full = (book.tracks?.isNotEmpty ?? false) ? book : await details(book);
    final prog = await db.progress(full.id);
    final files = await downloads.localFiles(full);
    final at = prog == null || prog.finished ? null : prog.trackIn(full.tracks);
    if (track != null) {
      await player.playBook(full, track: track, localFiles: files);
    } else if (at != null) {
      await player.playBook(full, track: at, position: player.backUp(prog!.position, prog.updatedAt), localFiles: files);
    } else {
      await player.playBook(full, localFiles: files);
    }
    await player.setSpeed(speed.value);
  }

  /// Salta a un punto exacto (marcadores).
  Future<void> playAt(Book book, int track, Duration position) async {
    final full = (book.tracks?.isNotEmpty ?? false) ? book : await details(book);
    if (player.isLoaded(full)) {
      await player.skipTo(track, position);
      unawaited(player.play());
      return;
    }
    await player.playBook(full, track: track, position: position, localFiles: await downloads.localFiles(full));
    await player.setSpeed(speed.value);
  }

  /// Continúa el último libro escuchado (play del widget o de los auriculares sin nada cargado).
  Future<void> resumeLast() async {
    try {
      final last = await db.continueListening();
      if (last.isNotEmpty) await play(last.first.book);
    } catch (_) {
      // Sin internet: el libro queda en la barra de abajo y play lo vuelve a intentar.
    }
  }

  /// Guarda un marcador en el punto actual. Devuelve su id (para añadir la nota después).
  Future<int?> addBookmarkHere(String note) async {
    final b = player.currentBook.value;
    final i = player.player.currentIndex;
    if (b == null || i == null) return null;
    final id = await db.addBookmark(b, i, player.player.position, note);
    bookmarksChanged.value++;
    return id;
  }

  Future<void> toggleFavorite(Book b) async {
    final fav = await db.isFavorite(b.id);
    await db.setFavorite(b, !fav);
    favoritesChanged.value++;
  }
}

/// Para depurar: imprime solo en modo desarrollo.
void log(Object o) {
  if (kDebugMode) debugPrint('$o');
}
