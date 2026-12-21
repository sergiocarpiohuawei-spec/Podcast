// Libros de una temática: primero los tuyos (carpetas) y después el catálogo online,
// los más escuchados primero. Al bajar se cargan más.

import 'package:material_ui/material_ui.dart';

import '../models/book.dart';
import '../models/themes.dart';
import '../services/app_state.dart';
import '../services/db.dart';
import 'home_screen.dart' show languageName, pickLanguage;
import 'theme_icons.dart';
import 'widgets/common.dart';

class ThemeScreen extends StatefulWidget {
  const ThemeScreen({super.key, required this.themeId});
  final String themeId;

  @override
  State<ThemeScreen> createState() => _ThemeScreenState();
}

class _ThemeScreenState extends State<ThemeScreen> {
  final scroll = ScrollController();
  List<Book> online = [];
  Map<String, Progress> progress = {};
  int page = 0;
  bool loading = false, end = false, error = false;
  int _turn = 0; // descarta lo que llegue del idioma anterior
  late String lang = app.language.value;

  BookTheme get theme => themeById(widget.themeId)!;

  @override
  void initState() {
    super.initState();
    _more();
    app.db.allProgress().then((p) => mounted ? setState(() => progress = p) : null);
    scroll.addListener(() {
      if (scroll.position.pixels > scroll.position.maxScrollExtent - 600) _more();
    });
    app.language.addListener(_langChanged);
  }

  @override
  void dispose() {
    app.language.removeListener(_langChanged);
    scroll.dispose();
    super.dispose();
  }

  void _langChanged() {
    setState(() {
      lang = app.language.value;
      online = [];
      page = 0;
      end = false;
      loading = false;
      _turn++;
    });
    _more();
  }

  Future<void> _more() async {
    if (loading || end) return;
    final turn = _turn;
    setState(() {
      loading = true;
      error = false;
    });
    try {
      final l = await app.catalog.byTheme(widget.themeId, lang, page: page + 1);
      if (!mounted || turn != _turn) return;
      final seen = online.map((b) => b.id).toSet();
      setState(() {
        page++;
        online.addAll(l.where((b) => seen.add(b.id)));
        end = l.isEmpty;
      });
    } catch (_) {
      if (mounted && turn == _turn) setState(() => error = true);
    } finally {
      if (mounted && turn == _turn) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final local = app.localBooks.value.where((b) => bookHasTheme(b, widget.themeId)).toList();
    return Scaffold(
      appBar: AppBar(
        title: Row(children: [Icon(themeIcon(theme.id)), const SizedBox(width: 8), Flexible(child: Text(theme.name))]),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ActionChip(
              avatar: const Icon(Icons.translate, size: 16),
              label: Text(languageName(lang)),
              onPressed: () => pickLanguage(context),
            ),
          ),
        ],
      ),
      body: CustomScrollView(controller: scroll, slivers: [
        if (local.isNotEmpty) ...[
          const SliverToBoxAdapter(child: SectionTitle('En tus carpetas')),
          SliverToBoxAdapter(child: BookGrid(books: local, progress: progress, shrinkWrap: true)),
          const SliverToBoxAdapter(child: SectionTitle('Online')),
        ],
        SliverToBoxAdapter(child: BookGrid(books: online, progress: progress, shrinkWrap: true)),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Center(
              child: loading
                  ? const CircularProgressIndicator()
                  : error
                      ? TextButton.icon(onPressed: _more, icon: const Icon(Icons.refresh), label: const Text('Error al cargar. Reintentar'))
                      : (online.isEmpty && local.isEmpty)
                          ? const Text('No hay libros de este tema en este idioma.')
                          : const SizedBox.shrink(),
            ),
          ),
        ),
      ]),
    );
  }
}
