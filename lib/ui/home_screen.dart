// Inicio: Continuar escuchando, Favoritos y Descubrir.

import 'package:material_ui/material_ui.dart';

import '../models/book.dart';
import '../models/themes.dart';
import '../services/app_state.dart';
import '../services/db.dart';
import 'theme.dart';
import 'theme_icons.dart';
import 'theme_screen.dart';
import 'widgets/common.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  List<Progress> cont = [];
  List<Book> favs = [];
  Map<String, Progress> progress = {};
  List<Book> popular = [], recent = [], podcastBooks = [], voiceBooks = [];
  bool loadingDiscover = true;
  String? discoverLang;

  @override
  void initState() {
    super.initState();
    _loadLocal();
    _loadDiscover();
    app.player.progressChanged.addListener(_loadLocal);
    app.favoritesChanged.addListener(_loadLocal);
    app.language.addListener(_loadDiscover);
  }

  @override
  void dispose() {
    app.player.progressChanged.removeListener(_loadLocal);
    app.favoritesChanged.removeListener(_loadLocal);
    app.language.removeListener(_loadDiscover);
    super.dispose();
  }

  Future<void> _loadLocal() async {
    final c = await app.db.continueListening();
    final f = await app.db.favorites();
    final p = await app.db.allProgress();
    if (mounted) {
      setState(() {
        cont = c;
        favs = f;
        progress = p;
      });
    }
  }

  Future<void> _loadDiscover() async {
    final lang = app.language.value;
    if (discoverLang == lang && popular.isNotEmpty) return;
    setState(() => loadingDiscover = true);
    final (pop, rec) = await app.catalog.discover(lang);
    if (!mounted) return;
    setState(() {
      popular = pop;
      recent = rec;
      discoverLang = lang;
      loadingDiscover = false;
    });
    // Filas extra: tardan más (Gutendex es lento), así que llegan después.
    app.catalog.podcasts.popular(lang).then((l) {
      if (mounted && discoverLang == lang) setState(() => podcastBooks = l);
    }).catchError((_) {});
    app.catalog.voice.popular(lang).then((l) {
      if (mounted && discoverLang == lang) setState(() => voiceBooks = l);
    }).catchError((_) {});
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: RefreshIndicator(
        onRefresh: () async {
          discoverLang = null;
          await Future.wait([_loadLocal(), _loadDiscover()]);
        },
        child: CustomScrollView(slivers: [
          // Cabecera fija: el contenido nunca pasa por debajo de la hora y la batería.
          SliverAppBar(
            pinned: true,
            toolbarHeight: 60,
            backgroundColor: Theme.of(context).scaffoldBackgroundColor,
            title: const AppBrand(),
            centerTitle: false,
          ),
          if (cont.isNotEmpty) ...[
            const SliverToBoxAdapter(child: SectionTitle('Continuar escuchando')),
            SliverToBoxAdapter(
              child: SizedBox(
                // Crece con la letra grande del móvil.
                height: MediaQuery.textScalerOf(context).scale(132).clamp(132, 190),
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  itemCount: cont.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 10),
                  itemBuilder: (_, i) => _ContinueCard(cont[i],
                      // Uno solo ocupa todo el ancho; si hay más, se asoma el siguiente.
                      width: MediaQuery.sizeOf(context).width * (cont.length == 1 ? 1 : 0.86) - 24,
                      onRemove: () async {
                    await app.db.hideFromContinue(cont[i].book.id);
                    _loadLocal();
                  }),
                ),
              ),
            ),
          ],
          if (favs.isNotEmpty) ...[
            const SliverToBoxAdapter(child: SectionTitle('Favoritos')),
            SliverToBoxAdapter(child: _Row(books: favs, progress: progress)),
          ],
          const SliverToBoxAdapter(child: SectionTitle('Temáticas')),
          const SliverToBoxAdapter(child: ThemeChips()),
          SliverToBoxAdapter(
            child: SectionTitle(
              'Descubrir',
              trailing: ValueListenableBuilder(
                valueListenable: app.language,
                builder: (_, lang, _) => ActionChip(
                  avatar: const Icon(Icons.translate, size: 16),
                  label: Text(languageName(lang)),
                  onPressed: () => pickLanguage(context),
                ),
              ),
            ),
          ),
          if (loadingDiscover)
            const SliverToBoxAdapter(child: Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator())))
          else if (popular.isEmpty && recent.isEmpty)
            SliverToBoxAdapter(
              child: EmptyMessage(
                Icons.wifi_off,
                'No hay conexión a internet.\nComprueba el wifi y vuelve a intentarlo.',
                action: FilledButton.icon(
                  style: FilledButton.styleFrom(minimumSize: const Size(200, 52), textStyle: const TextStyle(fontSize: 17)),
                  onPressed: () {
                    discoverLang = null;
                    _loadDiscover();
                  },
                  icon: const Icon(Icons.refresh),
                  label: const Text('Reintentar'),
                ),
              ),
            )
          else ...[
            const SliverToBoxAdapter(child: _SubTitle('Más escuchados')),
            SliverToBoxAdapter(child: _Row(books: popular, progress: progress)),
            const SliverToBoxAdapter(child: _SubTitle('Añadidos recientemente')),
            SliverToBoxAdapter(child: _Row(books: recent, progress: progress)),
            if (podcastBooks.isNotEmpty) ...[
              const SliverToBoxAdapter(child: _SubTitle('Podcasts de audiolibros')),
              SliverToBoxAdapter(child: _Row(books: podcastBooks, progress: progress)),
            ],
            if (voiceBooks.isNotEmpty) ...[
              const SliverToBoxAdapter(child: _SubTitle('Clásicos para la voz del móvil')),
              SliverToBoxAdapter(child: _Row(books: voiceBooks, progress: progress)),
            ],
          ],
          const SliverToBoxAdapter(child: SizedBox(height: 24)),
        ]),
      ),
    );
  }
}

