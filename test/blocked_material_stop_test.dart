import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gate_reco_app/core/auth/permissions.dart';
import 'package:gate_reco_app/core/network/api_response.dart';
import 'package:gate_reco_app/features/approvals/data/approvals_repository.dart';
import 'package:gate_reco_app/features/gate_entry/data/dto/check_challan_uniqueness_response.dart';
import 'package:gate_reco_app/features/gate_entry/data/dto/create_gate_entry_request.dart';
import 'package:gate_reco_app/features/gate_entry/data/gate_entry_repository_impl.dart';
import 'package:gate_reco_app/features/gate_entry/domain/gate_entry_repository.dart';
import 'package:gate_reco_app/features/gate_entry/domain/models/count_sheet.dart';
import 'package:gate_reco_app/features/gate_entry/domain/models/gate_entry.dart';
import 'package:gate_reco_app/features/gate_entry/domain/models/vendor.dart';
import 'package:gate_reco_app/features/gate_entry/presentation/controllers/gate_entry_form_controller.dart';
import 'package:gate_reco_app/features/gate_entry/presentation/gate_entry_form_page.dart';

/// The real gate entry form; what it asks and sends is kept in memory.
class _Gate implements GateEntryRepository {
  @override
  Future<ReservedCountSheet?> reserveCountSheet() async => const ReservedCountSheet(id: 's1', countSheetNo: '00012');
  @override
  Future<void> giveBackCountSheet(String countSheetId) async {}
  @override
  Future<ApiResponse<List<Vendor>>> searchVendors(String query) async => ApiResponse(success: true, message: '', data: const []);
  @override
  Future<ApiResponse<CheckChallanUniquenessResponse>> checkChallanUniqueness(String challanNo,
          {String? vendorCode, String? financialYear}) async =>
      ApiResponse(
          success: true,
          message: '',
          data: CheckChallanUniquenessResponse.fromJson({
            'success': true,
            'message': '',
            'data': {'challanNo': challanNo, 'isUnique': true},
          }));
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Approvals implements ApprovalsRepository {
  final asked = <List<String>>[];
  bool down = false;
  @override
  Future<Map<String, String?>> checkMaterials(Iterable<String> codes) async {
    asked.add(codes.toList());
    if (down) throw Exception('offline');
    return {for (final c in codes) if (c == 'K026675') c: 'Actuator'};
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Status extends ApprovalStatusController {
  final ApprovalStatus now;
  _Status(this.now);
  @override
  ApprovalStatus build() => now;
}

class _Save extends GateEntryFormController {
  static final sent = <Map<String, dynamic>>[];
  @override
  FutureOr<void> build() {}
  @override
  Future<GateEntry?> submit(Map<String, dynamic> params,
      {String? gateEntryId, String? attachmentFileName, String? attachmentPath, List<int>? bytes}) async {
    sent.add(params);
    throw Exception('kept by the test');
  }
}

const _guard = ApprovalStatus(enabled: true, known: true);
final _material = find.ancestor(of: find.textContaining('Material / Part Number'), matching: find.byType(TextFormField));

void main() {
  late _Approvals approvals;

  Future<void> open(WidgetTester t, ApprovalStatus status) async {
    t.view.physicalSize = const Size(900, 2600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    approvals = _Approvals();
    _Save.sent.clear();
    await t.pumpWidget(ProviderScope(
      overrides: [
        gateEntryRepositoryProvider.overrideWithValue(_Gate()),
        approvalsRepositoryProvider.overrideWithValue(approvals),
        approvalStatusProvider.overrideWith(() => _Status(status)),
        gateEntryFormControllerProvider.overrideWith(_Save.new),
        permissionsProvider.overrideWithValue(const Permissions({'gate_entry.create'})),
      ],
      child: const MaterialApp(home: GateEntryFormPage()),
    ));
    await t.pumpAndSettle();
  }

  Future<void> material(WidgetTester t, String code) async {
    await t.enterText(_material, code);
    await t.pump(const Duration(milliseconds: 700));
    await t.pumpAndSettle();
  }

  Future<void> fillRest(WidgetTester t) async {
    Future<void> type(String label, String v) => t.enterText(find.widgetWithText(TextFormField, label), v);
    await type('Invoice/Challan Number', '778812');
    await t.tap(find.widgetWithText(TextFormField, 'Invoice Date'));
    await t.pumpAndSettle();
    await t.tap(find.text('OK'));
    await t.pumpAndSettle();
    await type('Vendor Name', 'Acme Ltd');
    await type('LR Number', 'LR1');
    await type('Driver Contact No *', '9876543210');
    await type('Transporter Name', 'Local');
    await type('Vehicle Number', 'MH12AB1234');
    await t.pump(const Duration(seconds: 1));
    await t.pumpAndSettle();
  }

  Future<void> tapButton(WidgetTester t, String label) async {
    await t.ensureVisible(find.widgetWithText(FilledButton, label).last);
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(FilledButton, label).last);
    await t.pumpAndSettle();
  }

  test('the choice travels with the save', () {
    CreateGateEntryRequest r(bool? v) => CreateGateEntryRequest(
        gateMovement: 'in', vendorCode: '', vendorName: '', invoiceEntries: const [], requestApproval: v);
    expect(r(false).toJson()['requestApproval'], false);
    expect(r(true).toJson()['requestApproval'], true);
    expect(r(null).toJson().containsKey('requestApproval'), false);
  });

  testWidgets('closing the popup stops the entry until the material is changed', (t) async {
    await open(t, _guard);
    await fillRest(t);
    await material(t, 'K026675');
    expect(find.text('Blocked material'), findsOneWidget);
    expect(find.text('K026675 · Actuator'), findsOneWidget);
    await t.tap(find.text('Close'));
    await t.pumpAndSettle();
    expect(find.text('Blocked material. Enter another one.'), findsOneWidget);

    // Save asks again; closed again: nothing is sent.
    await tapButton(t, 'Confirm Gate Entry');
    expect(find.text('Blocked material'), findsOneWidget);
    await t.tap(find.text('Close'));
    await t.pumpAndSettle();
    expect(_Save.sent, isEmpty);

    await material(t, 'FREE1');
    expect(find.text('Blocked material. Enter another one.'), findsNothing);
    await tapButton(t, 'Confirm Gate Entry');
    expect(_Save.sent.single['request_approval'], false);
  });

  testWidgets('Send for approval: the button says so, no gate pass, and the choice is sent', (t) async {
    await open(t, _guard);
    await material(t, 'K026675');
    await tapButton(t, 'Send for approval');
    expect(find.textContaining('Fill in the form'), findsOneWidget);
    expect(find.text('Confirm Gate Entry'), findsNothing);
    expect(find.text('Confirm & Print Gate Pass'), findsNothing);
    await fillRest(t);
    await tapButton(t, 'Send for approval');
    expect(_Save.sent.single['request_approval'], true);
  });

  testWidgets('sent for approval, the number on the form is not this vehicle\'s', (t) async {
    await open(t, const ApprovalStatus(enabled: true, known: true, numberOnApproval: true));
    expect(find.text('00012'), findsOneWidget);
    await material(t, 'K026675');
    await tapButton(t, 'Send for approval');
    expect(find.text('00012'), findsNothing);
    expect(find.text('Given when the admin approves'), findsOneWidget);
    expect(find.text('Do not use 00012 for this vehicle.'), findsOneWidget);
    await material(t, 'FREE1');
    expect(find.text('00012'), findsOneWidget);
    expect(find.text('Given when the admin approves'), findsNothing);
  });

  testWidgets('an older server keeps the number on the form', (t) async {
    await open(t, _guard);
    await material(t, 'K026675');
    await tapButton(t, 'Send for approval');
    expect(find.text('00012'), findsOneWidget);
  });

  testWidgets('another material after choosing approval starts over', (t) async {
    await open(t, _guard);
    await material(t, 'K026675');
    await tapButton(t, 'Send for approval');
    await material(t, 'FREE1');
    expect(find.text('Confirm Gate Entry'), findsOneWidget);
    await material(t, 'K026675');
    expect(find.text('Blocked material'), findsOneWidget);
  });

  testWidgets('saved before the check was done: it is checked first', (t) async {
    await open(t, _guard);
    await fillRest(t);
    await t.enterText(_material, 'K026675');
    await t.pump();
    await tapButton(t, 'Confirm Gate Entry');
    expect(find.text('Blocked material'), findsOneWidget);
    expect(_Save.sent, isEmpty);
    await tapButton(t, 'Send for approval'); // goes on with the save
    expect(_Save.sent.single['request_approval'], true);
  });

  testWidgets('a check that fails does not say "approval": the server then refuses a blocked one', (t) async {
    await open(t, _guard);
    approvals.down = true;
    await fillRest(t);
    await material(t, 'K026675');
    expect(find.text('Blocked material'), findsNothing);
    await tapButton(t, 'Confirm Gate Entry');
    expect(_Save.sent.single['request_approval'], false);
  });

  testWidgets('where it is required, nothing is saved without a material number, admin or not', (t) async {
    for (final decides in [false, true]) {
      await open(t, ApprovalStatus(enabled: true, materialRequired: true, canDecide: decides, known: true));
      expect(find.text('Material / Part Number *'), findsOneWidget);
      await fillRest(t);
      await tapButton(t, 'Confirm Gate Entry');
      expect(find.text('Enter the material number'), findsOneWidget);
      await material(t, '-');
      await tapButton(t, 'Confirm Gate Entry');
      expect(_Save.sent, isEmpty);
      await material(t, 'FREE1');
      await tapButton(t, 'Confirm Gate Entry');
      expect(_Save.sent, hasLength(1));
      await t.pumpWidget(const SizedBox());
    }
  });

  testWidgets('a refused save shows the red field; its message goes as soon as a number is entered', (t) async {
    await open(t, const ApprovalStatus(enabled: true, materialRequired: true, known: true));
    await fillRest(t);
    t.view.physicalSize = const Size(900, 600);
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('Confirm Gate Entry'));
    await t.pumpAndSettle();
    expect(_material.hitTestable(), findsNothing);
    await tapButton(t, 'Confirm Gate Entry');
    expect(find.text('Enter the material number').hitTestable(), findsOneWidget);

    await material(t, 'K026675');
    await t.tap(find.text('Close'));
    await t.pumpAndSettle();
    expect(find.text('Enter the material number'), findsNothing);
    expect(find.text('Blocked material. Enter another one.'), findsOneWidget);
    await material(t, 'FREE1');
    expect(find.text('Enter the material number'), findsNothing);
    expect(find.text('Blocked material. Enter another one.'), findsNothing);
  });

  testWidgets('elsewhere it stays optional', (t) async {
    await open(t, const ApprovalStatus(known: true));
    expect(find.text('Material / Part Number (Optional)'), findsOneWidget);
    await fillRest(t);
    await tapButton(t, 'Confirm Gate Entry');
    expect(_Save.sent, hasLength(1));
  });

  test('the server says whether it is required', () {
    expect(ApprovalStatus.fromJson(const {'enabled': true, 'materialRequired': true}).materialRequired, true);
    expect(ApprovalStatus.fromJson(const {'enabled': true}).materialRequired, false); // older server
  });

  testWidgets('an admin, and an organisation without it, are never asked', (t) async {
    for (final s in const [ApprovalStatus(enabled: true, canDecide: true, known: true), ApprovalStatus(known: true)]) {
      await open(t, s);
      await material(t, 'K026675');
      expect(find.text('Blocked material'), findsNothing);
      expect(approvals.asked, isEmpty);
      await t.pumpWidget(const SizedBox());
    }
  });

  group('several invoices, some with a blocked material', () {
    Future<void> invoice(WidgetTester t, int i, String no, String code) async {
      if (i > 0) {
        await t.tap(find.text('Add Invoice/Challan'));
        await t.pumpAndSettle();
        await t.enterText(find.widgetWithText(TextFormField, 'Challan Number ${i + 1}'), no);
        await t.tap(find.widgetWithText(TextFormField, 'Invoice Date').at(i));
        await t.pumpAndSettle();
        await t.tap(find.text('OK'));
        await t.pumpAndSettle();
      }
      await t.enterText(_material.at(i), code);
      await t.pump(const Duration(milliseconds: 700));
      await t.pumpAndSettle();
    }

    List<(Object?, Object?)> sent() => [
          for (final e in _Save.sent.single['invoice_entries'] as List) (e['challanNo'], e['partNumber']),
        ];

    testWidgets('the popup names the invoice; removed there, the others are saved', (t) async {
      await open(t, _guard);
      await fillRest(t);
      await invoice(t, 0, '778812', 'FREE1');
      await invoice(t, 1, '778813', 'K026675');
      expect(find.text('Invoice 778813 (2 of 2)'), findsOneWidget);
      await t.tap(find.text('Remove this invoice'));
      await t.pumpAndSettle();
      expect(find.text('Invoice 778813 removed.'), findsOneWidget);
      expect(find.text('Challan Number 2'), findsNothing);
      await tapButton(t, 'Confirm Gate Entry');
      expect(find.text('Blocked material'), findsNothing);
      expect(sent(), [('778812', 'FREE1')]);
      expect(_Save.sent.single['request_approval'], false);
    });

    testWidgets('kept, nothing is saved; the first invoice can be removed on the form too', (t) async {
      await open(t, _guard);
      await fillRest(t);
      expect(find.byTooltip('Remove challan'), findsNothing);
      await invoice(t, 0, '778812', 'K026675');
      expect(find.text('Remove this invoice'), findsNothing); // nothing else to go on with
      await t.tap(find.text('Close'));
      await t.pumpAndSettle();
      await invoice(t, 1, '778813', 'FREE1');
      expect(find.text('Blocked material. Enter another one or remove this invoice.'), findsOneWidget);
      await tapButton(t, 'Confirm Gate Entry');
      expect(find.text('Invoice 778812 (1 of 2)'), findsOneWidget);
      await t.tap(find.text('Close'));
      await t.pumpAndSettle();
      expect(_Save.sent, isEmpty);

      await t.tap(find.byTooltip('Remove challan').first);
      await t.pumpAndSettle();
      expect(find.textContaining('Blocked material'), findsNothing);
      await tapButton(t, 'Confirm Gate Entry');
      expect(sent(), [('778813', 'FREE1')]);
    });

    testWidgets('removed while saving: each blocked one is asked about, then the guard confirms what is left', (t) async {
      await open(t, _guard);
      await fillRest(t);
      await invoice(t, 0, '778812', 'K026675');
      await t.tap(find.text('Close'));
      await t.pumpAndSettle();
      await invoice(t, 1, '778813', 'FREE1');
      await invoice(t, 2, '778814', 'K026675');
      await t.tap(find.text('Close'));
      await t.pumpAndSettle();
      await tapButton(t, 'Confirm Gate Entry');
      await t.tap(find.text('Remove this invoice'));
      await t.pumpAndSettle();
      expect(find.text('Invoice 778814 (2 of 2)'), findsOneWidget);
      await t.tap(find.text('Remove this invoice'));
      await t.pumpAndSettle();
      expect(_Save.sent, isEmpty);
      await tapButton(t, 'Confirm Gate Entry');
      expect(sent(), [('778813', 'FREE1')]);
    });

    testWidgets('sent for approval with all invoices; removing the blocked one makes it a normal save again', (t) async {
      await open(t, _guard);
      await fillRest(t);
      await invoice(t, 0, '778812', 'FREE1');
      await invoice(t, 1, '778813', 'K026675');
      await tapButton(t, 'Send for approval');
      expect(find.text('Confirm Gate Entry'), findsNothing);
      await tapButton(t, 'Send for approval');
      expect(sent(), [('778812', 'FREE1'), ('778813', 'K026675')]);
      expect(_Save.sent.single['request_approval'], true);

      _Save.sent.clear();
      await t.tap(find.byTooltip('Remove challan').last);
      await t.pumpAndSettle();
      await tapButton(t, 'Confirm Gate Entry');
      expect(sent(), [('778812', 'FREE1')]);
      expect(_Save.sent.single['request_approval'], false);
    });
  });
}
