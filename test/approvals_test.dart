import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gate_reco_app/core/auth/permissions.dart';
import 'package:gate_reco_app/core/auth/user_role.dart';
import 'package:gate_reco_app/features/approvals/data/approvals_repository.dart';
import 'package:gate_reco_app/features/approvals/presentation/approval_notice.dart';
import 'package:gate_reco_app/features/approvals/presentation/approvals_page.dart';
import 'package:gate_reco_app/features/approvals/presentation/held_dialog.dart';
import 'package:gate_reco_app/features/gate_entry/data/dto/create_gate_entry_request.dart';

Map<String, dynamic> heldJson({String status = 'pending', String? remark}) => {
      'id': 'h1',
      'status': status,
      'gateMovement': 'in',
      'vehicleNo': 'MH12AB1234',
      'vendorName': 'Acme',
      'invoices': [
        {
          'challanNo': 'INV-1',
          'items': [
            {'materialCode': 'K026675', 'qty': 5, 'uom': 'EA', 'blocked': true},
            {'materialCode': 'FREE1', 'qty': 2, 'uom': 'EA', 'blocked': false},
          ],
        },
      ],
      'blocked': [
        {'challanNo': 'INV-1', 'materialCode': 'K026675', 'description': 'Actuator', 'qty': 5, 'uom': 'EA'},
      ],
      'submittedBy': 'Gopal Guard',
      'submittedAt': '2026-12-23T05:00:00.000Z',
      if (status != 'pending') 'decidedBy': 'Asha Admin',
      if (status != 'pending') 'decidedAt': '2026-12-23T06:00:00.000Z',
      'decisionRemark': remark,
      'gateEntryNos': status == 'approved' ? ['GE-1'] : [],
      'countSheetNo': '00012',
    };

/// Answers from memory; keeps what it was asked to do.
class _Repo implements ApprovalsRepository {
  ApprovalStatus now;
  final calls = <String>[];
  String? failWith;
  _Repo(this.now);

