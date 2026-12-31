import 'package:data_table_2/data_table_2.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gate_reco_app/core/auth/permissions.dart';
import 'package:gate_reco_app/core/auth/session_controller.dart';
import 'package:gate_reco_app/core/auth/session_state.dart';
import 'package:gate_reco_app/core/auth/user_role.dart';
import 'package:gate_reco_app/core/network/api_client.dart';
import 'package:gate_reco_app/core/network/dio_provider.dart';
import 'package:gate_reco_app/core/ui/widgets/status_chip.dart';
import 'package:gate_reco_app/features/auth/domain/models/organization.dart';
import 'package:gate_reco_app/features/auth/domain/models/user.dart';
import 'package:gate_reco_app/features/gate_entry/presentation/gate_entry_page.dart';
import 'package:gate_reco_app/features/reconciliation/presentation/reco_page.dart';

/// The server: 6,233 entries wait for a GRN, 120 exceptions are open.
class _Api implements ApiClient {
  final asked = <(String, Map<String, dynamic>)>[];
  final sent = <(String, Object?)>[];
  bool refuses = false;

  List<Map<String, dynamic>> get pages => [
        for (final (path, q) in asked)
          if (path == '/reconciliations') q
      ];

  @override
  Future<Map<String, dynamic>> getRaw(String path, {Map<String, dynamic>? queryParameters, dynamic cancelToken}) async {
    final q = queryParameters ?? const <String, dynamic>{};
    asked.add((path, q));
    if (path.startsWith('/gate-entries/')) {
      return {
        'success': true,
        'data': {'id': path.split('/').last, 'gateEntryNo': 'GE-0', 'challanNo': '778812', 'vendorName': 'Acme Ltd', 'vehicleNo': 'MH12AB0000', 'poNumber': 'PO1'},
      };
    }
    final waiting = q['status'] == 'pending_grn';
    final total = waiting ? 6233 : 120;
    final page = q['page'] as int? ?? 1;
    final now = DateTime.now();
    return {
      'success': true,
      'data': [
        for (var i = (page - 1) * 50; i < page * 50 && i < total; i++)
          {
            'id': waiting ? 'gate_g$i' : 'r$i', 'gateEntryId': 'g$i', 'gateEntryNo': '${q['q'] ?? 'GE'}-$i', //
            'challanNo': 'INV$i', 'vendorName': 'Vendor $i', 'vehicleNo': 'MH12AB${'$i'.padLeft(4, '0')}',
            'status': waiting ? 'pending_grn' : (i == 1 ? 'wrong_po_material' : 'quantity_mismatch'),
            'statusLabel': waiting ? 'Pending GRN' : (i == 1 ? 'Invoice Date Mismatch' : 'Quantity Mismatch'),
            'qtyVariance': waiting ? 0 : -3, 'displayReason': 'Reason $i', 'isResolved': false,
            if (!waiting) 'reconciledAt': DateTime(2026, 12, 23, 9, 21).toUtc().toIso8601String(),
            'gateTimestamp': DateTime(now.year, now.month, now.day - i, 12).toUtc().toIso8601String(),
          },
      ],
      'pagination': {
        'page': page, 'limit': 50, 'total': total, 'totalPages': (total / 50).ceil(), 'hasNext': page * 50 < total, 'hasPrev': page > 1, //
      },
      'reconciliation': {
        'summary': {
          'gateEntries': {
            'total': 41875,
            'openExceptions': 120,
            'byStatus': {'pendingGrn': 6233}
          },
        },
      },
    };
  }

