// The count sheet with put-away locations: suggested LX02 bins (with their
// stock) until put away, then the actual locations, qty and who -- in the
// PDF and in the Excel download (the warehouse's layout).
//
// Set COUNT_SHEET_PDF_OUT to a folder to also write the files there for a look.
import 'dart:io';

import 'package:excel/excel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gate_reco_app/core/auth/user_role.dart';
import 'package:gate_reco_app/features/gate_entry/domain/models/count_sheet_locations.dart';
import 'package:gate_reco_app/features/gate_entry/domain/models/gate_entry.dart';
import 'package:gate_reco_app/features/gate_entry/domain/models/gate_entry_item.dart';
import 'package:gate_reco_app/features/gate_entry/domain/services/count_sheet_excel_service.dart';
import 'package:gate_reco_app/features/gate_entry/domain/services/count_sheet_pdf_service.dart';
import 'package:gate_reco_app/features/gate_entry/presentation/count_sheet_print.dart';

GateEntry _entry(String id, String ge, String inv, String item, String po, int qty) => GateEntry(
      id: id,
      gateEntryNo: ge,
      gateMovement: GateMovement.inMovement,
      challanNo: inv,
      transporterName: 'Castall Technologies',
      vehicleNo: 'MH03CP0772',
      vendorCode: '913228',
      vendorName: 'CASTALL TECHNOLOGIES PVT. LTD.',
      items: [GateEntryItem(poNumber: po, materialCode: item, challanQty: qty, uom: 'NOS')],
      gateTimestamp: DateTime(2026, 12, 1, 12, 58),
      createdBy: 'Gopal Guard',
      countSheetNo: '13870',
    );

final _entries = [
  _entry('e1', 'GE-20261201-0031-86', '2026-27/953', 'K289350', '5501247539', 1680),
  _entry('e2', 'GE-20261201-0032-54', '2026-27/954', 'K090599', '5501153384', 459),
];

final _locations = CountSheetLocations.fromJson({
  'putAwayBy': ['Pawan Putaway'],
  'putAwayAt': '2026-12-01T10:30:00Z',
  'lines': [
    {
      // Put away: 1000 at A-01-02, 680 at B-07-01.
      'entryId': 'e1', 'poNumber': '5501247539', 'materialCode': 'K289350', 'qty': 1680, 'check': 'accepted', 'putAway': 1680,
      'places': [
        {'location': 'A-01-02', 'qty': 1000, 'by': 'Pawan Putaway', 'at': '2026-12-01T10:20:00Z'},
        {'location': 'B-07-01', 'qty': 680, 'by': 'Pawan Putaway', 'at': '2026-12-01T10:30:00Z'},
      ],
      'suggestions': [],
    },
    {
      // Not yet: two bins in the LX02 hold it.
      'entryId': 'e2', 'poNumber': '5501153384', 'materialCode': 'k090599', 'qty': 459, 'check': 'pending', 'putAway': 0,
      'places': [],
      'suggestions': [
        {'location': 'C-02-01', 'available': 300, 'storageType': 'I01'},
        {'location': 'C-02-04', 'available': 40, 'storageType': 'I01'},
      ],
    },
  ],
});

