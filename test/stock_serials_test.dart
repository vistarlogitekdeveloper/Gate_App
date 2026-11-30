// Barcode tracking: labels as the server keeps them, and where a piece is.
import 'package:flutter_test/flutter_test.dart';
import 'package:gate_reco_app/features/stock/data/stock_repository.dart';
import 'package:gate_reco_app/features/stock/domain/stock_models.dart';
import 'package:gate_reco_app/features/stock/presentation/stock_widgets.dart';

void main() {
  const line = StockLine(
    entryId: 'e1',
    countSheetNo: '00001',
    invoiceNo: 'IDZIHD1215',
    poNumber: 'PO1',
    materialCode: 'K204421',
    received: 10,
    dispatched: 3,
    balance: 7,
    scanned: 9,
    inStock: 6,
    short: 1,
  );

  test('a label is kept trimmed, without spaces, in capitals', () {
    expect(serialKey(' tk12lb 2606 20015 '), 'TK12LB260620015');
  });

  test('a line: 10 pieces, 9 scanned (1 short), 6 still in stock', () {
    expect(line.pieces, 10);
    expect(stockLineCanGo(line, tracking: true), isTrue);
    const allOut = StockLine(
      entryId: 'e1', countSheetNo: '1', invoiceNo: 'I', received: 5, dispatched: 2, balance: 3, scanned: 2, inStock: 0);
    expect(stockLineCanGo(allOut, tracking: true), isFalse, reason: 'unscanned pieces cannot go');
    expect(stockLineCanGo(allOut, tracking: false), isTrue);
  });

  test('a label in stock on this line, or on another one', () {
    final here = StockSerial.fromJson({
      'id': 's1',
      'serial': 'TK12LB260620015',
      'countSheetNo': '00001',
      'invoiceNo': 'IDZIHD1215',
      'poNumber': 'PO1',
      'materialCode': 'K204421',
      'scannedHow': 'camera',
      'inStock': true,
    });
    expect(here.isOn(line), isTrue);
    final other = StockSerial.fromJson({
      'id': 's2',
      'serial': 'TK12LB260620016',
      'countSheetNo': '00002',
      'invoiceNo': 'X',
      'materialCode': 'K204421',
      'inStock': false,
      'outGateEntryNo': 'GE-20261130-0001-10',
    });
    expect(other.isOn(line), isFalse);
    expect(other.inStock, isFalse);
    expect(other.outGateEntryNo, 'GE-20261130-0001-10');
  });

  test('a dispatch line sends its labels', () {
    expect(
      const DispatchLineInput(line: line, qty: 2, serials: ['A1', 'A2']).toJson(),
      {'entryId': 'e1', 'poNumber': 'PO1', 'materialCode': 'K204421', 'qty': 2.0, 'serials': ['A1', 'A2']},
    );
    expect(const DispatchLineInput(line: line, qty: 2).toJson().containsKey('serials'), isFalse);
  });
}
