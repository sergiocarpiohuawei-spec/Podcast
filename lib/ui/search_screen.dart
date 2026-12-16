// Buscar: una sola búsqueda en LibriVox, Internet Archive, Gutenberg y tus carpetas.

import 'package:material_ui/material_ui.dart';

import '../services/app_state.dart';
import '../services/catalog.dart';
import '../services/db.dart';
import 'home_screen.dart' show languageName, pickLanguage;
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
  int _searchId = 0;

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
    await for (final r in app.catalog.search(q, app.language.value, app.localBooks.value)) {
      if (!mounted || id != _searchId) return; // llegó una búsqueda más nueva
      setState(() {
        result = r;
        loading = r.pending.isNotEmpty;
      });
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
                label: Text('Idioma: ${languageName(lang)}'),
                onPressed: () => pickLanguage(context),
              ),
            ),
            const Spacer(),
            if (result != null) Text('${result!.books.length} resultados', style: const TextStyle(fontSize: 12)),
          ]),
        ),
        if (loading) const LinearProgressIndicator(),
        if (result != null && result!.pending.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Text('Buscando en ${result!.pending.join(', ')}…', style: const TextStyle(fontSize: 12)),
          ),
        if (result != null && result!.errors.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Text('Sin respuesta de: ${result!.errors.join(', ')}', style: const TextStyle(fontSize: 12, color: Colors.orange)),
          ),
        Expanded(
          child: result == null
              ? const EmptyMessage(Icons.menu_book, 'Busca entre miles de audiolibros libres de LibriVox, Internet Archive y Gutenberg, y en tus carpetas.')
              : result!.books.isEmpty && result!.pending.isEmpty
                  ? const EmptyMessage(Icons.search_off, 'Sin resultados. Prueba con otras palabras o cambia el idioma.')
                  : BookGrid(books: result!.books, progress: progress),
        ),
      ]),
    );
  }
}
