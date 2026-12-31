import 'dart:async';

import 'package:flutter/foundation.dart' show debugPrint, kIsWeb;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import '../auth/session_controller.dart';
import '../auth/session_state.dart';
import '../routing/app_router.dart';
import '../ui/theme_controller.dart';

/// Holds back the first picture until it is the right one: the person's own
/// screen, in the app's letters and the colours they chose. Call it just
/// before `runApp`.
///
/// Meanwhile the browser keeps showing the start screen in `web/index.html`.
/// Without this it made way for a second one while `/auth/me` was on its way,
/// and then for text that changed its letters.
///
/// After [limit] the app opens as it is; SessionCheck says what it waits for.
/// It also opens at once when the server cannot be reached, to say that. A
/// phone shows only its icon meanwhile, so it does not wait for the server
/// ([waitForSession]).
Future<void> openWhenReady(
  WidgetsBinding binding,
  ProviderContainer container, {
  bool waitForSession = kIsWeb,
  Duration limit = const Duration(seconds: 5),
}) async {
  binding.deferFirstFrame();
  try {
    await _firstScreen(binding, container, waitForSession: waitForSession).timeout(limit);
  } on TimeoutException {
    // Slow, not broken: SessionCheck tells more than the start screen.
  } catch (error) {
    // A font that cannot be read is no reason to stay shut.
    debugPrint('Start-up: $error');
  } finally {
    binding.allowFirstFrame();
  }
}

Future<void> _firstScreen(
  WidgetsBinding binding,
  ProviderContainer container, {
  required bool waitForSession,
}) async {
  await container.read(themeControllerProvider.notifier).restored;
  if (waitForSession) {
    final session = await _sessionKnown(container);
    if (session is! SessionRestoring) {
      // Now the router is built. It starts at the login page and leaves it for
      // the person's own screen a few frames later.
      final router = container.read(routerProvider).routerDelegate;
      while (router.currentConfiguration.isEmpty ||
          (session is Authenticated && router.currentConfiguration.uri.path == '/login')) {
        await binding.endOfFrame;
      }
    }
  }
  // Building the screen is what asks for its fonts.
  await binding.endOfFrame;
  await GoogleFonts.pendingFonts();
}

/// The session once it is confirmed, refused or absent, or [SessionRestoring]
/// when the server cannot be reached. Reading the provider is also what starts
/// the question, before anything is built.
Future<SessionState> _sessionKnown(ProviderContainer container) async {
  bool open(SessionState s) => s is SessionRestoring && !s.unreachable;

  final now = container.read(sessionControllerProvider);
  if (!open(now)) return now;
  final known = Completer<SessionState>();
  final listening = container.listen(sessionControllerProvider, (_, next) {
    if (!open(next) && !known.isCompleted) known.complete(next);
  });
  try {
    return await known.future;
  } finally {
    listening.close();
  }
}
