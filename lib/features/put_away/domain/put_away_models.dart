// Put away (server migration 292): the accepted invoice lines, where their qty
// went (one row per location = one sticker), and locations suggested from the
// latest LX02 uploaded in QR Dispatch.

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

List<Map<String, dynamic>> _list(Object? v) => v is List ? v.whereType<Map<String, dynamic>>().toList() : const [];

class PutAwaySettings {
  const PutAwaySettings({
    required this.qrdOrgCode,
    required this.qrdOrgFound,
    this.qrdOrgName,
    this.lx02At,
    this.lx02File,
    required this.canManage,
    required this.canPutAway,
  });
  final String qrdOrgCode;
  final bool qrdOrgFound;
  final String? qrdOrgName;
  final DateTime? lx02At;
  final String? lx02File;
  final bool canManage;
  final bool canPutAway;

  factory PutAwaySettings.fromJson(Map<String, dynamic> j) {
    final lx = j['lx02'] is Map ? j['lx02'] as Map : const {};
    return PutAwaySettings(
      qrdOrgCode: _s(j['qrdOrgCode']),
      qrdOrgFound: j['qrdOrgFound'] == true,
      qrdOrgName: _sn(j['qrdOrgName']),
      lx02At: _t(lx['takenAt']),
      lx02File: _sn(lx['filename']),
      canManage: j['canManage'] == true,
      canPutAway: j['canPutAway'] == true,
    );
  }
}

/// A count sheet in the put-away list.
class PutAwaySheet {
  const PutAwaySheet({
    required this.countSheetNo,
    this.vehicleNo,
    this.vendors,
    this.invoices,
    required this.acceptedInvoices,
    required this.notAccepted,
    required this.qty,
    required this.putAway,
    required this.balance,
    this.acceptedAt,
  });
  final String countSheetNo;
  final String? vehicleNo;
  final String? vendors;
  final String? invoices;
  final int acceptedInvoices;
  final int notAccepted;
  final double qty;
  final double putAway;
  final double balance;
  final DateTime? acceptedAt;

  factory PutAwaySheet.fromJson(Map<String, dynamic> j) => PutAwaySheet(
        countSheetNo: _s(j['countSheetNo']),
        vehicleNo: _sn(j['vehicleNo']),
        vendors: _sn(j['vendors']),
        invoices: _sn(j['invoices']),
        acceptedInvoices: _i(j['acceptedInvoices']),
        notAccepted: _i(j['notAccepted']),
        qty: _d(j['qty']),
        putAway: _d(j['putAway']),
        balance: _d(j['balance']),
        acceptedAt: _t(j['acceptedAt']),
      );
}

class PutAwayPage {
  const PutAwayPage({required this.sheets, required this.page, required this.totalPages, required this.total});
  final List<PutAwaySheet> sheets;
  final int page;
  final int totalPages;
  final int total;
}

/// One location of one line, with its sticker.
class PutAwayPlace {
  const PutAwayPlace({
    required this.id,
    required this.location,
    required this.qty,
    required this.token,
    required this.shortCode,
    required this.printCount,
    this.usedAt,
    this.usedRef,
    this.createdBy,
    this.createdAt,
    required this.seq,
    required this.of,
  });
  final String id;
  final String location;
  final double qty;
  final String token;
  final String shortCode;
  final int printCount;
  final DateTime? usedAt;
  final String? usedRef;
  final String? createdBy;
  final DateTime? createdAt;
  final int seq;
  final int of;

  bool get used => usedAt != null;

  factory PutAwayPlace.fromJson(Map<String, dynamic> j) => PutAwayPlace(
        id: _s(j['id']),
        location: _s(j['location']),
        qty: _d(j['qty']),
        token: _s(j['token']),
        shortCode: _s(j['shortCode']),
        printCount: _i(j['printCount']),
        usedAt: _t(j['usedAt']),
        usedRef: _sn(j['usedRef']),
        createdBy: _sn(j['createdBy']),
        createdAt: _t(j['createdAt']),
        seq: _i(j['seq']),
        of: _i(j['of']),
      );
}

/// An accepted invoice line: its qty, what is put away and where.
class PutAwayLine {
  const PutAwayLine({
    required this.entryId,
    required this.countSheetNo,
    this.invoiceNo,
    this.vendorName,
    this.poNumber,
    this.materialCode,
    this.description,
    this.uom,
    required this.qty,
    required this.putAway,
    required this.balance,
    required this.locations,
  });
  final String entryId;
  final String countSheetNo;
  final String? invoiceNo;
  final String? vendorName;
  final String? poNumber;
  final String? materialCode;
  final String? description;
  final String? uom;
  final double qty;
  final double putAway;
  final double balance;
  final List<PutAwayPlace> locations;