Future<void> _maybeWrite(String name, List<int> bytes) async {
  final dir = Platform.environment['COUNT_SHEET_PDF_OUT'];
  if (dir == null || dir.isEmpty) return;
  await File('$dir/$name').writeAsBytes(bytes);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('lines are matched by invoice + PO + material, whatever the case', () {
    final l = _locations.lineFor('e2', '5501153384', 'K090599');
    expect(l, isNotNull);
    expect(l!.suggestions.map((s) => (s.location, s.stock)), [('C-02-01', 300.0), ('C-02-04', 40.0)]);
    final done = _locations.lineFor('e1', '5501247539', 'K289350')!;
    expect([done.isPutAway, done.fullyPutAway, done.putAway], [true, true, 1680.0]);
    expect(_locations.putAwayBy, ['Pawan Putaway']);
  });

  test('PDF: the Put Away user\'s sheet, everyone else\'s, and none', () async {
    final withLocs = await CountSheetPdfService.build(
      countSheetNo: '13870', entries: _entries, orgCode: 'KB', orgName: 'Default Organization',
      printedBy: 'Pawan Putaway', locations: _locations, withSuggestions: true,
    );
    expect(String.fromCharCodes(withLocs.take(5)), '%PDF-');
    await _maybeWrite('count-sheet-putaway.pdf', withLocs);
    final others = await CountSheetPdfService.build(
      countSheetNo: '13870', entries: _entries, orgCode: 'KB', orgName: 'Default Organization',
      printedBy: 'Asha Admin', locations: _locations,
    );
    expect(String.fromCharCodes(others.take(5)), '%PDF-');
    await _maybeWrite('count-sheet-others.pdf', others);
    final without = await CountSheetPdfService.build(
      countSheetNo: '13870', entries: _entries, orgCode: 'KB', orgName: 'Default Organization', printedBy: 'Asha Admin',
    );
    expect(String.fromCharCodes(without.take(5)), '%PDF-');
  });

  test('Excel, Put Away user: header, items, actual locations, suggestions, put away by', () async {
    final bytes = CountSheetExcelService.build(
      countSheetNo: '13870', entries: _entries, orgCode: 'KB', orgName: 'Default Organization',
      printedBy: 'Asha Admin', printedAt: DateTime(2026, 12, 1, 16, 28), locations: _locations,
      withSuggestions: true,
    );
    await _maybeWrite('count-sheet-locations.xlsx', bytes);
    final x = Excel.decodeBytes(bytes);
    final sh = x['Count Sheet 13870'];
    String v(String ref) => sh.cell(CellIndex.indexByString(ref)).value?.toString() ?? '';
    expect(v('A1'), 'RECEIPT AND PUT AWAY SHEET');
    expect(v('A2'), 'Vistar Logitek Pvt. Ltd. x Knorr-Bremse | Gate Count Sheet');
    expect(v('A5'), '13870');
    // One more column (C) on this sheet: everything from C on is one to the right.
    expect(v('E5'), 'MH03CP0772');
    expect(v('K6'), 'Pawan Putaway', reason: 'Put Away By filled from the app');
    expect([v('A12'), v('B12'), v('C12'), v('D12'), v('G12'), v('N12'), v('P12'), v('R12')], [
      'Sr.', 'Gate Entry No.', 'Suggested Put Away Location', 'Put Away Location', 'Item Code', 'Inv Qty',
      'Physical Qty', 'Variance (Physical − Inv)'
    ]);

    // Item 1, put away in two locations (no suggestions for it).
    expect([v('A13'), v('B13'), v('C13'), v('D13'), v('G13'), v('N13'), v('P13')],
        ['1', 'GE-20261201-0031-86', '', '2 locations', 'K289350', '1680', '1680']);
    expect([v('C14'), v('G14'), v('H14'), v('F14')], ['', 'A-01-02', '1000', 'put away by Pawan Putaway']);
    expect([v('G15'), v('H15')], ['B-07-01', '680']);
    // Item 2, not yet: the suggested bin names (no stock qty) in their own
    // column, with Location / Qty to write alongside.
    expect([v('A16'), v('G16'), v('C16'), v('P16')], ['2', 'K090599', '', '']);
    expect([v('C17'), v('G17'), v('H17'), v('F17')], ['C-02-01', 'Location', 'Qty', '']);
    expect([v('C18'), v('G18'), v('H18')], ['C-02-04', 'Location', 'Qty']);
    expect([v('A20'), v('C19')], ['Total Invoices:', '']);
    expect(v('B20'), contains('COUNTA(F13:F18)'), reason: 'formulas follow the moved columns');
    expect(v('R13'), contains('P13-N13'));
  });

  test('Excel, Put Away user: once put away, the actual location + qty sit next to the suggestions', () async {
    final part = CountSheetLocations.fromJson({
      'lines': [
        {
          'entryId': 'e2', 'poNumber': '5501153384', 'materialCode': 'K090599', 'qty': 459, 'putAway': 300,
          'places': [
            {'location': 'NM_WH_26', 'qty': 300, 'by': 'Pawan Putaway'},
          ],
          'suggestions': [
            {'location': 'NM_WH_26', 'available': 300},
            {'location': 'FLOOR', 'available': 10},
            {'location': 'F1904', 'available': 5},
          ],
        },
      ],
    });
    final bytes = CountSheetExcelService.build(
      countSheetNo: '13870', entries: [_entries[1]], orgCode: 'KB', orgName: 'Default Organization',
      printedBy: 'Pawan Putaway', locations: part, withSuggestions: true,
    );
    final sh = Excel.decodeBytes(bytes)['Count Sheet 13870'];
    String v(String ref) => sh.cell(CellIndex.indexByString(ref)).value?.toString() ?? '';
    expect([v('A13'), v('D13'), v('P13')], ['1', 'NM_WH_26', '300']);
    expect([v('C14'), v('G14'), v('H14')], ['NM_WH_26', 'NM_WH_26', '300']);
    // 159 still to put away: rows to write it in, beside the other suggestions.
    expect([v('C15'), v('G15'), v('H15')], ['FLOOR', 'Location', 'Qty']);
    expect([v('C16'), v('G16'), v('H16')], ['F1904', 'Location', 'Qty']);
    expect(v('A18'), 'Total Invoices:');
  });

  test('Excel, everyone else: the usual sheet plus the actual put-away rows, no suggestions', () async {
    final bytes = CountSheetExcelService.build(
      countSheetNo: '13870', entries: _entries, orgCode: 'KB', orgName: 'Default Organization',
      printedBy: 'Asha Admin', printedAt: DateTime(2026, 12, 1, 16, 28), locations: _locations,
    );
    final sh = Excel.decodeBytes(bytes)['Count Sheet 13870'];
    String v(String ref) => sh.cell(CellIndex.indexByString(ref)).value?.toString() ?? '';
    // Item 1 put away: its two locations.
    expect([v('A13'), v('C13'), v('O13')], ['1', '2 locations', '1680']);
    expect([v('F14'), v('G14')], ['A-01-02', '1000']);
    expect([v('F15'), v('G15')], ['B-07-01', '680']);
    // Item 2 not yet: straight after it the totals -- no suggested or blank rows.
    expect([v('A16'), v('F16')], ['2', 'K090599']);
    expect([v('A17'), v('F17')], ['', '']);
    expect(v('A18'), 'Total Invoices:');
    expect(v('J6'), 'Pawan Putaway', reason: 'Put Away By filled for everyone');
  });

  test('the suggestion sheet goes to Put Away and Gate Security; everyone else the usual one', () {
    expect(countSheetWithSuggestions(UserRole.putAway), isTrue);
    expect(countSheetWithSuggestions(UserRole.gateSecurity), isTrue);
    for (final r in UserRole.values.where((r) => r != UserRole.putAway && r != UserRole.gateSecurity)) {
      expect(countSheetWithSuggestions(r), isFalse, reason: r.name);
    }
    expect(countSheetWithSuggestions(null), isFalse);
  });
}
