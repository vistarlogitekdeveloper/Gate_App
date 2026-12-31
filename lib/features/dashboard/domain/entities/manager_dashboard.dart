/// The manager's dashboard, counted by the server over every entry of the
/// company. Null: the server did not say.
class ManagerDashboard {
  ManagerDashboard.fromJson(Map<String, dynamic> json)
      : entriesToday = _int(json['totalGateEntriesToday']),
        entriesThisMonth = _int(json['totalGateEntriesMonth']),
        notGatedOut = _int(json['notGatedOut']),
        gatedOutToday = _int(json['gatedOutToday']),
        grnsThisMonth = _int(json['totalGrnPosted']),
        lastGrnUpload = DateTime.tryParse('${json['lastGrnUpload']}'),
        pendingGrn = _int(json['pendingGrnCount']),
        pending0To1 = _int(json['pendingGrnAging0To1']),
        pending2To3 = _int(json['pendingGrnAging2To3']),
        pendingMoreThan3 = _int(json['pendingGrnAgingMoreThan3']),
        grnNotPosted = _int(json['grnNotPostedCases']),
        quantityMismatch = _int(json['quantityMismatchCases']),
        duplicateGrn = _int(json['duplicateGrnCases']),
        poMaterialMismatch = _int(json['poMaterialMismatchCases']),
        openExceptions = _int(json['openExceptions']),
        resolvedToday = _int(json['resolvedToday']),
        gateTat = (json['gateTat'] as num?)?.toDouble() ?? 0,
        dockTat = (json['dockTat'] as num?)?.toDouble() ?? 0;

  final int? entriesToday;
  final int? entriesThisMonth;
  final int? notGatedOut;
  final int? gatedOutToday;
  final int? grnsThisMonth;
  final DateTime? lastGrnUpload;

  final int? pendingGrn;
  final int? pending0To1;
  final int? pending2To3;
  final int? pendingMoreThan3;

  final int? grnNotPosted;
  final int? quantityMismatch;
  final int? duplicateGrn;
  final int? poMaterialMismatch;
  final int? openExceptions;
  final int? resolvedToday;

  /// Average minutes, gate in to gate out and dock in to dock out, of the
  /// last 30 days. 0: none measured.
  final double gateTat;
  final double dockTat;

  static int? _int(dynamic value) => value is num ? value.toInt() : null;
}
