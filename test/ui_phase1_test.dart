import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gate_reco_app/core/ui/formatters.dart';
import 'package:gate_reco_app/core/ui/widgets/section_header.dart';
import 'package:gate_reco_app/core/ui/widgets/unsaved_changes_guard.dart';
import 'package:gate_reco_app/core/ui/widgets/updated_ago.dart';

void main() {
  group('formatMinutes (TAT as people say it)', () {
    test('under an hour stays in minutes', () {
      expect(formatMinutes(0), '0 min');
      expect(formatMinutes(45), '45 min');
      expect(formatMinutes(59.9), '59 min');
    });
    test('hours and minutes', () {
      expect(formatMinutes(60), '1 h');
      expect(formatMinutes(185), '3 h 5 min');
    });
    test('days and hours (the dashboard\'s 12889 mins)', () {
      expect(formatMinutes(12889), '8 d 22 h');
      expect(formatMinutes(1440), '1 d');
      expect(formatMinutes(1500), '1 d 1 h');
    });
    test('bad numbers do not crash', () {
      expect(formatMinutes(-5), '0 min');
      expect(formatMinutes(double.nan), '0 min');
    });
  });

  group('AppDates (two shapes everywhere)', () {
    final at = DateTime(2026, 11, 27, 15, 13);
    test('full and short', () {
      expect(AppDates.full.format(at), '27 Nov 2026, 3:13 PM');
      expect(AppDates.short.format(at), '27 Nov, 3:13 PM');
    });
    test('date, day and time parts match', () {
      expect(AppDates.date.format(at), '27 Nov 2026');
      expect(AppDates.day.format(at), '27 Nov');
      expect(AppDates.time.format(at), '3:13 PM');
    });
  });

  group('updatedAgo', () {
    final now = DateTime(2026, 12, 22, 10);
    String ago(Duration d) => updatedAgo(now.subtract(d), now: now);
    test('steps', () {
      expect(ago(const Duration(seconds: 3)), 'Updated just now');
      expect(ago(const Duration(seconds: 20)), 'Updated 20 s ago');
      expect(ago(const Duration(minutes: 3)), 'Updated 3 min ago');
      expect(ago(const Duration(hours: 2)), 'Updated 2 h ago');
    });
  });

  group('UnsavedChangesGuard', () {
    Future<void> openForm(WidgetTester tester, {required bool changed}) async {
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => UnsavedChangesGuard(
                    hasChanges: changed,
                    child: Scaffold(
                      appBar: AppBar(title: const Text('Create Gate Entry')),
                      body: const Text('form'),
                    ),
                  ),
                )),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('form'), findsOneWidget);
    }

    testWidgets('nothing typed: back leaves at once', (tester) async {
      await openForm(tester, changed: false);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text('form'), findsNothing);
      expect(find.text('Discard this entry?'), findsNothing);
    });

    testWidgets('typed: back asks; Keep editing stays, Discard leaves',
        (tester) async {
      await openForm(tester, changed: true);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text('Discard this entry?'), findsOneWidget);

      await tester.tap(find.text('Keep editing'));
      await tester.pumpAndSettle();
      expect(find.text('form'), findsOneWidget);

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Discard'));
      await tester.pumpAndSettle();
      expect(find.text('form'), findsNothing);
    });
  });

  testWidgets('PageSummary is one line of text, no second heading',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: PageSummary(text: '3 count sheets with stock left.')),
    ));
    expect(find.text('3 count sheets with stock left.'), findsOneWidget);
    expect(find.byType(SectionHeader), findsNothing);
  });

  testWidgets('UpdatedAgo shows nothing before the first load',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: UpdatedAgo(at: null)),
    ));
    expect(find.textContaining('Updated'), findsNothing);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: UpdatedAgo(at: DateTime.now())),
    ));
    expect(find.text('Updated just now'), findsOneWidget);
  });
}
