// PodCarp: audiolibros libres y tus propias carpetas.
// Punto de entrada: prepara los servicios y muestra la app.

import 'package:dynamic_color/dynamic_color.dart';
import 'package:material_ui/material_ui.dart';

import 'services/app_state.dart';
import 'ui/home_screen.dart';
import 'ui/library_screen.dart';
import 'ui/player_screen.dart';
import 'ui/search_screen.dart';
import 'ui/settings_screen.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppState.init();
  runApp(const PodCarpApp());
}

class PodCarpApp extends StatelessWidget {
  const PodCarpApp({super.key});

  @override
  Widget build(BuildContext context) {
    return DynamicColorBuilder(
      builder: (lightDynamic, darkDynamic) => ValueListenableBuilder(
        valueListenable: app.colorStyle,
        builder: (_, style, _) => ValueListenableBuilder(
          valueListenable: app.themeMode,
          builder: (_, mode, _) {
            final useDynamic = style == ColorStyle.materialYou && lightDynamic != null && darkDynamic != null;
            return MaterialApp(
              title: 'PodCarp',
              debugShowCheckedModeBanner: false,
              themeMode: mode,
              theme: useDynamic ? fromScheme(lightDynamic.harmonized()) : podcarpLight(),
              darkTheme: useDynamic ? fromScheme(darkDynamic.harmonized()) : podcarpDark(),
              home: const SplashScreen(),
            );
          },
        ),
      ),
    );
  }
}

/// Logo animado al abrir (como CarpioTV 1.36).
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});
  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> with SingleTickerProviderStateMixin {
  late final AnimationController c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100))..forward();

  @override
  void initState() {
    super.initState();
    c.addStatusListener((s) {
      if (s == AnimationStatus.completed && mounted) {
        Navigator.of(context).pushReplacement(PageRouteBuilder(
          transitionDuration: const Duration(milliseconds: 400),
          pageBuilder: (_, _, _) => const HomeShell(),
          transitionsBuilder: (_, a, _, child) => FadeTransition(opacity: a, child: child),
        ));
      }
    });
  }

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scale = CurvedAnimation(parent: c, curve: const Interval(0, 0.6, curve: Curves.elasticOut));
    final text = CurvedAnimation(parent: c, curve: const Interval(0.4, 0.9, curve: Curves.easeOut));
    return Scaffold(
      backgroundColor: bgDark,
      body: Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ScaleTransition(
            scale: scale,
            child: ClipRRect(borderRadius: BorderRadius.circular(28), child: Image.asset('assets/logo.png', width: 128, height: 128)),
          ),
          const SizedBox(height: 20),
          FadeTransition(
            opacity: text,
            child: SlideTransition(
              position: Tween(begin: const Offset(0, 0.4), end: Offset.zero).animate(text),
              child: const Row(mainAxisSize: MainAxisSize.min, children: [
                Text('Pod', style: TextStyle(color: Colors.white, fontSize: 34, fontWeight: FontWeight.bold, fontStyle: FontStyle.italic)),
                Text('Carp', style: TextStyle(color: accent, fontSize: 34, fontWeight: FontWeight.bold, fontStyle: FontStyle.italic)),
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}

/// Estructura principal: 4 pestañas abajo y el mini reproductor encima.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});
  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int index = 0;
  static const pages = [HomeScreen(), SearchScreen(), LibraryScreen(), SettingsScreen()];

  @override
  Widget build(BuildContext context) {
    return PopScope(
      // Atrás en otra pestaña vuelve a Inicio antes de salir.
      canPop: index == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(() => index = 0);
      },
      child: Scaffold(
        body: IndexedStack(index: index, children: pages),
        bottomNavigationBar: Column(mainAxisSize: MainAxisSize.min, children: [
          const MiniPlayer(),
          ValueListenableBuilder(
            valueListenable: app.updateAvailable,
            builder: (_, update, _) => NavigationBar(
              selectedIndex: index,
              onDestinationSelected: (i) => setState(() => index = i),
              height: 64,
              destinations: [
                const NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home), label: 'Inicio'),
                const NavigationDestination(icon: Icon(Icons.search), label: 'Buscar'),
                const NavigationDestination(icon: Icon(Icons.library_books_outlined), selectedIcon: Icon(Icons.library_books), label: 'Biblioteca'),
                NavigationDestination(
                  // Punto rojo si hay una actualización (como CarpioTV).
                  icon: Badge(isLabelVisible: update != null, child: const Icon(Icons.settings_outlined)),
                  selectedIcon: Badge(isLabelVisible: update != null, child: const Icon(Icons.settings)),
                  label: 'Ajustes',
                ),
              ],
            ),
          ),
        ]),
      ),
    );
  }
}
