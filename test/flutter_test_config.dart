import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:gate_reco_app/core/ui/theme.dart';
import 'package:google_fonts/google_fonts.dart';

/// Loads the bundled fonts once, before the tests of a file.
///
/// Otherwise the first widget test asks for them and ends before they are
/// there, which counts as an animation left running. It also means a layout
/// test measures the letters people see.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  TestWidgetsFlutterBinding.ensureInitialized();
  AppTheme.light();
  AppTheme.dark();
  await GoogleFonts.pendingFonts();
  await testMain();
}
