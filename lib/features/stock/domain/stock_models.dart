// Stock per count sheet and dispatch against it (server: /stock). Optional:
// the organisation's admin switches it on.

String _s(Object? v) => v == null ? '' : v.toString();
String? _sn(Object? v) {
  final s = _s(v).trim();
  return s.isEmpty ? null : s;
}

double _d(Object? v) => v is num ? v.toDouble() : double.tryParse(_s(v)) ?? 0;
int _i(Object? v) => v is num ? v.toInt() : int.tryParse(_s(v)) ?? 0;
DateTime? _t(Object? v) {
  final s = _sn(v);
  return s == null ? null : DateTime.tryParse(s)?.toLocal();
}

List<Map<String, dynamic>> _list(Object? v) =>
    v is List ? v.whereType<Map<String, dynamic>>().toList() : const [];

/// 100 -> "100", 12.5 -> "12.5", 0.3333 -> "0.3333".
String qtyLabel(double q) {
  if (q == q.roundToDouble()) return q.toStringAsFixed(0);
  return q.toStringAsFixed(4).replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
}

class StockSettings {
  const StockSettings({
    required this.enabled,
    required this.canManage,
    required this.canDispatch,
    this.trackSerials = false,
  });
  final bool enabled;
  final bool canManage;
  final bool canDispatch;

  /// Every piece is scanned in (at unloading) and out (on dispatch).
  final bool trackSerials;

  factory StockSettings.fromJson(Map<String, dynamic> j) => StockSettings(
        enabled: j['enabled'] == true,
        canManage: j['canManage'] == true,
        canDispatch: j['canDispatch'] == true,
        trackSerials: j['trackSerials'] == true,
      );
}

/// One invoice line of a count sheet: received, dispatched, balance.
class StockLine {
  const StockLine({
    required this.entryId,
    required this.countSheetNo,
    required this.invoiceNo,
    this.vendorName,
    this.vehicleNo,
    this.poNumber,
    this.materialCode,
    this.description,
    this.uom,
    required this.received,
    required this.dispatched,
    required this.balance,
    this.scanned = 0,
    this.inStock = 0,
    this.short = 0,
  });

  final String entryId;
  final String countSheetNo;
  final String invoiceNo;
  final String? vendorName;
  final String? vehicleNo;
  final String? poNumber;
  final String? materialCode;
  final String? description;
  final String? uom;
  final double received;
  final double dispatched;
  final double balance;

  /// Barcode tracking: labels scanned in on this line, those still in stock
  /// (what can be dispatched), and pieces never scanned.
  final int scanned;
  final int inStock;
  final int short;

  /// Pieces the invoice says came in (scans cannot go above this).
  int get pieces => received.floor();

  /// Identifies the line across reloads (what the server keys it by).
  String get key => '$entryId|${poNumber ?? ''}|${materialCode ?? ''}';

  String get title => materialCode ?? poNumber ?? 'Item';

  factory StockLine.fromJson(Map<String, dynamic> j) => StockLine(
        entryId: _s(j['entryId']),
        countSheetNo: _s(j['countSheetNo']),
        invoiceNo: _s(j['invoiceNo']),
        vendorName: _sn(j['vendorName']),
        vehicleNo: _sn(j['vehicleNo']),
        poNumber: _sn(j['poNumber']),
        materialCode: _sn(j['materialCode']),
        description: _sn(j['description']),
        uom: _sn(j['uom']),
        received: _d(j['received']),
        dispatched: _d(j['dispatched']),
        balance: _d(j['balance']),
        scanned: _i(j['scanned']),
        inStock: _i(j['inStock']),
        short: _i(j['short']),
      );
}

/// One label (piece): where it came in, and where it went.
class StockSerial {
  const StockSerial({
    required this.id,
    required this.serial,
    required this.countSheetNo,
    required this.invoiceNo,
    this.vendorName,
    this.poNumber,
    this.materialCode,
    required this.scannedHow,
    this.scannedAt,
    this.scannedBy,
    required this.inStock,
    this.dispatchedAt,
    this.outGateEntryNo,
    this.dcNo,
    this.partyName,
    this.gatedOutAt,
  });

  final String id;
  final String serial;
  final String countSheetNo;
  final String invoiceNo;
  final String? vendorName;
  final String? poNumber;
  final String? materialCode;
  final String scannedHow;
  final DateTime? scannedAt;
  final String? scannedBy;
  final bool inStock;
  final DateTime? dispatchedAt;
  final String? outGateEntryNo;
  final String? dcNo;
  final String? partyName;
  final DateTime? gatedOutAt;

  /// Came in on this line (invoice + PO + material)?
  bool isOn(StockLine l) =>
      countSheetNo == l.countSheetNo &&
      invoiceNo == l.invoiceNo &&
      (poNumber ?? '') == (l.poNumber ?? '') &&
      (materialCode ?? '') == (l.materialCode ?? '');

