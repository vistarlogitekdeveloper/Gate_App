// Where each item of a count sheet went (server: GET
// /putaway/count-sheets/:no/locations). Once put away: the actual locations
// with their qty, who and when. Until then: the bins that hold the material
// in the latest LX02 (with the stock in them) as suggestions.

String _s(Object? v) => v?.toString() ?? '';
double _d(Object? v) => v is num ? v.toDouble() : double.tryParse(_s(v)) ?? 0;
DateTime? _t(Object? v) => v == null ? null : DateTime.tryParse(v.toString())?.toLocal();
List<Map<String, dynamic>> _list(Object? v) => v is List ? v.whereType<Map<String, dynamic>>().toList() : const [];

/// The key an item line is matched by: invoice entry + PO + material, upper case.
String countSheetLineKey(String entryId, String? poNumber, String? materialCode) =>
    '$entryId|${(poNumber ?? '').trim().toUpperCase()}|${(materialCode ?? '').trim().toUpperCase()}';

class CountSheetPlace {
  const CountSheetPlace({required this.location, required this.qty, this.by, this.at});
  final String location;
  final double qty;
  final String? by;
  final DateTime? at;
}

class CountSheetSuggestion {
  const CountSheetSuggestion({required this.location, required this.stock, this.storageType});
  final String location;

  /// Stock in that bin now (LX02, available).
  final double stock;
  final String? storageType;
}

class CountSheetLineLocations {
  const CountSheetLineLocations({
    required this.check,
    required this.qty,
    required this.putAway,
    required this.places,
    required this.suggestions,
  });

  /// The supervisor's word: accepted, on_hold or pending.
  final String check;
  final double qty;
  final double putAway;
  final List<CountSheetPlace> places;
  final List<CountSheetSuggestion> suggestions;

  bool get isPutAway => places.isNotEmpty;
  bool get fullyPutAway => places.isNotEmpty && putAway >= qty;
}

class CountSheetLocations {
  const CountSheetLocations({this.lx02At, this.putAwayBy = const [], this.putAwayAt, this.lines = const {}});

  final DateTime? lx02At;
  final List<String> putAwayBy;
  final DateTime? putAwayAt;

  /// By [countSheetLineKey].
  final Map<String, CountSheetLineLocations> lines;

  CountSheetLineLocations? lineFor(String entryId, String? poNumber, String? materialCode) =>
      lines[countSheetLineKey(entryId, poNumber, materialCode)];

  factory CountSheetLocations.fromJson(Map<String, dynamic> j) {
    final lx = j['lx02'] is Map ? j['lx02'] as Map : const {};
    return CountSheetLocations(
      lx02At: _t(lx['takenAt']),
      putAwayBy: (j['putAwayBy'] is List ? j['putAwayBy'] as List : const []).map(_s).where((s) => s.isNotEmpty).toList(),
      putAwayAt: _t(j['putAwayAt']),
      lines: {
        for (final l in _list(j['lines']))
          countSheetLineKey(_s(l['entryId']), l['poNumber']?.toString(), l['materialCode']?.toString()): CountSheetLineLocations(
            check: _s(l['check']).isEmpty ? 'pending' : _s(l['check']),
            qty: _d(l['qty']),
            putAway: _d(l['putAway']),
            places: _list(l['places'])
                .map((p) => CountSheetPlace(location: _s(p['location']), qty: _d(p['qty']), by: p['by']?.toString(), at: _t(p['at'])))
                .toList(),
            suggestions: _list(l['suggestions'])
                .map((s) => CountSheetSuggestion(location: _s(s['location']), stock: _d(s['available']), storageType: s['storageType']?.toString()))
                .toList(),
          ),
      },
    );
  }
}
