// Pantalla del reproductor y mini reproductor (la barra fija encima de las pestañas).

import 'dart:ui';

import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';

import '../models/book.dart';
import '../services/app_state.dart';
import '../services/catalog.dart';
import '../services/player.dart';
import 'bookmarks.dart';
import 'theme.dart';
import 'widgets/common.dart';

class PlayerScreen extends StatelessWidget {
  const PlayerScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Book?>(
      valueListenable: app.player.currentBook,
      builder: (context, book, _) {
        if (book == null) {
          return Scaffold(appBar: AppBar(), body: const EmptyMessage(Icons.headphones, 'No hay nada sonando.'));
        }
        final p = app.player.player;
        return Scaffold(
          extendBodyBehindAppBar: true,
          appBar: AppBar(
            backgroundColor: Colors.transparent,
            foregroundColor: Colors.white,
            shape: const Border(), // sin línea roja sobre la portada
            leading: IconButton(icon: const Icon(Icons.keyboard_arrow_down, size: 32), onPressed: () => Navigator.pop(context)),
            actions: [
              IconButton(icon: const Icon(Icons.info_outline), tooltip: 'Ficha del libro', onPressed: () => openBook(context, book)),
            ],
          ),
          body: Stack(children: [
            Positioned.fill(child: ImageFiltered(imageFilter: ImageFilter.blur(sigmaX: 40, sigmaY: 40), child: CoverImage(book))),
            Positioned.fill(child: Container(color: Colors.black.withValues(alpha: 0.6))),
            SafeArea(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
                children: [
                  Center(
                    child: SizedBox(
                      // La portada se ajusta para que los controles quepan sin desplazar.
                      width: (MediaQuery.sizeOf(context).height * 0.36).clamp(160.0, MediaQuery.sizeOf(context).width - 48),
                      child: AspectRatio(
                        aspectRatio: 1,
                        child: ClipRRect(borderRadius: BorderRadius.circular(16), child: CoverImage(book)),
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  Text(book.title, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold)),
                  StreamBuilder<int?>(
                    stream: p.currentIndexStream,
                    builder: (_, s) {
                      final i = s.data ?? 0;
                      final tracks = book.tracks ?? [];
                      return Text(
                        tracks.isEmpty ? '' : 'Capítulo ${i + 1} de ${tracks.length} · ${tracks[i.clamp(0, tracks.length - 1)].title}',
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white70),
                      );
                    },
                  ),
                  const SizedBox(height: 16),
                  ValueListenableBuilder<bool>(
                    valueListenable: app.player.reconnecting,
                    builder: (_, r, _) => r
                        ? const Padding(
                            padding: EdgeInsets.only(bottom: 4),
                            child: Text('Sin conexión. Reintentando…', textAlign: TextAlign.center, style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
                          )
                        : const SizedBox.shrink(),
                  ),
                  const _SeekBar(),
                  const SizedBox(height: 8),
                  const _Controls(),
                  const SizedBox(height: 16),
                  const _ExtraButtons(),
                  const SizedBox(height: 12),
                  // Marcadores del libro (los 3 primeros; el resto en «Ver todos»).
                  Theme(
                    data: Theme.of(context).copyWith(listTileTheme: const ListTileThemeData(textColor: Colors.white, iconColor: Colors.white70)),
                    child: Material(
                      color: Colors.white.withValues(alpha: 0.06),
                      borderRadius: BorderRadius.circular(12),
                      clipBehavior: Clip.antiAlias,
                      child: BookmarkList(book: book, maxItems: 3, dense: true),
                    ),
                  ),
                ],
              ),
            ),
          ]),
        );
      },
    );
  }
}

class _SeekBar extends StatefulWidget {
  const _SeekBar();
  @override
  State<_SeekBar> createState() => _SeekBarState();
}

class _SeekBarState extends State<_SeekBar> {
  double? dragging;

