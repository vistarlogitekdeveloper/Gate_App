import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gate_reco_app/core/auth/permissions.dart';
import 'package:gate_reco_app/core/network/api_response.dart';
import 'package:gate_reco_app/features/approvals/data/approvals_repository.dart';
import 'package:gate_reco_app/features/gate_entry/data/gate_entry_repository_impl.dart';
import 'package:gate_reco_app/features/gate_entry/domain/gate_entry_repository.dart';
import 'package:gate_reco_app/features/gate_entry/domain/models/count_sheet.dart';
import 'package:gate_reco_app/features/gate_entry/presentation/count_sheets_page.dart';
import 'package:gate_reco_app/features/stock/data/stock_repository.dart';

/// One saved sheet to a page.
class _Gate implements GateEntryRepository {
  int calls = 0;
  bool empty = false;
  @override
  Future<ApiResponse<CountSheetPage>> getCountSheets({String? search, int page = 1, int limit = 25}) async {
    calls++;
    return ApiResponse(
      success: true,
      message: '',
      data: CountSheetPage(
        sheets: [if (!empty) CountSheetSummary.fromJson({'countSheetNo': '1489$page', 'entryCount': 1, 'vehicleNos': 'MH01SAVED'})],
        page: page,
        totalPages: 2,
        total: 2,
      ),
    );
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Approvals implements ApprovalsRepository {
  final asked = <String>[];
  bool down = false;
  int more = 0;
  // (number, adds to): held by an older server, on a saved sheet, and today's.
  List<(String?, String?)> waiting = [('14898', null), (null, '14800')];
  @override
  Future<({List<HeldEntry> entries, int total, Map<String, int> counts})> list(
      {required String status, String q = '', int page = 1}) async {
    asked.add('$status "$q"');
    if (down) throw Exception('offline');
    return (
      entries: [
        for (final (no, addTo) in waiting)
          HeldEntry(
            id: 'h$no$addTo',
            status: 'pending',
            vehicleNo: 'MH14KA4972',
            invoices: const [HeldInvoice(challanNo: '1382'), HeldInvoice(challanNo: '1383')],
            blocked: const [HeldLine(materialCode: 'K115645N49'), HeldLine(materialCode: 'K115645N49')],
            submittedBy: 'Gate Security User',
            countSheetNo: no,
            addToCountSheet: addTo,
          ),
      ],
      total: waiting.length + more,
      counts: const <String, int>{},
    );
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Status extends ApprovalStatusController {
  _Status(this.first);
  final ApprovalStatus first;
  @override
  ApprovalStatus build() => first;
  void now(ApprovalStatus s) => state = s;
}

const _on = ApprovalStatus(enabled: true, known: true, pending: 1);

void main() {
  late _Gate gate;
  late _Approvals approvals;
  late _Status status;

  setUp(() {
    gate = _Gate();
    approvals = _Approvals();
  });

  Future<void> open(WidgetTester t, {ApprovalStatus first = _on}) async {
    t.view.physicalSize = const Size(900, 2000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(ProviderScope(
      overrides: [
        gateEntryRepositoryProvider.overrideWithValue(gate),
        approvalsRepositoryProvider.overrideWithValue(approvals),
        approvalStatusProvider.overrideWith(() => status = _Status(first)),
        stockSettingsProvider.overrideWith((ref) async => null),
        permissionsProvider.overrideWithValue(const Permissions({'gate_entry.view'})),
      ],
      child: const MaterialApp(home: Scaffold(body: CountSheetsPage())),
    ));
    await t.pumpAndSettle();
  }

  testWidgets('a number that waits for the admin is listed above the saved ones', (t) async {
    await open(t);
    expect(find.text('Count Sheet 14898'), findsOneWidget);
    expect(find.text('Waiting for approval'), findsOneWidget); // the one adding to a saved sheet makes none
    expect(find.text('2 invoices'), findsOneWidget);
    expect(find.text('Blocked material: K115645N49'), findsOneWidget);
    expect(find.text('By Gate Security User. Not saved until the admin approves.'), findsOneWidget);
    expect(find.text('Count Sheet 14891'), findsOneWidget);
    expect(t.getTopLeft(find.text('Count Sheet 14898')).dy, lessThan(t.getTopLeft(find.text('Count Sheet 14891')).dy));
    // Not a saved sheet: nothing to print or gate out.
    expect(find.byTooltip('Print count sheet'), findsOneWidget);
  });

  testWidgets('without a number yet it goes by its vehicle and invoices', (t) async {
    approvals.waiting = [(null, null)];
    await open(t);
    expect(find.text('MH14KA4972'), findsOneWidget); // the title, not repeated below it
    expect(find.text('Invoices: 1382, 1383'), findsOneWidget);
    expect(find.text('By Gate Security User. Gets its count sheet number when the admin approves.'), findsOneWidget);
    expect(find.textContaining('null'), findsNothing);
  });

  testWidgets('searched by its number, and no "nothing matches" when only it does', (t) async {
    await open(t);
    gate.empty = true;
    await t.enterText(find.byType(TextField), '14898');
    await t.pump(const Duration(milliseconds: 400));
    await t.pumpAndSettle();
    expect(approvals.asked.last, 'pending "14898"');
    expect(find.text('Count Sheet 14898'), findsOneWidget);
    expect(find.textContaining('No count sheet matches'), findsNothing);
  });

  testWidgets('more than fit are counted', (t) async {
    approvals.more = 7;
    await open(t);
    expect(find.text('7 more waiting for approval, see Approvals.'), findsOneWidget);
    expect(find.textContaining('2 count sheets'), findsOneWidget);
    expect(find.textContaining(' 8 waiting for approval.'), findsOneWidget);
  });

  testWidgets('approvals off, or not reachable: the list is as before', (t) async {
    await open(t, first: ApprovalStatus.off);
    expect(approvals.asked, isEmpty);
    expect(find.text('Count Sheet 14891'), findsOneWidget);
    // Known to be on only after the list was there.
    status.now(_on);
    await t.pumpAndSettle();
    expect(find.text('Waiting for approval'), findsOneWidget);

    approvals.down = true;
    await t.tap(find.byTooltip('Refresh'));
    await t.pumpAndSettle();
    expect(find.text('Waiting for approval'), findsNothing);
    expect(find.text('Count Sheet 14891'), findsOneWidget);
  });

  testWidgets('once decided, the page is loaded again', (t) async {
    await open(t);
    final before = gate.calls;
    approvals.waiting = [];
    status.now(const ApprovalStatus(enabled: true, known: true));
    await t.pumpAndSettle();
    expect(gate.calls, before + 1);
    expect(find.text('Waiting for approval'), findsNothing);
  });
}