  String get title => materialCode ?? description ?? 'Item';
  bool get done => balance <= 0;

  factory PutAwayLine.fromJson(Map<String, dynamic> j) => PutAwayLine(
        entryId: _s(j['entryId']),
        countSheetNo: _s(j['countSheetNo']),
        invoiceNo: _sn(j['invoiceNo']),
        vendorName: _sn(j['vendorName']),
        poNumber: _sn(j['poNumber']),
        materialCode: _sn(j['materialCode']),
        description: _sn(j['description']),
        uom: _sn(j['uom']),
        qty: _d(j['qty']),
        putAway: _d(j['putAway']),
        balance: _d(j['balance']),
        locations: _list(j['locations']).map(PutAwayPlace.fromJson).toList(),
      );
}

class PutAwaySheetDetail {
  const PutAwaySheetDetail({
    required this.countSheetNo,
    required this.invoices,
    required this.onHold,
    required this.pending,
    required this.qty,
    required this.putAway,
    required this.balance,
    required this.lines,
  });
  final String countSheetNo;
  final int invoices;
  final int onHold;
  final int pending;
  final double qty;
  final double putAway;
  final double balance;
  final List<PutAwayLine> lines;

  factory PutAwaySheetDetail.fromJson(Map<String, dynamic> j) => PutAwaySheetDetail(
        countSheetNo: _s(j['countSheetNo']),
        invoices: _i(j['invoices']),
        onHold: _i(j['onHold']),
        pending: _i(j['pending']),
        qty: _d(j['qty']),
        putAway: _d(j['putAway']),
        balance: _d(j['balance']),
        lines: _list(j['lines']).map(PutAwayLine.fromJson).toList(),
      );
}

/// A bin holding the material in the latest LX02.
class SuggestedLocation {
  const SuggestedLocation({
    required this.location,
    this.storageType,
    required this.qty,
    required this.available,
    required this.usable,
  });
  final String location;
  final String? storageType;
  final double qty;
  final double available;
  final bool usable;

  factory SuggestedLocation.fromJson(Map<String, dynamic> j) => SuggestedLocation(
        location: _s(j['location']),
        storageType: _sn(j['storageType']),
        qty: _d(j['qty']),
        available: _d(j['available']),
        usable: j['usable'] == true,
      );
}

class PutAwaySuggestions {
  const PutAwaySuggestions({this.lx02At, this.lx02File, required this.locations, required this.recent, this.note});
  final DateTime? lx02At;
  final String? lx02File;
  final List<SuggestedLocation> locations;

  /// Where put away placed it since that LX02: (location, qty).
  final List<(String, double)> recent;
  final String? note;

  factory PutAwaySuggestions.fromJson(Map<String, dynamic> j) {
    final lx = j['lx02'] is Map ? j['lx02'] as Map : const {};
    return PutAwaySuggestions(
      lx02At: _t(lx['takenAt']),
      lx02File: _sn(lx['filename']),
      locations: _list(j['locations']).map(SuggestedLocation.fromJson).toList(),
      recent: _list(j['recent']).map((r) => (_s(r['location']), _d(r['qty']))).toList(),
      note: _sn(j['note']),
    );
  }
}

/// A location typed or picked on the put-away screen, before it is saved.
class PlaceInput {
  PlaceInput({this.location = '', this.qty, this.suggested = false});
  String location;
  double? qty;
  bool suggested;

  Map<String, dynamic> toJson() => {'location': location.trim().toUpperCase(), 'qty': qty, 'suggested': suggested};
}

/// What is wrong with these rows for a line with [balance] left, or null.
String? checkPlaces(List<PlaceInput> rows, double balance) {
  if (rows.isEmpty) return 'Add at least one location.';
  final seen = <String>{};
  var total = 0.0;
  for (final r in rows) {
    final loc = r.location.trim().toUpperCase();
    if (loc.isEmpty) return 'Every row needs a location.';
    if (!seen.add(loc)) return 'Location $loc is listed twice.';
    final q = r.qty;
    if (q == null || q <= 0) return 'Qty for $loc must be more than 0.';
    total += q;
  }
  if (total > balance + 1e-9) return 'These add up to ${_fmt(total)}; only ${_fmt(balance)} is left.';
  return null;
}

String _fmt(double q) => q == q.roundToDouble() ? q.toStringAsFixed(0) : q.toString();