  @override
  Widget build(BuildContext context) {
    final p = app.player.player;
    return StreamBuilder<Duration>(
      stream: p.positionStream,
      builder: (_, s) {
        final pos = s.data ?? Duration.zero;
        final dur = p.duration ?? Duration.zero;
        final max = dur.inMilliseconds.toDouble().clamp(1, double.infinity).toDouble();
        final value = (dragging ?? pos.inMilliseconds.toDouble()).clamp(0, max).toDouble();
        return Column(children: [
          SliderTheme(
            data: SliderTheme.of(context).copyWith(trackHeight: 3, activeTrackColor: accent, thumbColor: accent, inactiveTrackColor: Colors.white24),
            child: Slider(
              value: value,
              max: max,
              onChanged: (v) => setState(() => dragging = v),
              onChangeEnd: (v) {
                app.player.seek(Duration(milliseconds: v.round()));
                setState(() => dragging = null);
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(children: [
              Text(formatClock(Duration(milliseconds: value.round())), style: const TextStyle(color: Colors.white70, fontSize: 12)),
              const Spacer(),
              Text('-${formatClock(dur - Duration(milliseconds: value.round()))}', style: const TextStyle(color: Colors.white70, fontSize: 12)),
            ]),
          ),
        ]);
      },
    );
  }
}

class _Controls extends StatelessWidget {
  const _Controls();
  @override
  Widget build(BuildContext context) {
    final h = app.player;
    return Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
      IconButton(iconSize: 32, color: Colors.white, icon: const Icon(Icons.skip_previous), onPressed: h.skipToPrevious, tooltip: 'Capítulo anterior'),
      _SkipButton(back: true, seconds: h.skipBackSeconds, onTap: h.rewind),
      StreamBuilder<PlayerState>(
        stream: h.player.playerStateStream,
        builder: (_, s) {
          final st = s.data;
          final loading = st?.processingState == ProcessingState.loading || st?.processingState == ProcessingState.buffering;
          final playing = st?.playing ?? false;
          return SizedBox(
            width: 76,
            height: 76,
            child: Stack(alignment: Alignment.center, children: [
              IconButton.filled(
                style: IconButton.styleFrom(backgroundColor: accent, foregroundColor: Colors.white, fixedSize: const Size(72, 72)),
                iconSize: 44,
                icon: Icon(playing ? Icons.pause : Icons.play_arrow),
                onPressed: playing ? h.pause : h.play,
              ),
              if (loading) const SizedBox(width: 76, height: 76, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2)),
            ]),
          );
        },
      ),
      _SkipButton(back: false, seconds: h.skipForwardSeconds, onTap: h.fastForward),
      IconButton(iconSize: 32, color: Colors.white, icon: const Icon(Icons.skip_next), onPressed: h.skipToNext, tooltip: 'Capítulo siguiente'),
    ]);
  }
}

class _SkipButton extends StatelessWidget {
  const _SkipButton({required this.back, required this.seconds, required this.onTap});
  final bool back;
  final int seconds;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => IconButton(
        iconSize: 40,
        color: Colors.white,
        tooltip: back ? 'Atrás $seconds s' : 'Adelante $seconds s',
        onPressed: onTap,
        icon: Stack(alignment: Alignment.center, children: [
          Icon(back ? Icons.replay : Icons.refresh, size: 40),
          Padding(padding: const EdgeInsets.only(top: 3), child: Text('$seconds', style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold))),
        ]),
      );
}

/// Velocidad, temporizador y lista de capítulos.
class _ExtraButtons extends StatelessWidget {
  const _ExtraButtons();
  @override
  Widget build(BuildContext context) {
    return Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
      ValueListenableBuilder<double>(
        valueListenable: app.speed,
        builder: (_, v, _) => _vButton(Icons.speed, '${_fmtSpeed(v)}x', () => _speedSheet(context)),
      ),
      ValueListenableBuilder<SleepTimerState>(
        valueListenable: app.player.sleepTimer,
        builder: (_, st, _) => _vButton(Icons.bedtime_outlined, null, () => _sleepSheet(context),
            color: st.active ? accent : Colors.white, label: _SleepLabel(st)),
      ),
      _vButton(Icons.bookmark_add_outlined, 'Marcador', () => addBookmarkFlow(context)),
      _vButton(Icons.list, 'Capítulos', () => _chaptersSheet(context)),
    ]);
  }

  /// Botón con icono arriba y texto debajo.
  static Widget _vButton(IconData icon, String? text, VoidCallback onTap, {Color color = Colors.white, Widget? label}) => InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, color: color),
            const SizedBox(height: 2),
            DefaultTextStyle(style: TextStyle(color: color, fontSize: 12), child: label ?? Text(text ?? '')),
          ]),
        ),
      );

  static String _fmtSpeed(double v) => v == v.roundToDouble() ? v.toStringAsFixed(1) : v.toString();

  void _speedSheet(BuildContext context) {
    const speeds = [0.5, 0.75, 0.9, 1.0, 1.1, 1.25, 1.5, 1.75, 2.0, 2.5, 3.0];
    showOptions<void>(context, 'Velocidad', (c) => [
          Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.center, children: [
            for (final s in speeds)
              ChoiceChip(
                label: Text('${_fmtSpeed(s)}x'),
                selected: app.speed.value == s,
                onSelected: (_) {
                  app.setSpeed(s);
                  Navigator.pop(c);
                },
              ),
          ]),
          const SizedBox(height: 24),
    ]);
  }

  void _sleepSheet(BuildContext context) {
    final h = app.player;
    showOptions<void>(context, 'Temporizador de apagado', (c) => [
          for (final m in [5, 10, 15, 30, 45, 60, 90])
            ListTile(leading: const Icon(Icons.timer_outlined), title: Text('$m minutos'), onTap: () {
              h.setSleepMinutes(m);
              Navigator.pop(c);
            }),
          ListTile(leading: const Icon(Icons.last_page), title: const Text('Al terminar el capítulo'), onTap: () {
            h.setSleepEndOfChapter();
            Navigator.pop(c);
          }),
          if (h.sleepTimer.value.active)
            ListTile(leading: const Icon(Icons.close, color: accent), title: const Text('Desactivar'), onTap: () {
              h.cancelSleep();
              Navigator.pop(c);
            }),
    ]);
  }

  void _chaptersSheet(BuildContext context) {
    final book = app.player.currentBook.value;
    if (book == null) return;
    final tracks = book.tracks ?? [];
    final current = app.player.player.currentIndex ?? 0;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (c) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.7,
        builder: (_, scroll) => ListView.builder(
          controller: scroll,
          itemCount: tracks.length,
          itemBuilder: (_, i) => ListTile(
            selected: i == current,
            selectedColor: accent,
            leading: i == current ? const Icon(Icons.graphic_eq) : Text('${i + 1}'),
            title: Text(tracks[i].title, maxLines: 2, overflow: TextOverflow.ellipsis),
            trailing: tracks[i].duration != null ? Text(formatClock(tracks[i].duration!)) : null,
            onTap: () {
              app.player.skipToQueueItem(i);
              Navigator.pop(c);
            },
          ),
        ),
      ),
    );
  }
}

