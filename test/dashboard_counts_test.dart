import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gate_reco_app/core/auth/permissions.dart';
import 'package:gate_reco_app/core/auth/session_controller.dart';
import 'package:gate_reco_app/core/auth/session_state.dart';
import 'package:gate_reco_app/core/auth/user_role.dart';
import 'package:gate_reco_app/core/network/api_client.dart';
import 'package:gate_reco_app/core/network/dio_provider.dart';
import 'package:gate_reco_app/features/auth/domain/models/organization.dart';
import 'package:gate_reco_app/features/auth/domain/models/user.dart';
import 'package:gate_reco_app/features/dashboard/presentation/dashboard_page.dart';
import 'package:gate_reco_app/features/reconciliation/presentation/reco_page.dart';

const _summary = {
  'totalGateEntriesToday': 238,
  'totalGateEntriesMonth': 7753,
  'notGatedOut': 1971,
  'gatedOutToday': 24,
  'totalGrnPosted': 3111,
  'lastGrnUpload': '2026-12-19T06:00:00.000Z',
  'pendingGrnCount': 6233,
  'pendingGrnAging0To1': 215,
  'pendingGrnAging2To3': 392,
  'pendingGrnAgingMoreThan3': 5626,
  'grnNotPostedCases': 1354,
  'quantityMismatchCases': 136,
  'duplicateGrnCases': 74,
  'poMaterialMismatchCases': 3479,
  'openExceptions': 5043,
  'resolvedToday': 3,
  'gateTat': 353,
  'dockTat': 0,
};

/// The server: every request is kept; the counts are its own.
class _Api implements ApiClient {
  final asked = <(String, Map<String, dynamic>)>[];
  Map<String, dynamic> summary = _summary;
  Completer<void>? holdList;
  Completer<void>? holdNext;
  int total = 120;

  List<Map<String, dynamic>> to(String path) => [
        for (final (p, q) in asked)
          if (p == path) q
      ];

