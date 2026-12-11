import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:sitelog/app/router.dart';
import 'package:sitelog/core/config/app_config.dart';
import 'package:sitelog/core/network/api_exception.dart';
import 'package:sitelog/core/theme/app_theme.dart';
import 'package:sitelog/core/ui/glass.dart';
import 'package:sitelog/features/auth/state/auth_controller.dart';
import 'package:sitelog/features/updates/data/upload_queue.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  runApp(
    ProviderScope(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      // Retry only transient failures (offline, 5xx); a 403/404 won't fix itself.
      retry: (count, error) {
        if (count >= 3) return null;
        if (error is ApiException && !error.isTransient) return null;
        return Duration(seconds: 2 << count);
      },
      child: const SiteLogApp(),
    ),
  );
}

class SiteLogApp extends ConsumerStatefulWidget {
  const SiteLogApp({super.key});

  @override
  ConsumerState<SiteLogApp> createState() => _SiteLogAppState();
}

class _SiteLogAppState extends ConsumerState<SiteLogApp> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    // Drain the upload queue whenever the app comes back to the foreground.
    _lifecycle = AppLifecycleListener(onResume: () => unawaited(ref.read(uploadQueueProvider).process()));
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Start the queue (and its periodic retry) once signed in.
    ref.listen(authControllerProvider, (_, next) {
      if (next is SignedIn) unawaited(ref.read(uploadQueueProvider).process());
    });
    return MaterialApp.router(
      title: 'SiteLog',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      themeMode: ref.watch(themeModeProvider),
      routerConfig: ref.watch(routerProvider),
      // One glow background behind every (transparent) screen.
      builder: (context, child) => AppBackground(child: child ?? const SizedBox.shrink()),
    );
  }
}
