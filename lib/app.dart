import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/auth/session_check.dart';
import 'core/config/env.dart';
import 'core/routing/app_router.dart';
import 'core/ui/theme.dart';
import 'core/ui/theme_controller.dart';
import 'core/ui/widgets/test_server_strip.dart';

class App extends ConsumerWidget {
  const App({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(routerProvider);
    final themeMode = ref.watch(themeControllerProvider);

    return MaterialApp.router(
      title: 'Vistar Gate Reco',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: themeMode,
      routerConfig: router,
      builder: (context, child) {
        // `MediaQuery.withClampedTextScaling` subscribes only to text-scale
        // changes, not the whole MediaQuery. Previously `MediaQuery.of(context)`
        // rebuilt the entire app on every keyboard show/hide and orientation
        // flip — a visible 1-frame stall on lower-end Android.
        return MediaQuery.withClampedTextScaling(
          minScaleFactor: 0.9,
          maxScaleFactor: 1.2,
          child: TestServerStrip(
            server: Env.testServer,
            child: SessionCheck(child: child ?? const SizedBox.shrink()),
          ),
        );
      },
    );
  }
}