  @override
  Future<Map<String, dynamic>> getRaw(String path, {Map<String, dynamic>? queryParameters, dynamic cancelToken}) async {
    final q = queryParameters ?? const <String, dynamic>{};
    asked.add((path, q));
    if (path == '/reports/dashboard-summary') return {'success': true, 'data': summary};
    if (path != '/reconciliations') return {'success': true, 'data': <dynamic>[]};
    await holdList?.future;
    final hold = holdNext;
    holdNext = null;
    await hold?.future;
    final page = q['page'] as int? ?? 1;
    final limit = q['limit'] as int? ?? 50;
    final today = q['filter'] == 'today';
    return {
      'success': true,
      'data': [
        for (var i = (page - 1) * limit; i < page * limit && i < total; i++)
          {
            'id': 'r$i', 'gateEntryId': 'g$i', 'gateEntryNo': '${q['q'] ?? 'GE'}-$i', //
            'status': 'grn_not_posted', 'statusLabel': 'GRN Not Posted', 'gateTimestamp': '2026-12-30T06:00:00.000Z',
          },
      ],
      'pagination': {
        'page': page, 'limit': limit, 'total': total, 'totalPages': (total / limit).ceil(), //
        'hasNext': page * limit < total, 'hasPrev': page > 1,
      },
      'reconciliation': {
        'summary': {
          'gateEntries': {
            'total': today ? 238 : 41875, 'matched': today ? 11 : 30599, 'nonMatched': today ? 227 : 11276, //
            'openExceptions': today ? 7 : 5043, 'resolved': 2,
            'byStatus': {
              'matched': today ? 11 : 30599, 'pendingGrn': today ? 215 : 6233, 'notForGrn': today ? 5 : 0, //
              'grnNotPosted': today ? 4 : 1354, 'quantityMismatch': today ? 2 : 136, 'duplicateGrn': today ? 1 : 74,
              'wrongPoMaterial': today ? 0 : 3479,
            },
          },
          'orphanGrns': {'total': 9672},
        },
      },
    };
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Session extends SessionController {
  _Session(this.role);
  final UserRole role;
  @override
  SessionState build() => Authenticated(
      user: User(
          id: 'u1', organizationId: 'o1', employeeCode: null, fullName: 'Trial', email: 't@t.local', role: role.name, isActive: true),
      organization: const Organization(id: 'o1', code: 'TRY', name: 'Trial', isActive: true),
      role: role);
}

void main() {
  late _Api api;
  setUp(() => api = _Api());

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> open(WidgetTester t, Widget page, UserRole role, {Size size = const Size(1500, 3400)}) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(ProviderScope(
      overrides: [
        apiClientProvider.overrideWithValue(api),
        sessionControllerProvider.overrideWith(() => _Session(role)),
        permissionsProvider.overrideWithValue(const Permissions({})),
      ],
      child: MaterialApp(home: page),
    ));
    await settle(t);
  }

  /// The number standing with [label].
  Finder number(String label, String value) => find.descendant(
      of: find.ancestor(of: find.text(label), matching: find.byWidgetPredicate((w) => w is Column || w is Row || w is ListTile)),
      matching: find.text(value));

  group("the manager's dashboard", () {
    testWidgets('shows the numbers of the server, not of what was downloaded', (t) async {
      await open(t, const DashboardPage(), UserRole.warehouseManager);
      expect(number('Gate entries today', '238'), findsWidgets);
      expect(find.text('this month 7753'), findsOneWidget);
      expect(number('Gate In', '1971'), findsWidgets);
      expect(number('Gate Out', '24'), findsWidgets);
      expect(number('GRN posted', '3111'), findsWidgets);
      expect(find.text('this month, last upload 19 Dec'), findsOneWidget);
      expect(number('0-1 Day', '215'), findsWidgets);
      expect(number('> 3 Days', '5626'), findsWidgets);
      expect(number('Open exceptions', '5043'), findsWidgets);
      expect(number('Resolved today', '3'), findsWidgets);
      expect(api.to('/gate-entries'), isEmpty);
      expect(api.to('/reports/dashboard-summary'), hasLength(1));
      expect(api.to('/reconciliations'), hasLength(1));
    });

    testWidgets('names every kind of exception, the biggest first', (t) async {
      await open(t, const DashboardPage(), UserRole.admin);
      final titles = t.widgetList<ListTile>(find.byType(ListTile)).map((w) => (w.title! as Text).data).toList();
      expect(titles, [
        'Pending GRN',
        'Pending GRN older than 3 days',
        'PO, material or invoice date differs',
        'GRN not posted',
        'Quantity mismatch',
        'Duplicate GRN',
      ]);
      expect(number('Quantity mismatch', '136'), findsWidgets);
    });

    testWidgets("today's reconciliation: counted by the server, five to look at", (t) async {
      await open(t, const DashboardPage(), UserRole.admin);
      final asked = api.to('/reconciliations').single;
      expect(asked['view'], 'page');
      expect(asked['filter'], 'today');
      expect(asked['limit'], 5);
      expect(asked['status'], isNot(contains('matched,')));
      expect(number('Not matched', '222'), findsWidgets, reason: 'without those that need no GRN');
      expect(number('Missing GRN', '219'), findsWidgets);
      expect(find.text('GE-4'), findsOneWidget);
    });

    testWidgets('does not wait for the slowest part', (t) async {
      api.holdList = Completer<void>();
      await open(t, const DashboardPage(), UserRole.admin);
      expect(find.text('this month 7753'), findsOneWidget);
      api.holdList!.complete();
      await settle(t);
      expect(find.text('GE-4'), findsOneWidget);
    });

    testWidgets('on a phone the menu at the bottom does not cover the last card', (t) async {
      await open(t, const DashboardPage(), UserRole.admin, size: const Size(400, 800));
      for (var i = 0; i < 4; i++) {
        await t.drag(find.byType(ListView).first, const Offset(0, -3000));
        await settle(t);
      }
      expect(t.getBottomLeft(find.text('Resolved today')).dy, lessThan(800 - 80));
    });

    testWidgets('a number the server does not know is a dash, not a nought', (t) async {
      api.summary = {...api.summary}
        ..remove('notGatedOut')
        ..remove('lastGrnUpload');
      await open(t, const DashboardPage(), UserRole.admin);
      expect(number('Gate In', '–'), findsWidgets);
      expect(find.text('this month'), findsOneWidget);
    });
  });

  testWidgets('the executive sees what waits, of all entries, without downloading them', (t) async {
    await open(t, const DashboardPage(), UserRole.warehouseExecutive);
    expect(number('Pending GRNs', '6233'), findsWidgets);
    expect(number("Today's Entries", '238'), findsWidgets);
    expect(number('Matched', '11'), findsWidgets);
    expect(number('Pending', '215'), findsWidgets);
    expect(number('Exception', '7'), findsWidgets);
    expect(api.to('/gate-entries'), isEmpty);
    expect(api.to('/reconciliations').map((q) => q['limit']), everyElement(1));
  });

  group('the Reconciliation page', () {
    Future<void> openPage(WidgetTester t, {Size size = const Size(1500, 3400)}) =>
        open(t, const RecoPage(), UserRole.warehouseManager, size: size);
    Map<String, dynamic> last() => api.to('/reconciliations').last;

    testWidgets('loads one page, and counts everything', (t) async {
      await openPage(t);
      expect(last(), {'view': 'page', 'page': 1, 'limit': 50});
      expect(find.text('120 records'), findsOneWidget);
      expect(find.text('Pending GRN · 6233'), findsOneWidget);
      expect(find.text('Pending Gate Entry · 9672'), findsOneWidget);
      expect(find.text('Open exceptions · 5043'), findsOneWidget);
      expect(find.text('Resolved · 2'), findsOneWidget);
      expect(find.text('Showing 1–50 of 120'), findsOneWidget);
      expect(t.widget<OutlinedButton>(find.widgetWithText(OutlinedButton, 'Previous')).onPressed, isNull);
    });

    testWidgets('on a phone the menu at the bottom does not cover Next', (t) async {
      api.total = 3;
      await openPage(t, size: const Size(400, 800));
      await t.drag(find.byType(ListView).first, const Offset(0, -3000));
      await t.pumpAndSettle();
      expect(t.getBottomLeft(find.widgetWithText(FilledButton, 'Next')).dy, lessThan(800 - 80));
    });

    testWidgets('goes to the next page and back', (t) async {
      await openPage(t);
      Future<void> press(Type button, String label) async {
        await t.ensureVisible(find.widgetWithText(button, label));
        await t.tap(find.widgetWithText(button, label));
        await settle(t);
      }

      await press(FilledButton, 'Next');
      expect(last()['page'], 2);
      await press(FilledButton, 'Next');
      expect(find.text('Showing 101–120 of 120'), findsOneWidget);
      expect(find.text('GE-119'), findsOneWidget);
      expect(t.widget<FilledButton>(find.widgetWithText(FilledButton, 'Next')).onPressed, isNull);
      await press(OutlinedButton, 'Previous');
      expect(last()['page'], 2);
    });

    testWidgets('a status, a period or a search is asked of the server, from its first page', (t) async {
      await openPage(t);
      await t.ensureVisible(find.widgetWithText(FilledButton, 'Next'));
      await t.tap(find.widgetWithText(FilledButton, 'Next'));
      await settle(t);
      await t.ensureVisible(find.text('Open exceptions · 5043'));
      await t.tap(find.text('Open exceptions · 5043'));
      await settle(t);
      expect(last(), {'view': 'page', 'page': 1, 'limit': 50, 'status': 'open'});
      await t.enterText(find.byType(TextField).first, 'MH12');
      await t.pump(const Duration(milliseconds: 500));
      await settle(t);
      expect(last(), {'view': 'page', 'page': 1, 'limit': 50, 'status': 'open', 'q': 'MH12'});
      expect(find.text('MH12-0'), findsOneWidget, reason: 'what the server found is shown, whatever field it was in');
    });

    testWidgets('a slow answer does not replace a newer one', (t) async {
      await openPage(t);
      final slow = api.holdNext = Completer<void>();
      await t.enterText(find.byType(TextField).first, 'OLD');
      await t.pump(const Duration(milliseconds: 500));
      await t.enterText(find.byType(TextField).first, 'NEW');
      await t.pump(const Duration(milliseconds: 500));
      await settle(t);
      expect(find.text('NEW-0'), findsOneWidget);
      slow.complete();
      await settle(t);
      expect(find.text('NEW-0'), findsOneWidget);
    });
  });
}
