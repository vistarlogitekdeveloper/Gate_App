// Supervisor (server migration 292): dock in / out per count sheet, and
// Accept or Hold each invoice of it.

DateTime? _date(dynamic v) => v == null ? null : DateTime.tryParse(v.toString())?.toLocal();
double? _num(dynamic v) => v == null ? null : (v is num ? v.toDouble() : double.tryParse(v.toString()));
int _int(dynamic v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}') ?? 0;
String? _str(dynamic v) {
  final s = v?.toString().trim() ?? '';
  return s.isEmpty ? null : s;
}

/// A count sheet in the supervisor's list.
class SupervisorSheet {
  const SupervisorSheet({
    required this.countSheetNo,
    this.vehicleNo,
    this.vendors,
    required this.invoices,
    required this.accepted,
    required this.onHold,
    required this.pending,
    this.gateInAt,
    this.gateOutAt,
    this.dockNo,
    this.dockInAt,
    this.dockOutAt,
    this.dockInBy,
    this.dockOutBy,
    this.lines = const [],
  });

  final String countSheetNo;
  final String? vehicleNo;
  final String? vendors;
  final int invoices;
  final int accepted;
  final int onHold;
  final int pending;
  final DateTime? gateInAt;
  final DateTime? gateOutAt;
  final String? dockNo;
  final DateTime? dockInAt;
  final DateTime? dockOutAt;
  final String? dockInBy;
  final String? dockOutBy;

  /// Detail only: every invoice with its items.
  final List<SupervisorInvoice> lines;

  bool get gone => gateOutAt != null;
  bool get canDockIn => dockInAt == null && !gone;
  bool get canDockOut => dockInAt != null && dockOutAt == null;
  bool get allAccepted => invoices > 0 && accepted == invoices;

  factory SupervisorSheet.fromJson(Map<String, dynamic> j) => SupervisorSheet(
        countSheetNo: j['countSheetNo']?.toString() ?? '',
        vehicleNo: _str(j['vehicleNo']),
        vendors: _str(j['vendors']),
        invoices: j['invoices'] is List ? (j['invoices'] as List).length : _int(j['invoices']),
        accepted: _int(j['accepted']),
        onHold: _int(j['onHold']),
        pending: _int(j['pending']),
        gateInAt: _date(j['gateInAt']),
        gateOutAt: _date(j['gateOutAt']),
        dockNo: _str(j['dockNo']),
        dockInAt: _date(j['dockInAt']),
        dockOutAt: _date(j['dockOutAt']),
        dockInBy: _str(j['dockInBy']),
        dockOutBy: _str(j['dockOutBy']),
        lines: j['invoices'] is List
            ? (j['invoices'] as List).whereType<Map<String, dynamic>>().map(SupervisorInvoice.fromJson).toList()
            : const [],
      );
}

enum InvoiceCheck { pending, accepted, onHold }

InvoiceCheck invoiceCheckOf(String? s) => switch (s) {
      'accepted' => InvoiceCheck.accepted,
      'on_hold' => InvoiceCheck.onHold,
      _ => InvoiceCheck.pending,
    };

class SupervisorInvoice {
  const SupervisorInvoice({
    required this.entryId,
    required this.gateEntryNo,
    this.invoiceNo,
    this.invoiceDate,
    this.vendorCode,
    this.vendorName,
    this.lrNumber,
    this.transporterName,
    required this.status,
    this.remark,
    this.checkedAt,
    this.checkedBy,
    required this.putAway,
    required this.items,
  });

  final String entryId;
  final String gateEntryNo;
  final String? invoiceNo;
  final String? invoiceDate;
  final String? vendorCode;
  final String? vendorName;
  final String? lrNumber;
  final String? transporterName;
  final InvoiceCheck status;
  final String? remark;
  final DateTime? checkedAt;
  final String? checkedBy;
  final double putAway;
  final List<SupervisorItem> items;

  double get totalQty => items.fold(0, (s, i) => s + (i.qty ?? 0));

  factory SupervisorInvoice.fromJson(Map<String, dynamic> j) => SupervisorInvoice(
        entryId: j['entryId']?.toString() ?? '',
        gateEntryNo: j['gateEntryNo']?.toString() ?? '',
        invoiceNo: _str(j['invoiceNo']),
        invoiceDate: _str(j['invoiceDate']),
        vendorCode: _str(j['vendorCode']),
        vendorName: _str(j['vendorName']),
        lrNumber: _str(j['lrNumber']),
        transporterName: _str(j['transporterName']),
        status: invoiceCheckOf(j['status']?.toString()),
        remark: _str(j['remark']),
        checkedAt: _date(j['checkedAt']),
        checkedBy: _str(j['checkedBy']),
        putAway: _num(j['putAway']) ?? 0,
        items: (j['items'] as List? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(SupervisorItem.fromJson)
            .toList(),
      );
}

class SupervisorItem {
  const SupervisorItem({this.lineNo, this.poNumber, this.materialCode, this.description, this.qty, this.uom});
  final int? lineNo;
  final String? poNumber;
  final String? materialCode;
  final String? description;
  final double? qty;
  final String? uom;

  factory SupervisorItem.fromJson(Map<String, dynamic> j) => SupervisorItem(
        lineNo: j['lineNo'] is num ? (j['lineNo'] as num).toInt() : null,
        poNumber: _str(j['poNumber']),
        materialCode: _str(j['materialCode']),
        description: _str(j['description']),
        qty: _num(j['qty']),
        uom: _str(j['uom']),
      );
}

class SupervisorPage {
  const SupervisorPage({required this.sheets, required this.page, required this.totalPages, required this.total});
  final List<SupervisorSheet> sheets;
  final int page;
  final int totalPages;
  final int total;
}