class _SubTitle extends StatelessWidget {
  const _SubTitle(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
        child: Text(text, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.7))),
      );
}

/// Fila horizontal de portadas.
class _Row extends StatelessWidget {
  const _Row({required this.books, required this.progress});
  final List<Book> books;
  final Map<String, Progress> progress;
  @override
  Widget build(BuildContext context) {
    final w = (MediaQuery.sizeOf(context).width - 24 - 20) / 3; // 3 por pantalla
    return SizedBox(
      height: w / 0.62,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        itemCount: books.length,
        separatorBuilder: (_, _) => const SizedBox(width: 10),
        itemBuilder: (_, i) => SizedBox(width: w, child: BookCard(books[i], progress: progress[books[i].id])),
      ),
    );
  }
}

/// Tarjeta de «Continuar escuchando»: portada, título a la derecha y aspa para quitar.
class _ContinueCard extends StatelessWidget {
  const _ContinueCard(this.p, {required this.onRemove, required this.width});
  final Progress p;
  final double width;
  final VoidCallback onRemove;
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final b = p.book;
    return SizedBox(
      width: width,
      child: Material(
        color: cs.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(10),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => app.play(b).catchError((_) {
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No se pudo reproducir este libro.')));
            }
          }),
          onLongPress: onRemove,
          child: Stack(children: [
            Row(children: [
              AspectRatio(aspectRatio: 1, child: CoverImage(b)),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(10, 10, 28, 10),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
                    Text(b.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 2),
                    Text('Capítulo ${p.track + 1}${b.tracks != null ? ' de ${b.tracks!.length}' : ''}',
                        style: TextStyle(fontSize: 13, color: cs.onSurface.withValues(alpha: 0.6))),
                    const Spacer(),
                    Row(children: [
                      const Icon(Icons.play_circle_fill, color: accent, size: 36),
                      const SizedBox(width: 8),
                      Expanded(child: LinearProgressIndicator(value: p.fraction, color: accent, minHeight: 3)),
                      const SizedBox(width: 6),
                      Text('${(p.fraction * 100).round()}%', style: const TextStyle(fontSize: 13)),
                    ]),
                  ]),
                ),
              ),
            ]),
            Positioned(
              top: 0,
              right: 0,
              child: IconButton(
                visualDensity: VisualDensity.compact,
                iconSize: 18,
                tooltip: 'Quitar de Continuar escuchando',
                icon: const Icon(Icons.close),
                onPressed: onRemove,
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

String languageName(String code) => const {
      'es': 'Español', 'en': 'Inglés', 'fr': 'Francés', 'de': 'Alemán', 'it': 'Italiano', 'pt': 'Portugués', 'all': 'Todos',
    }[code] ??
    code;

/// Elegir idioma de los libros (se guarda en Ajustes).
Future<void> pickLanguage(BuildContext context) async {
  final code = await showModalBottomSheet<String>(
    context: context,
    builder: (c) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Padding(padding: EdgeInsets.all(16), child: Text('Idioma de los libros', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold))),
        for (final e in const ['es', 'en', 'fr', 'de', 'it', 'pt', 'all'])
          ListTile(
            title: Text(languageName(e)),
            trailing: app.language.value == e ? const Icon(Icons.check, color: accent) : null,
            onTap: () => Navigator.pop(c, e),
          ),
      ]),
    ),
  );
  if (code != null) await app.setLanguage(code);
}

/// Temáticas en dos filas que se desplazan de lado. Al tocar una se abre su lista.
class ThemeChips extends StatelessWidget {
  const ThemeChips({super.key});

  @override
  Widget build(BuildContext context) {
    final half = (bookThemes.length / 2).ceil();
    Widget row(List<BookTheme> list) => Row(children: [
          for (final t in list)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ActionChip(
                avatar: Icon(themeIcon(t.id), size: 18, color: accent),
                label: Text(t.name),
                shape: const StadiumBorder(),
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ThemeScreen(themeId: t.id))),
              ),
            ),
        ]);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        row(bookThemes.sublist(0, half)),
        const SizedBox(height: 6),
        row(bookThemes.sublist(half)),
      ]),
    );
  }
}