/// Texto del temporizador con cuenta atrás.
class _SleepLabel extends StatelessWidget {
  const _SleepLabel(this.st);
  final SleepTimerState st;
  @override
  Widget build(BuildContext context) {
    if (st.endOfChapter) return const Text('Fin cap.');
    if (st.endsAt == null) return const Text('Dormir');
    return StreamBuilder(
      stream: Stream.periodic(const Duration(seconds: 1)),
      builder: (_, _) {
        final left = st.endsAt!.difference(DateTime.now());
        return Text(left.isNegative ? '0:00' : formatClock(left));
      },
    );
  }
}

/// Barra fija encima de las pestañas con lo que está sonando.
class MiniPlayer extends StatelessWidget {
  const MiniPlayer({super.key});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ValueListenableBuilder<Book?>(
      valueListenable: app.player.currentBook,
      builder: (context, book, _) {
        if (book == null) return const SizedBox.shrink();
        final p = app.player.player;
        return Material(
          color: cs.surfaceContainerHighest,
          child: InkWell(
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PlayerScreen())),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              StreamBuilder<Duration>(
                stream: p.positionStream,
                builder: (_, s) {
                  final d = p.duration?.inMilliseconds ?? 0;
                  final v = d == 0 ? 0.0 : ((s.data?.inMilliseconds ?? 0) / d).clamp(0.0, 1.0);
                  return LinearProgressIndicator(value: v, minHeight: 2, color: accent, backgroundColor: Colors.transparent);
                },
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 6, 4, 6),
                child: Row(children: [
                  ClipRRect(borderRadius: BorderRadius.circular(6), child: SizedBox(width: 44, height: 44, child: CoverImage(book))),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(book.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
                      ValueListenableBuilder<bool>(
                        valueListenable: app.player.reconnecting,
                        builder: (_, r, _) => r ? const Text('Sin conexión. Reintentando…', style: TextStyle(fontSize: 12, color: accent)) : StreamBuilder<int?>(
                        stream: p.currentIndexStream,
                        builder: (_, s) {
                          final t = book.tracks ?? [];
                          final i = (s.data ?? 0).clamp(0, t.isEmpty ? 0 : t.length - 1);
                          return Text(t.isEmpty ? '' : t[i].title, maxLines: 1, overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 12, color: cs.onSurface.withValues(alpha: 0.6)));
                        },
                      )),
                    ]),
                  ),
                  IconButton(icon: const Icon(Icons.replay), onPressed: app.player.rewind),
                  StreamBuilder<bool>(
                    stream: p.playingStream,
                    builder: (_, s) => IconButton(
                      iconSize: 32,
                      icon: Icon((s.data ?? false) ? Icons.pause_circle_filled : Icons.play_circle_fill, color: accent),
                      onPressed: (s.data ?? false) ? app.player.pause : app.player.play,
                    ),
                  ),
                ]),
              ),
            ]),
          ),
        );
      },
    );
  }
}
