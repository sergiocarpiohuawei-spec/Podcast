// Buscar: una sola búsqueda en LibriVox, Internet Archive, Gutenberg, podcasts de
// audiolibros, libros para la voz de Android y tus carpetas.

import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../models/themes.dart';
import '../services/app_state.dart';
import '../services/catalog.dart';
import '../services/db.dart';
import 'home_screen.dart' show languageName, pickLanguage;
import 'theme.dart';
import 'theme_icons.dart';
import 'widgets/common.dart';

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});
  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final controller = TextEditingController();
  SearchResult? result;
  Map<String, Progress> progress = {};
  bool loading = false;

  /// La última búsqueda falló por no haber internet.
  bool offline = false;
  int _searchId = 0;

  /// Temática elegida para filtrar (null = todas).
  String? themeId;

  /// Leídos por personas, por la voz de Android o todos.
  Narration narration = Narration.all;

  Future<void> _pickNarration() async {
    final v = await showModalBottomSheet<Narration>(
      context: context,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Padding(padding: EdgeInsets.all(16), child: Text('Lectura', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold))),
          for (final n in Narration.values)
            ListTile(
              leading: Icon(_narrationIcon(n)),
              title: Text(n.label),
              subtitle: n == Narration.voice ? const Text('Clásicos en texto leídos por la voz del móvil') : null,
              trailing: narration == n ? const Icon(Icons.check, color: accent) : null,
              onTap: () => Navigator.pop(c, n),
            ),
        ]),
      ),
    );
    if (v == null) return;
    setState(() => narration = v);
    _search();
  }

  static IconData _narrationIcon(Narration n) => switch (n) {
        Narration.all => Icons.all_inclusive,
        Narration.human => Icons.record_voice_over,
        Narration.voice => Icons.smartphone,
      };

  Future<void> _pickTheme() async {
    final v = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (c) => SafeArea(
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Padding(padding: EdgeInsets.all(16), child: Text('Temática', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold))),
            ListTile(
              leading: const Icon(Icons.all_inclusive),
              title: const Text('Todas'),
              trailing: themeId == null ? const Icon(Icons.check, color: accent) : null,
              onTap: () => Navigator.pop(c, ''),
            ),
            for (final t in bookThemes)
              ListTile(
                leading: Icon(themeIcon(t.id)),
                title: Text(t.name),
                trailing: themeId == t.id ? const Icon(Icons.check, color: accent) : null,
                onTap: () => Navigator.pop(c, t.id),
              ),
          ]),
        ),
      ),
    );
    if (v == null) return;
    setState(() => themeId = v.isEmpty ? null : v);
    _search();
  }

  @override
  void initState() {
    super.initState();
    app.language.addListener(_search);
  }

  @override
  void dispose() {
    app.language.removeListener(_search);
    controller.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final q = controller.text.trim();
    if (q.length < 2) return;
    final id = ++_searchId;
    setState(() => loading = true);
    progress = await app.db.allProgress();
    offline = false;
    await for (final r in app.catalog.search(q, app.language.value, app.localBooks.value, themeId: themeId, narration: narration)) {
      if (!mounted || id != _searchId) return; // llegó una búsqueda más nueva
      setState(() {
        result = r;
        loading = r.pending.isNotEmpty;
      });
    }
    // Sin resultados y con fallos: ¿es que no hay internet?
    final r = result;
    if (r != null && r.books.isEmpty && r.errors.isNotEmpty) {
      final sinRed = r.allFailed || !await _hayInternet();
      if (mounted && id == _searchId) setState(() => offline = sinRed);
    }
  }

  static Future<bool> _hayInternet() async {
    try {
      final r = await InternetAddress.lookup('archive.org').timeout(const Duration(seconds: 4));
      return r.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 72,
        title: TextField(
          controller: controller,
          textInputAction: TextInputAction.search,
          onSubmitted: (_) => _search(),
          decoration: InputDecoration(
            hintText: 'Título o autor…',
            prefixIcon: const Icon(Icons.search),
            filled: true,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(28), borderSide: BorderSide.none),
            contentPadding: const EdgeInsets.symmetric(vertical: 0, horizontal: 16),
            suffixIcon: IconButton(
              icon: const Icon(Icons.clear),
              onPressed: () {
                controller.clear();
                setState(() => result = null);
              },
            ),
          ),
        ),
      ),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(children: [
            ValueListenableBuilder(
              valueListenable: app.language,
              builder: (_, lang, _) => ActionChip(
                avatar: const Icon(Icons.translate, size: 16),
                label: Text(languageName(lang)),
                onPressed: () => pickLanguage(context),
              ),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: themeId == null
                  ? ActionChip(avatar: const Icon(Icons.category_outlined, size: 16), label: const Text('Temática'), onPressed: _pickTheme)
                  : InputChip(
                      avatar: Icon(themeIcon(themeId!), size: 16),
                      label: Text(themeById(themeId)!.name, overflow: TextOverflow.ellipsis),
                      selected: true,
                      onPressed: _pickTheme,
                      onDeleted: () {
                        setState(() => themeId = null);
                        _search();
                      },
                    ),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: narration == Narration.all
                  ? ActionChip(avatar: const Icon(Icons.record_voice_over_outlined, size: 16), label: const Text('Lectura'), onPressed: _pickNarration)
                  : InputChip(
                      avatar: Icon(_narrationIcon(narration), size: 16),
                      label: Text(narration == Narration.human ? 'Personas' : 'Voz Android', overflow: TextOverflow.ellipsis),
                      selected: true,
                      onPressed: _pickNarration,
                      onDeleted: () {
                        setState(() => narration = Narration.all);
                        _search();
                      },
                    ),
            ),
            const SizedBox(width: 8),
            if (result != null) Text('${result!.books.length}', style: const TextStyle(fontSize: 12)),
          ]),
        ),
        if (loading) const LinearProgressIndicator(),
        if (result != null && result!.pending.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Text('Buscando más libros…', style: TextStyle(fontSize: 13, color: Theme.of(context).colorScheme.outline)),
          ),
        Expanded(
          child: result == null
              ? const EmptyMessage(Icons.menu_book,
                  'Busca entre miles de audiolibros libres de LibriVox, Internet Archive, Gutenberg y podcasts, clásicos para la voz del móvil y tus carpetas.')
              : result!.books.isEmpty && result!.pending.isEmpty
                  ? (result!.errors.isEmpty
                      ? const EmptyMessage(Icons.search_off, 'Sin resultados. Prueba con otras palabras o cambia el idioma.')
                      // Si no respondió nadie es que no hay internet; si fallaron solo algunos, se puede reintentar.
                      : EmptyMessage(
                          Icons.wifi_off,
                          offline
                              ? 'No hay conexión a internet.\nComprueba el wifi y vuelve a intentarlo.'
                              : 'Algunas bibliotecas no han respondido.\nVuelve a intentarlo en un momento.',
                          action: FilledButton.icon(
                            style: FilledButton.styleFrom(minimumSize: const Size(200, 52), textStyle: const TextStyle(fontSize: 17)),
                            onPressed: _search,
                            icon: const Icon(Icons.refresh),
                            label: const Text('Reintentar'),
                          ),
                        ))
                  : BookGrid(books: result!.books, progress: progress),
        ),
      ]),
    );
  }
}
