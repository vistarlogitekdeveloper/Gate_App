import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gate_reco_app/core/config/env.dart';
import 'package:gate_reco_app/core/ui/widgets/test_server_strip.dart';

void main() {
  test('a build that is told nothing talks to production', () {
    // The live website is built without an address.
    expect(Env.baseUrl, 'https://api.vistarlogitek.com/api/v1/gate');
    expect(Env.testServer, isNull);
    expect(Env.addressFrom(' '), Env.production);
  });

  test('a build can be given another server, by its address alone or in full', () {
    const full = 'http://localhost:5871/api/v1/gate';
    expect(Env.addressFrom('http://localhost:5871'), full);
    expect(Env.addressFrom('http://localhost:5871/'), full);
    expect(Env.addressFrom('http://localhost:5871/api/v1/gate/'), full);
    expect(Env.addressFrom('uat-api.vistarlogitek.com'), 'https://uat-api.vistarlogitek.com/api/v1/gate');
    expect(Env.testServerOf(full), 'localhost:5871');
    expect(Env.testServerOf(Env.addressFrom('https://api.vistarlogitek.com')), isNull);
  });

  Widget app(String? server) => MaterialApp(
        builder: (_, child) => TestServerStrip(server: server, child: child!),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showDialog<void>(context: context, builder: (_) => const AlertDialog(title: Text('Saved'))),
              child: const Text('Save'),
            ),
          ),
        ),
      );

  testWidgets('every page says so while it is not production, also behind a dialog', (tester) async {
    await tester.pumpWidget(app('localhost:5871'));
    final strip = find.text('Test server: localhost:5871. Nothing here is real.');
    expect(strip, findsOneWidget);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Saved'), findsOneWidget);
    expect(strip.hitTestable(), findsOneWidget);
  });

  testWidgets('a screen reader says it too', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(app('localhost:5871'));
    expect(find.semantics.byLabel(RegExp('Test server')), findsOne);
    handle.dispose();
  });

  testWidgets('on production nothing is added', (tester) async {
    await tester.pumpWidget(app(null));
    expect(find.textContaining('Test server'), findsNothing);
    expect(tester.getTopLeft(find.byType(Scaffold)), Offset.zero);
  });
}
