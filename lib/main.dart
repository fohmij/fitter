import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'fitness_data.dart';
import 'fitness_ui.dart';
import 'fitness_screens.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  final store = FitnessStore();
  runApp(FitnessApp(store: store));
  store.load();
}

class FitnessApp extends StatefulWidget {
  final FitnessStore store;
  const FitnessApp({super.key, required this.store});

  @override
  State<FitnessApp> createState() => _FitnessAppState();
}

class _FitnessAppState extends State<FitnessApp> with WidgetsBindingObserver {
  Timer? _completionPoller;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Auch bei geschlossener Timer-Ansicht abgeschlossene Einheiten zeitnah
    // übernehmen. Ist die App pausiert, wird beim Fortsetzen nachgetragen.
    _completionPoller = Timer.periodic(const Duration(seconds: 10), (_) {
      if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
        unawaited(widget.store.importCompletedIntervalSessions());
        // Die Leseschnittstelle selbst begrenzt die Abfrage auf alle 15 Min.
        unawaited(widget.store.syncHealthConnect());
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(widget.store.importCompletedIntervalSessions());
      unawaited(widget.store.syncHealthConnect());
    }
  }

  @override
  void didChangePlatformBrightness() {
    // Auch die eigenen Oberflächenfarben müssen dem System folgen.
    setState(() {});
  }

  @override
  void dispose() {
    _completionPoller?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.store,
    builder: (context, _) {
      final mode = switch (widget.store.appearance) {
        AppAppearance.light => ThemeMode.light,
        AppAppearance.dark => ThemeMode.dark,
        AppAppearance.system => ThemeMode.system,
      };
      final systemDark = WidgetsBinding.instance.platformDispatcher.platformBrightness
          == Brightness.dark;
      setAppPalette(mode == ThemeMode.dark || (mode == ThemeMode.system && systemDark));
      return MaterialApp(
        title: 'Fitter',
        debugShowCheckedModeBanner: false,
        theme: buildTheme(false),
        darkTheme: buildTheme(true),
        themeMode: mode,
        locale: const Locale('de', 'DE'),
        supportedLocales: const [Locale('de', 'DE')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: FitnessShell(store: widget.store),
      );
    },
  );
}