  @override
  Future<Map<String, dynamic>> postRaw(String path,
      {dynamic data, Map<String, dynamic>? queryParameters, dynamic cancelToken, dynamic options}) async {
    if (path == '/audit-logs') return {'success': true};
    sent.add((path, data));
    if (refuses) throw Exception('Exception record not found.');
    return {'success': true, 'data': <String, dynamic>{}};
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
    for (var i = 0; i < 8; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> open(WidgetTester t, Widget page,
      {UserRole role = UserRole.warehouseExecutive, Set<String> may = const {}, Size size = const Size(1500, 3400)}) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(ProviderScope(
      overrides: [
        apiClientProvider.overrideWithValue(api),
        sessionControllerProvider.overrideWith(() => _Session(role)),
        permissionsProvider.overrideWithValue(Permissions(may)),
      ],
      child: MaterialApp(home: page),
    ));
    await settle(t);
  }

  Future<void> tap(WidgetTester t, Finder what) async {
    await t.ensureVisible(what);
    await t.pump();
    await t.tap(what);
    await settle(t);
  }

  Finder next() => find.widgetWithText(FilledButton, 'Next');

  group('Pending GRNs', () {
    testWidgets('lists what waits for a GRN, nothing else, by page', (t) async {
      await open(t, const GateEntryPage());
      expect(api.pages.single, {'view': 'page', 'page': 1, 'limit': 50, 'status': 'pending_grn'});
      expect(api.asked.map((a) => a.$1), isNot(contains('/gate-entries')));
      expect(find.text('6233 waiting'), findsOneWidget);
      expect(find.text('GE-0'), findsOneWidget);
      expect(find.text('Vendor 0'), findsOneWidget);
      expect(find.text('MH12AB0000'), findsOneWidget);
      expect(find.text('INV0'), findsOneWidget);
      await tap(t, next());
      expect(api.pages.last['page'], 2);
      expect(find.text('Showing 51–100 of 6233'), findsOneWidget);
    });

    testWidgets('Refresh reads the same page again', (t) async {
      await open(t, const GateEntryPage());
      await tap(t, next());
      await tap(t, find.byTooltip('Refresh'));
      expect(api.pages, hasLength(3));
      expect(api.pages.last['page'], 2);
    });

    testWidgets('says how long each has waited, in sight in a small window', (t) async {
      await open(t, const GateEntryPage(), size: const Size(780, 3400));
      expect(t.getRect(find.byType(StatusChip).first).right, lessThan(t.getRect(find.byType(DataTable2)).right));
      expect(t.getSize(find.byType(StatusChip).first).width, greaterThan(90), reason: 'room for the words');
      expect(find.text('Since today'), findsOneWidget);
      expect(find.text('1 day'), findsOneWidget);
      expect(find.text('12 days'), findsOneWidget);
    });

    testWidgets('is searched on the server', (t) async {
      await open(t, const GateEntryPage());
      await t.enterText(find.byType(TextField), 'MH12');
      await t.pump(const Duration(milliseconds: 500));
      await settle(t);
      expect(api.pages.last, {'view': 'page', 'page': 1, 'limit': 50, 'status': 'pending_grn', 'q': 'MH12'});
      expect(find.text('MH12-0'), findsOneWidget);
    });

    testWidgets('an entry can be verified; a GRN is not made here, it comes from SAP', (t) async {
      await open(t, const GateEntryPage());
      await tap(t, find.text('GE-0'));
      expect(find.text('Gate Entry Details'), findsOneWidget);
      expect(find.text('Material Details'), findsOneWidget);
      expect(find.text('Create GRN'), findsNothing);
      expect(find.textContaining('creating GRN'), findsNothing);
      await tap(t, find.text('Verify'));
      await tap(t, find.text('Save Verification'));
      expect(api.sent.single.$1, '/gate-entries/g0/verify');
      expect(find.text('This entry is already verified.'), findsOneWidget);
    });

    testWidgets('fits a phone', (t) async {
      await open(t, const GateEntryPage(), size: const Size(400, 800));
      expect(find.textContaining('MH12AB0000'), findsOneWidget);
      expect(find.text('Since today'), findsOneWidget);
    });
  });

  group('exceptions', () {
    testWidgets('lists the open ones, by page', (t) async {
      await open(t, const RecoPage());
      expect(api.pages.single, {'view': 'page', 'page': 1, 'limit': 50, 'status': 'open'});
      expect(api.asked.map((a) => a.$1), isNot(contains('/reconciliation/exceptions')));
      expect(find.text('120 open'), findsOneWidget);
      expect(find.text('Reason 0 (Qty variance: -3)'), findsOneWidget);
      expect(find.text('Resolve'), findsNothing, reason: 'an executive may not');
      await tap(t, next());
      expect(find.text('GE-99'), findsOneWidget);
    });

    testWidgets('the date of the last column is in sight in a small window', (t) async {
      await open(t, const RecoPage(), size: const Size(780, 3400));
      expect(t.getRect(find.text('Reconciled At')).right, lessThan(t.getRect(find.byType(DataTable2)).right));
    });

    testWidgets('one opens with everything known of it, without reading the list again', (t) async {
      await open(t, const RecoPage());
      await tap(t, find.text('GE-1'));
      expect(find.text('Reconciliation Detail'), findsOneWidget);
      expect(find.text('MH12AB0000'), findsWidgets, reason: 'the gate entry');
      expect(find.text('Invoice Date Mismatch'), findsWidgets);
      expect(find.text('Resolve exception'), findsNothing);
      expect(find.text('Status: Invoice Date Mismatch | 23 Dec 2026, 9:21 AM'), findsOneWidget, reason: 'by the clock on the wall');
      expect(api.pages, hasLength(1));
    });

    for (final role in [UserRole.warehouseManager, UserRole.warehouseExecutive]) {
      testWidgets('one is resolved, with a note, by who may (${role.name})', (t) async {
        await open(t, const RecoPage(), role: role, may: {'reconciliation.resolve'});
        await tap(t, next());
        await tap(t, find.text('GE-60'));
        await tap(t, find.text('Resolve exception'));
        FilledButton confirm() => t.widget(find.widgetWithText(FilledButton, 'Resolve'));
        expect(confirm().onPressed, isNull, reason: 'not without a note');
        await t.enterText(find.byType(TextField).last, 'Recounted, 3 short');
        await t.pump();
        await tap(t, find.widgetWithText(FilledButton, 'Resolve'));
        expect(api.sent.single.$1, '/reconciliation/exceptions/r60/resolve');
        expect(api.sent.single.$2, {'resolutionNotes': 'Recounted, 3 short'});
        expect(find.text('Reconciliation Detail'), findsNothing, reason: 'back on the list');
        expect(api.pages.last['page'], 2, reason: 'on the page it was on, read again');
      });
    }

    testWidgets('one that could not be resolved stays, and says why', (t) async {
      api.refuses = true;
      await open(t, const RecoPage(), may: {'reconciliation.resolve'});
      await tap(t, find.text('GE-0'));
      await tap(t, find.text('Resolve exception'));
      await t.enterText(find.byType(TextField).last, 'x');
      await t.pump();
      await tap(t, find.widgetWithText(FilledButton, 'Resolve'));
      expect(find.text('Exception record not found.'), findsOneWidget);
      expect(find.text('Reconciliation Detail'), findsOneWidget);
    });

    testWidgets('the GRN upload stays where it was, for who may', (t) async {
      await open(t, const RecoPage(), may: {'reconciliation.sap_upload'});
      expect(find.text('Import SAP GRNs'), findsOneWidget);
    });
  });
}
