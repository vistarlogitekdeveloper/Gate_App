import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'core/startup/start_up.dart';
import 'core/telemetry/telemetry.dart';

Future<void> main() async {
  final binding = WidgetsFlutterBinding.ensureInitialized();

  // Usage analytics: off unless the build carries ET_APP_ID + ET_WRITE_KEY
  // (lib/core/telemetry/telemetry.dart). Waits at most 2 s, never throws.
  await Telemetry.init();

  // Made here rather than by a ProviderScope, so that the saved session is being
  // checked while the first screen is built. Lives as long as the app.
  final container = ProviderContainer();
  unawaited(openWhenReady(binding, container));
  runApp(UncontrolledProviderScope(container: container, child: const App()));
}