  @override
  Future<ApprovalStatus> status() async => now;
  @override
  Future<void> markSeen(List<String> ids) async => calls.add('seen ${ids.join(',')}');
  @override
  Future<({List<HeldEntry> entries, int total, Map<String, int> counts})> list(
          {required String status, String q = '', int page = 1}) async =>
      (
        entries: [HeldEntry.fromJson(heldJson(status: status))],
        total: 1,
        counts: {'pending': 1, 'approved': 1, 'rejected': 1},
      );
  @override
  Future<HeldEntry> decide(String id, {required bool approve, String remark = ''}) async {
    if (failWith != null) throw Exception(failWith);
    calls.add('${approve ? 'approve' : 'reject'} $id "$remark"');
    return HeldEntry.fromJson(heldJson(status: approve ? 'approved' : 'rejected', remark: remark));
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Status extends ApprovalStatusController {
  final ApprovalStatus first;
  _Status(this.first);
  @override
  ApprovalStatus build() => first;
  @override
  Future<void> refresh() async => state = await ref.read(approvalsRepositoryProvider).status();
}

Widget _app(_Repo repo, Widget home) => ProviderScope(
      overrides: [
        approvalsRepositoryProvider.overrideWithValue(repo),
        approvalStatusProvider.overrideWith(() => _Status(repo.now)),
      ],
      child: MaterialApp(home: home),
    );

void main() {
  testWidgets('a waiting entry says when it gets its number, or which sheet it joins', (t) async {
    Future<void> show(Map<String, dynamic> change) => t.pumpWidget(MaterialApp(
        home: Scaffold(body: HeldEntryCard(entry: HeldEntry.fromJson({...heldJson(), 'countSheetNo': null, ...change}), onPhoto: (_) {}))));
    await show({});
    expect(find.text('Gets its count sheet number when approved'), findsOneWidget);
    await show({'addToCountSheet': '00007'});
    expect(find.text('Adds to Count Sheet 00007'), findsOneWidget);
    await show({'status': 'rejected'});
    expect(find.textContaining('ount sheet number'), findsNothing);
  });

  test('a save tells the server this app understands a held entry', () {
    const r = CreateGateEntryRequest(gateMovement: 'in', vendorCode: 'V', vendorName: 'A', invoiceEntries: []);
    expect(r.toJson()['acceptsHold'], true);
  });

  test('the create answer: held, or an ordinary created entry', () {
    final held = EntryHeldForApproval.fromCreate({'held': true, 'heldEntry': heldJson()});
    expect(held!.heldEntryId, 'h1');
    expect(held.materials, ['K026675']);
    expect(held.countSheetNo, '00012');
    expect(EntryHeldForApproval.fromCreate({'id': 'x'}), isNull);
    expect(EntryHeldForApproval.fromCreate([{'id': 'x'}]), isNull);
    expect(EntryHeldForApproval.fromCreate(null), isNull);
  });

  test('the badge counts what waits for an approver, and news for a guard', () {
    final d = [HeldEntry.fromJson(heldJson(status: 'approved'))];
    expect(ApprovalStatus(enabled: true, canDecide: true, pending: 3, decisions: d).badge, 3);
    expect(ApprovalStatus(enabled: true, pending: 3, decisions: d).badge, 1);
    expect(ApprovalStatus.fromJson(const {'enabled': false}).enabled, false);
  });

  test('only Admin approves and keeps the list, until an admin ticks others', () {
    for (final r in UserRole.values) {
      for (final p in ['gate_entry.release_blocked', 'gate_entry.blocked_list']) {
        expect(kRoleDefaults[r]!.contains(p), r == UserRole.admin, reason: '$p for ${r.label}');
      }
    }
  });

  testWidgets('an approver approves with a remark', (t) async {
    final repo = _Repo(const ApprovalStatus(enabled: true, canDecide: true, pending: 1));
    await t.pumpWidget(_app(repo, const ApprovalsPage()));
    await t.pumpAndSettle();
    expect(find.text('Pending (1)'), findsOneWidget);
    expect(find.textContaining('K026675'), findsOneWidget);
    expect(find.text('Count Sheet 00012'), findsOneWidget);
    await t.ensureVisible(find.widgetWithText(FilledButton, 'Approve'));
    await t.tap(find.widgetWithText(FilledButton, 'Approve'));
    await t.pumpAndSettle();
    await t.enterText(find.widgetWithText(TextField, 'Remark (optional)'), 'OK for this lot');
    await t.tap(find.descendant(of: find.byType(AlertDialog), matching: find.widgetWithText(FilledButton, 'Approve')));
    await t.pumpAndSettle();
    expect(repo.calls, ['approve h1 "OK for this lot"']);
    expect(find.text('MH12AB1234 approved. Count Sheet 00012'), findsOneWidget);
  });

  testWidgets('an approval the server refuses stays open and says why', (t) async {
    final repo = _Repo(const ApprovalStatus(enabled: true, canDecide: true, pending: 1))..failWith = 'Already rejected by Asha.';
    await t.pumpWidget(_app(repo, Scaffold(body: DecideDialog(entry: HeldEntry.fromJson(heldJson()), approve: true))));
    await t.tap(find.widgetWithText(FilledButton, 'Approve'));
    await t.pumpAndSettle();
    expect(find.text('Already rejected by Asha.'), findsOneWidget);
    expect(find.byType(DecideDialog), findsOneWidget);
  });

  testWidgets('a rejected entry says its count sheet number was not used', (t) async {
    await t.pumpWidget(_app(_Repo(const ApprovalStatus(enabled: true, canDecide: true)), const ApprovalsPage()));
    await t.pumpAndSettle();
    await t.tap(find.text('Rejected (1)'));
    await t.pumpAndSettle();
    expect(find.text('Count Sheet 00012 (not used)'), findsOneWidget);
  });

  testWidgets('a guard sees the entries but no Approve or Reject', (t) async {
    await t.pumpWidget(_app(_Repo(const ApprovalStatus(enabled: true, pending: 1)), const ApprovalsPage()));
    await t.pumpAndSettle();
    expect(find.text('MH12AB1234'), findsOneWidget);
    expect(find.text('Approve'), findsNothing);
    expect(find.text('Reject'), findsNothing);
  });

  testWidgets('a guard is told once, and a form being filled keeps its text', (t) async {
    final repo = _Repo(const ApprovalStatus(enabled: true));
    await t.pumpWidget(_app(repo, Scaffold(body: ApprovalNotice(onOpen: () {}, child: const Material(child: TextField())))));
    await t.enterText(find.byType(TextField), 'half typed');
    repo.now = ApprovalStatus(enabled: true, decisions: [HeldEntry.fromJson(heldJson(status: 'rejected', remark: 'Return it'))]);
    final c = ProviderScope.containerOf(t.element(find.byType(ApprovalNotice)));
    await c.read(approvalStatusProvider.notifier).refresh();
    await t.pumpAndSettle();
    expect(find.text('MH12AB1234 rejected by Asha Admin. Remark: Return it'), findsOneWidget);
    expect(find.text('half typed'), findsOneWidget);
    await t.tap(find.byTooltip('Close'));
    await t.pumpAndSettle();
    expect(find.byType(DecisionBar), findsNothing);
    expect(repo.calls, ['seen h1']);
  });

  testWidgets('View on a decision opens the list it is in', (t) async {
    final repo = _Repo(ApprovalStatus(enabled: true, decisions: [HeldEntry.fromJson(heldJson(status: 'approved'))]));
    final open = ValueNotifier(false);
    await t.pumpWidget(_app(
      repo,
      Scaffold(
        body: ApprovalNotice(
          onOpen: () => open.value = true,
          child: ValueListenableBuilder(
              valueListenable: open, builder: (_, v, __) => v ? const ApprovalsPage() : const SizedBox()),
        ),
      ),
    ));
    await t.tap(find.text('View'));
    await t.pumpAndSettle();
    expect(t.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Approved (1)')).selected, true);
    expect(repo.calls, ['seen h1']);
    expect(find.byType(DecisionBar), findsNothing);
  });

  testWidgets('an approver hears about a new entry, not about old ones', (t) async {
    final repo = _Repo(const ApprovalStatus(enabled: true, canDecide: true, pending: 1));
    await t.pumpWidget(_app(repo, Scaffold(body: ApprovalNotice(onOpen: () {}, child: const SizedBox()))));
    await t.pumpAndSettle();
    expect(find.byType(SnackBar), findsNothing);
    repo.now = const ApprovalStatus(enabled: true, canDecide: true, pending: 2);
    await ProviderScope.containerOf(t.element(find.byType(ApprovalNotice))).read(approvalStatusProvider.notifier).refresh();
    await t.pump();
    expect(find.text('2 entries are waiting for your approval'), findsOneWidget);
  });

  testWidgets('after Save the guard reads that it waits for the admin', (t) async {
    await t.pumpWidget(MaterialApp(
      home: Builder(
        builder: (c) => TextButton(
          onPressed: () => showHeldDialog(c, const EntryHeldForApproval('h1', ['K026675'], photoFailed: true, countSheetNo: '00012')),
          child: const Text('go'),
        ),
      ),
    ));
    await t.tap(find.text('go'));
    await t.pumpAndSettle();
    expect(find.text('Sent to the admin for approval'), findsOneWidget);
    expect(find.text('Blocked material: K026675'), findsOneWidget);
    expect(find.text('Count Sheet No. 00012'), findsOneWidget);
    expect(find.textContaining('No count sheet number yet'), findsNothing);
  });

  testWidgets('without a number the guard is told not to use the one on the form', (t) async {
    Future<void> open({String? formNumber}) async {
      await t.pumpWidget(MaterialApp(
        home: Builder(
          builder: (c) => TextButton(
            onPressed: () => showHeldDialog(c, const EntryHeldForApproval('h1', ['K026675'], photoFailed: true), formNumber: formNumber),
            child: const Text('go'),
          ),
        ),
      ));
      await t.tap(find.text('go'));
      await t.pumpAndSettle();
    }

    await open(); // added to a saved count sheet: the form showed none of its own
    expect(find.textContaining('No count sheet number yet'), findsNothing);
    await t.tap(find.text('OK'));
    await t.pumpAndSettle();
    await open(formNumber: '00012');
    expect(find.text('No count sheet number yet. Do not use 00012 for this vehicle: the next vehicle gets it.'), findsOneWidget);
    expect(find.textContaining('photo could not be uploaded'), findsOneWidget);
  });
}
