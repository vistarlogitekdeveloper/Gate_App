import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gate_reco_app/core/auth/session_check.dart';
import 'package:gate_reco_app/core/auth/session_controller.dart';
import 'package:gate_reco_app/core/auth/session_state.dart';
import 'package:gate_reco_app/core/network/dio_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Answers GET /auth/me with the steps of [script], the last one for ever: an
/// int is that HTTP status, 'drop' a dropped connection, 'page' the sign-in
/// page of a Wi-Fi network instead of an answer, 'proxy' a company proxy that
/// blocks the address, 'wait' no answer at all.
class _Server implements HttpClientAdapter {
  _Server(this.script);
  List<Object> script;
  int calls = 0;

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? body, Future<void>? cancel) async {
    calls++;
    final step = script.first;
    if (script.length > 1) script = script.sublist(1);
    if (step == 'drop') {
      throw DioException.connectionError(requestOptions: options, reason: 'XMLHttpRequest onError');
    }
    if (step == 'wait') return Completer<ResponseBody>().future;
    if (step == 'page' || step == 'proxy') {
      return ResponseBody.fromString('<html>Welcome to Plant Wi-Fi</html>', step == 'page' ? 200 : 403, headers: {
        Headers.contentTypeHeader: ['text/html'],
      });
    }
    return ResponseBody.fromString(
      jsonEncode(step == 200
          ? {
              'success': true,
              'message': 'ok',
              'data': {
                'id': 'u1',
                'organizationId': 'o1',
                'employeeCode': 'G1',
                'fullName': 'Gate Guard',
                'email': 'guard@example.test',
                'role': 'admin',
                'isActive': true,
              },
            }
          : {'success': false, 'message': 'no'}),
      step as int,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

/// Stands for the screens of the app.
class _App extends StatelessWidget {
  const _App();
  static int built = 0;

  @override
  Widget build(BuildContext context) {
    built++;
    return const Scaffold(body: Text('the app'));
  }
}

Future<ProviderContainer> _open(WidgetTester t, _Server server, {String? token = 'saved'}) async {
  SharedPreferences.setMockInitialValues({if (token != null) 'auth_token': token});
  final container = ProviderContainer();
  addTearDown(container.dispose);
  container.read(dioProvider).httpClientAdapter = server;
  await t.pumpWidget(UncontrolledProviderScope(
    container: container,
    child: MaterialApp(builder: (_, child) => SessionCheck(child: child!), home: const _App()),
  ));
  await t.pump();
  return container;
}

/// Lets the tries of one check (a second and three seconds apart) run out.
Future<void> _tries(WidgetTester t) async {
  await t.pump(const Duration(seconds: 2));
  await t.pump(const Duration(seconds: 4));
  await t.pump();
}

SessionState _session(ProviderContainer c) => c.read(sessionControllerProvider);
Future<String?> _saved() async => (await SharedPreferences.getInstance()).getString('auth_token');

void main() {
  for (final down in ['drop', 500, 503, 'page', 'proxy']) {
    testWidgets('no answer at start ($down): the session is kept, and it says so', (t) async {
      final c = await _open(t, _Server([down]));
      await _tries(t);
      expect(_session(c), isA<SessionRestoring>());
      expect(await _saved(), 'saved');
      expect(find.text('Cannot reach the server'), findsOneWidget);
      expect(find.text('the app'), findsNothing);
      await t.pumpWidget(const SizedBox.shrink());
      c.dispose();
    });
  }

  for (final refusal in [401, 403]) {
    testWidgets('a refusal at start ($refusal) signs out', (t) async {
      final c = await _open(t, _Server([refusal]));
      await _tries(t);
      expect(_session(c), isA<Unauthenticated>());
      expect(await _saved(), isNull);
      expect(find.text('the app'), findsOneWidget);
    });
  }

  testWidgets('it comes back by itself once the server answers', (t) async {
    final server = _Server(['drop']);
    final c = await _open(t, server);
    await _tries(t);
    expect(find.text('Cannot reach the server'), findsOneWidget);
    server.script = [200];
    await t.pump(const Duration(seconds: 10));
    await t.pump();
    expect(_session(c), isA<Authenticated>());
    expect(find.text('the app'), findsOneWidget);
    final calls = server.calls;
    await t.pump(const Duration(minutes: 1));
    expect(server.calls, calls, reason: 'and stops asking');
  });

  testWidgets('Try again asks at once', (t) async {
    final server = _Server(['drop']);
    final c = await _open(t, server);
    await _tries(t);
    server.script = [200];
    await t.tap(find.text('Try again'));
    await t.pump(const Duration(milliseconds: 10));
    await t.pump(const Duration(milliseconds: 10));
    expect(_session(c), isA<Authenticated>());
  });

  testWidgets('someone else can sign in instead', (t) async {
    final c = await _open(t, _Server(['drop']));
    await _tries(t);
    await t.tap(find.text('Sign in as someone else'));
    await t.pump(const Duration(seconds: 1));
    expect(_session(c), isA<Unauthenticated>());
    expect(await _saved(), isNull);
    expect(find.text('the app'), findsOneWidget);
    await t.pump(const Duration(minutes: 1));
    expect(_session(c), isA<Unauthenticated>());
  });

  testWidgets('while it is being checked, not the sign-in page but a loader', (t) async {
    final c = await _open(t, _Server(['wait']));
    await t.pump(const Duration(seconds: 1));
    expect(_session(c), isA<SessionRestoring>());
    expect(find.text('the app'), findsNothing);
    expect(find.text('Cannot reach the server'), findsNothing);
    await t.pumpWidget(const SizedBox.shrink());
    c.dispose();
  });

  testWidgets('no screen is built, and so nothing loads, before the answer', (t) async {
    _App.built = 0;
    final server = _Server(['drop']);
    await _open(t, server);
    await _tries(t);
    expect(_App.built, 0);
    server.script = [200];
    await t.pump(const Duration(seconds: 10));
    await t.pump();
    expect(_App.built, 1);
  });

  testWidgets('without a saved session it goes straight on', (t) async {
    final server = _Server([200]);
    final c = await _open(t, server, token: null);
    expect(_session(c), isA<Unauthenticated>());
    expect(find.text('the app'), findsOneWidget);
    expect(server.calls, 0);
  });
}