  factory StockSerial.fromJson(Map<String, dynamic> j) => StockSerial(
        id: _s(j['id']),
        serial: _s(j['serial']),
        countSheetNo: _s(j['countSheetNo']),
        invoiceNo: _s(j['invoiceNo']),
        vendorName: _sn(j['vendorName']),
        poNumber: _sn(j['poNumber']),
        materialCode: _sn(j['materialCode']),
        scannedHow: _s(j['scannedHow']).isEmpty ? 'camera' : _s(j['scannedHow']),
        scannedAt: _t(j['scannedAt']),
        scannedBy: _sn(j['scannedBy']),
        inStock: j['inStock'] == true,
        dispatchedAt: _t(j['dispatchedAt']),
        outGateEntryNo: _sn(j['outGateEntryNo']),
        dcNo: _sn(j['dcNo']),
        partyName: _sn(j['partyName']),
        gatedOutAt: _t(j['gatedOutAt']),
      );
}

/// "Trimmed, inner spaces gone, upper case" -- how the server stores a label.
String serialKey(String raw) => raw.replaceAll(RegExp(r'\s+'), '').toUpperCase();

class StockDispatchLine {
  const StockDispatchLine({required this.invoiceNo, this.poNumber, this.materialCode, required this.qty});
  final String invoiceNo;
  final String? poNumber;
  final String? materialCode;
  final double qty;
}

/// A dispatch taken (partly) from a count sheet.
class StockDispatch {
  const StockDispatch({
    required this.id,
    required this.gateEntryNo,
    required this.challanNo,
    this.partyName,
    this.vehicleNo,
    this.createdAt,
    this.createdBy,
    this.gatedOutAt,
    required this.lines,
  });

  final String id;
  final String gateEntryNo;
  final String challanNo;
  final String? partyName;
  final String? vehicleNo;
  final DateTime? createdAt;
  final String? createdBy;
  final DateTime? gatedOutAt;
  final List<StockDispatchLine> lines;

  factory StockDispatch.fromJson(Map<String, dynamic> j) => StockDispatch(
        id: _s(j['id']),
        gateEntryNo: _s(j['gateEntryNo']),
        challanNo: _s(j['challanNo']),
        partyName: _sn(j['partyName']),
        vehicleNo: _sn(j['vehicleNo']),
        createdAt: _t(j['createdAt']),
        createdBy: _sn(j['createdBy']),
        gatedOutAt: _t(j['gatedOutAt']),
        lines: _list(j['lines'])
            .map((l) => StockDispatchLine(
                  invoiceNo: _s(l['invoiceNo']),
                  poNumber: _sn(l['poNumber']),
                  materialCode: _sn(l['materialCode']),
                  qty: _d(l['qty']),
                ))
            .toList(),
      );
}

/// A count sheet with its stock.
class StockSheet {
  const StockSheet({
    required this.countSheetNo,
    this.vehicleNo,
    this.receivedAt,
    required this.vendors,
    required this.invoices,
    required this.received,
    required this.dispatched,
    required this.balance,
    required this.lines,
    this.dispatchCount = 0,
    this.dispatches = const [],
    this.scanned = 0,
    this.inStock = 0,
    this.short = 0,
  });

  final String countSheetNo;
  final String? vehicleNo;
  final DateTime? receivedAt;
  final List<String> vendors;
  final List<String> invoices;
  final double received;
  final double dispatched;
  final double balance;
  final List<StockLine> lines;
  final int dispatchCount;
  final List<StockDispatch> dispatches;
  final int scanned;
  final int inStock;
  final int short;

  factory StockSheet.fromJson(Map<String, dynamic> j) {
    final dispatches = _list(j['dispatches']).map(StockDispatch.fromJson).toList();
    return StockSheet(
      countSheetNo: _s(j['countSheetNo']),
      vehicleNo: _sn(j['vehicleNo']),
      receivedAt: _t(j['receivedAt']),
      vendors: j['vendors'] is List ? (j['vendors'] as List).map(_s).toList() : const [],
      invoices: j['invoices'] is List ? (j['invoices'] as List).map(_s).toList() : const [],
      received: _d(j['received']),
      dispatched: _d(j['dispatched']),
      balance: _d(j['balance']),
      lines: _list(j['lines']).map(StockLine.fromJson).toList(),
      // The list sends a count; one sheet's page sends the dispatches.
      dispatchCount: j['dispatches'] is num ? _i(j['dispatches']) : dispatches.length,
      dispatches: dispatches,
      scanned: _i(j['scanned']),
      inStock: _i(j['inStock']),
      short: _i(j['short']),
    );
  }
}

class StockTotals {
  const StockTotals({required this.received, required this.dispatched, required this.balance});
  final double received;
  final double dispatched;
  final double balance;

  factory StockTotals.fromJson(Map<String, dynamic> j) =>
      StockTotals(received: _d(j['received']), dispatched: _d(j['dispatched']), balance: _d(j['balance']));
}

class StockPage {
  const StockPage({required this.sheets, required this.page, required this.totalPages, required this.total});
  final List<StockSheet> sheets;
  final int page;
  final int totalPages;
  final int total;
}

/// What was dispatched: the Gate Out entry made for the vehicle.
class DispatchResult {
  const DispatchResult({required this.id, required this.gateEntryNo, required this.challanNo});
  final String id;
  final String gateEntryNo;
  final String challanNo;
}
