import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gate_reco_app/core/auth/permissions.dart';
import 'package:gate_reco_app/core/network/api_response.dart';
import 'package:gate_reco_app/features/approvals/data/approvals_repository.dart';
import 'package:gate_reco_app/features/gate_entry/data/dto/check_challan_uniqueness_response.dart';
import 'package:gate_reco_app/features/gate_entry/data/dto/create_gate_entry_request.dart';
import 'package:gate_reco_app/features/gate_entry/data/dto/gate_entry_response.dart';
import 'package:gate_reco_app/features/gate_entry/data/gate_entry_repository_impl.dart';
import 'package:gate_reco_app/features/gate_entry/domain/gate_entry_repository.dart';
import 'package:gate_reco_app/features/gate_entry/domain/models/gate_entry.dart';
import 'package:gate_reco_app/features/gate_entry/domain/models/gate_entry_item.dart';
import 'package:gate_reco_app/features/gate_entry/presentation/controllers/gate_entry_form_controller.dart';
import 'package:gate_reco_app/features/gate_entry/presentation/gate_entry_form_page.dart';

class _Gate implements GateEntryRepository {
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

class _Status extends ApprovalStatusController {
  @override
  ApprovalStatus build() => const ApprovalStatus(enabled: true, materialRequired: true, canDecide: true, known: true);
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

GateEntry _entry({int qty = 0, String? date = '2026-12-23'}) => GateEntry(
      id: 'e1',
      gateMovement: GateMovement.inMovement,
      challanNo: '778812',
      lrNumber: 'LR1',
      transporterName: 'Local',
      vehicleNo: 'MH12AB1234',
      driverContactNo: '9876543210',
      vendorName: 'Acme Ltd',
      items: [GateEntryItem(id: 'i1', poNumber: '', materialCode: 'FREE1', challanQty: qty, uom: 'EA')],
      documentDate: date,
    );

Map<String, dynamic> _json(Object? date) => {
      'id': 'e1', 'gateEntryNo': 'GE-1', 'gateMovement': 'in', 'challanNo': '1', 'transporterName': '', //
      'vehicleNo': '', 'vendorName': '', 'items': <dynamic>[], 'documentDate': date, 'remarks': 'Two boxes wet',
    };

void main() {
  Future<void> open(WidgetTester t, GateEntry entry) async {
    t.view.physicalSize = const Size(900, 2600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    _Save.sent.clear();
    await t.pumpWidget(ProviderScope(
      overrides: [
        gateEntryRepositoryProvider.overrideWithValue(_Gate()),
        approvalStatusProvider.overrideWith(_Status.new),
        gateEntryFormControllerProvider.overrideWith(_Save.new),
        permissionsProvider.overrideWithValue(const Permissions({'gate_entry.create', 'gate_entry.edit'})),
      ],
      child: MaterialApp(home: GateEntryFormPage(initialEntry: entry)),
    ));
    await t.pumpAndSettle();
  }

  String shown(WidgetTester t, String label) =>
      t.widget<TextFormField>(find.widgetWithText(TextFormField, label)).controller!.text;

  Future<void> update(WidgetTester t) async {
    await t.tap(find.widgetWithText(FilledButton, 'Update Gate Entry').last);
    await t.pumpAndSettle();
  }

  test('the remark of a new entry goes under the name the server knows', () {
    final json = const CreateGateEntryRequest(
        gateMovement: 'in', vendorCode: '', vendorName: '', invoiceEntries: [], remark: 'Two boxes wet').toJson();
    expect(json['remarks'], 'Two boxes wet');
    expect(json.containsKey('remark'), false);
  });

  test('the invoice date is the same day whatever clock the server runs on', () {
    for (final sent in ['2026-12-23', '2026-12-23T00:00:00.000Z', '2026-12-22T18:30:00.000Z']) {
      expect(GateEntryResponse.fromJson(_json(sent)).documentDate, '2026-12-23', reason: sent);
    }
    expect(GateEntryResponse.fromJson(_json(null)).documentDate, isNull);
    expect(GateEntryResponse.fromJson(_json('')).documentDate, isNull);
    expect(GateEntryResponse.fromJson(_json(null)).remark, 'Two boxes wet');
  });

  testWidgets('an entry saved without a quantity can be edited, and shows its invoice date', (t) async {
    await open(t, _entry());
    expect(shown(t, 'Quantity (Optional)'), '');
    expect(shown(t, 'Invoice Date'), '2026-12-23');
    await update(t);
    expect(find.text('Enter valid quantity'), findsNothing);
    final sent = _Save.sent.single;
    expect((sent['items'] as List).single, {'material_code': 'FREE1', 'po_number': '', 'challan_qty': 0, 'uom': 'EA'});
    expect((sent['invoice_entries'] as List).single['documentDate'], '2026-12-23');
  });

  testWidgets('a real quantity is shown and kept; no invoice date stays empty', (t) async {
    await open(t, _entry(qty: 12, date: null));
    expect(shown(t, 'Quantity (Optional)'), '12');
    expect(shown(t, 'Invoice Date'), '');
    await update(t);
    expect(((_Save.sent.single['items'] as List).single as Map)['challan_qty'], 12);
  });
}
