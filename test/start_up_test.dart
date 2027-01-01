import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gate_reco_app/app.dart';
import 'package:gate_reco_app/core/network/dio_provider.dart';
import 'package:gate_reco_app/core/routing/app_router.dart';
import 'package:gate_reco_app/core/startup/start_up.dart';
import 'package:gate_reco_app/core/ui/theme.dart';
import 'package:gate_reco_app/features/auth/presentation/login_page.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Confirms the session once [answer] completes, or drops the line when [drop]
/// is set. Everything else gets an empty answer.
class _Server implements HttpClientAdapter {
  final answer = Completer<void>();
  bool drop = false;

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? body, Future<void>? cancel) async {
    final me = options.path.contains('/auth/me');
    if (me && drop) {
      throw DioException.connectionError(requestOptions: options, reason: 'XMLHttpRequest onError');
    }
    if (me) await answer.future;
    return ResponseBody.fromString(
      jsonEncode({
        'success': true,
        'message': 'ok',
        'data': me
            ? {
                'id': 'u1',
                'organizationId': 'o1',
                'employeeCode': 'G1',
                'fullName': 'Gate Guard',
                'email': 'guard@example.test',
                'role': 'admin',
                'isActive': true,
              }
            : null,
      }),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

/// How the app opens: the start screen stays until the right screen is there,
/// in the right letters and colours, and nobody waits for ever.
void main() {
  late _Server server;

  ProviderContainer container(Map<String, Object> saved) {
    SharedPreferences.setMockInitialValues(saved);
    // Here, not in setUp: its answer has to run on the test's own clock.
    server = _Server();
    final c = ProviderContainer(
      overrides: [
        dioProvider.overrideWith((ref) => Dio(BaseOptions(baseUrl: 'http://127.0.0.1:1'))..httpClientAdapter = server),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  Future<void> open(WidgetTester tester, ProviderContainer c) {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    return tester.pumpWidget(UncontrolledProviderScope(container: c, child: const App()));
  }

  Future<void> frames(WidgetTester tester, [int count = 6]) async {
    for (var i = 0; i < count; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
  }

  /// Lets what the screens started run out, so nothing is left at the end.
  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(minutes: 2));
  }

  String place(ProviderContainer c) => c.read(routerProvider).routerDelegate.currentConfiguration.uri.path;

  testWidgets('nobody signed in: straight to the login page, in the saved colours', (tester) async {
    final c = container({'vistar.themeMode': 'dark'});
    unawaited(openWhenReady(tester.binding, c, waitForSession: true));
    await open(tester, c);
    while (!tester.binding.sendFramesToEngine) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(find.byType(LoginPage), findsOneWidget);
    expect(Theme.of(tester.element(find.byType(LoginPage))).brightness, Brightness.dark);
    await finish(tester);
  });

  testWidgets('signed in: nothing is drawn before their own screen', (tester) async {
    final c = container({'auth_token': 'made-up-token'});
    unawaited(openWhenReady(tester.binding, c, waitForSession: true));
    await open(tester, c);
    await frames(tester);
    expect(tester.binding.sendFramesToEngine, isFalse);

    server.answer.complete();
    while (!tester.binding.sendFramesToEngine) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(place(c), isNot(anyOf('', '/login')));
    expect(find.byType(LoginPage), findsNothing);
    // The signed-in app refreshes permissions and approvals on timers, and the
    // tear-down that would cancel them comes after the check for pending ones.
    c.dispose();
    await finish(tester);
  });

  testWidgets('no server: says so at once instead of after the limit', (tester) async {
    final c = container({'auth_token': 'made-up-token'});
    server.drop = true;
    unawaited(openWhenReady(tester.binding, c, waitForSession: true));
    await open(tester, c);
    var waited = 0;
    while (!tester.binding.sendFramesToEngine) {
      await tester.pump(const Duration(milliseconds: 16));
      waited += 16;
    }
    expect(find.text('Cannot reach the server'), findsOneWidget);
    expect(waited, lessThan(1000));
    c.dispose();
    await finish(tester);
  });

  testWidgets('a server that does not answer: opens after five seconds', (tester) async {
    final c = container({'auth_token': 'made-up-token'});
    unawaited(openWhenReady(tester.binding, c, waitForSession: true));
    await open(tester, c);
    await tester.pump(const Duration(seconds: 4));
    expect(tester.binding.sendFramesToEngine, isFalse);
    await tester.pump(const Duration(seconds: 2));
    expect(tester.binding.sendFramesToEngine, isTrue);
    c.dispose();
    await finish(tester);
  });

  test('the fonts of both themes come with the app', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    GoogleFonts.config.allowRuntimeFetching = false;
    addTearDown(() => GoogleFonts.config.allowRuntimeFetching = true);
    AppTheme.light();
    AppTheme.dark();
    await GoogleFonts.pendingFonts(); // throws for one that is not bundled
  });

  group('web/index.html', () {
    final page = File('web/index.html').readAsStringSync();

    test('shows its start screen without asking anybody for anything', () {
      final before = page.substring(0, page.indexOf('_flutter.loader.load'));
      expect(before, contains('data:image/webp;base64,'));
      expect(before, isNot(contains('fonts.googleapis.com')));
      expect(before, isNot(contains('.png")')));
    });

    test('keeps it until the app has drawn something, however long that takes', () {
      expect(page, contains('flutter-first-frame'));
      expect(page, isNot(contains('hideVistarSplash, 8000')));
    });
  });
}
