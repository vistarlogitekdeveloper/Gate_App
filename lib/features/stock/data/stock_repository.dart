import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/auth/session_controller.dart';
import '../../../core/auth/session_state.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/dio_provider.dart';
import '../domain/stock_models.dart';
import '../domain/stock_report.dart';

final stockRepositoryProvider = Provider<StockRepository>(
  (ref) => StockRepository(ref.read(apiClientProvider)),
);

/// Is stock & dispatch on for this organisation, and what may this user do.
/// Null when signed out or the server cannot say (menus then stay hidden).
final stockSettingsProvider = FutureProvider<StockSettings?>((ref) async {
  final session = ref.watch(sessionControllerProvider);
  if (session is! Authenticated) return null;
  try {
    return await ref.read(stockRepositoryProvider).settings();
  } catch (_) {
    return null;
  }
});

/// One line of a dispatch: how much from which invoice line.
class DispatchLineInput {
  const DispatchLineInput({required this.line, required this.qty, this.serials = const []});
  final StockLine line;
  final double qty;

  /// Barcode tracking: the labels scanned out (qty = how many).
  final List<String> serials;

  Map<String, dynamic> toJson() => {
        'entryId': line.entryId,
        'poNumber': line.poNumber ?? '',
        'materialCode': line.materialCode ?? '',
        'qty': qty,
        if (serials.isNotEmpty) 'serials': serials,
      };
}

/// After a scan in: the line's progress.
class ScanInResult {
  const ScanInResult({required this.serial, required this.scanned, required this.pieces, required this.short});
  final String serial;
  final int scanned;
  final int pieces;
  final int short;
}

class StockRepository {
  StockRepository(this._api);

  final ApiClient _api;

  Future<T> _call<T>(Future<T> Function() fn) async {
    try {
      return await fn();
    } catch (e) {
      throw Exception(e.toString().replaceFirst('Exception: ', ''));
    }
  }

  static Map<String, dynamic> _map(Map<String, dynamic> res) {
    final data = res['data'];
    if (data is Map<String, dynamic>) return data;
    throw Exception('Unexpected response from the server.');
  }

  Future<StockSettings> settings() =>
      _call(() async => StockSettings.fromJson(_map(await _api.getRaw('/stock/settings'))));

  Future<void> setEnabled(bool enabled) =>
      _call(() async => _api.putRaw('/stock/settings', data: {'enabled': enabled}));

  /// Admin: track each piece by its barcode (scan in / scan out).
  Future<void> setTrackSerials(bool on) =>
      _call(() async => _api.putRaw('/stock/settings', data: {'trackSerials': on}));

  /// Scan one piece's label into an invoice line.
  Future<ScanInResult> scanIn(StockLine line, String serial, {bool typed = false}) => _call(() async {
        final data = _map(await _api.postRaw('/stock/serials', data: {
          'entryId': line.entryId,
          'poNumber': line.poNumber ?? '',
          'materialCode': line.materialCode ?? '',
          'serial': serial,
          'how': typed ? 'typed' : 'camera',
        }));
        final s = data['serial'] is Map ? data['serial'] as Map : const {};
        final l = data['line'] is Map ? data['line'] as Map : const {};
        int n(Object? v) => v is num ? v.toInt() : 0;
        return ScanInResult(
          serial: (s['serial'] ?? serial).toString(),
          scanned: n(l['scanned']),
          pieces: l['received'] is num ? (l['received'] as num).floor() : line.pieces,
          short: n(l['short']),
        );
      });

  /// Take back a wrong scan (only while the piece is in stock).
  Future<void> removeScan(String id) =>
      _call(() async => _api.deleteRaw('/stock/serials/${Uri.encodeComponent(id)}'));

  /// Labels scanned in on one invoice line, newest first.
  Future<List<StockSerial>> serials(StockLine line) => _call(() async {
        final res = await _api.getRaw('/stock/serials', queryParameters: {
          'entryId': line.entryId,
          'poNumber': line.poNumber ?? '',
          'materialCode': line.materialCode ?? '',
        });
        final data = res['data'];
        return data is List ? data.whereType<Map<String, dynamic>>().map(StockSerial.fromJson).toList() : <StockSerial>[];
      });

  /// Every time this label came in, newest first (empty: never scanned in).
  Future<List<StockSerial>> lookup(String serial) => _call(() async {
        final data = _map(await _api.getRaw('/stock/serials/lookup', queryParameters: {'serial': serial}));
        final h = data['history'];
        return h is List ? h.whereType<Map<String, dynamic>>().map(StockSerial.fromJson).toList() : <StockSerial>[];
      });

  /// open: count sheets with a balance left; otherwise all.
  Future<StockPage> list({bool open = true, String? search, int page = 1, int limit = 20}) => _call(() async {
        final res = await _api.getRaw('/stock', queryParameters: {
          'view': open ? 'open' : 'all',
          if (search != null && search.trim().isNotEmpty) 'q': search.trim(),
          'page': '$page',
          'limit': '$limit',
        });
        final data = res['data'];
        final sheets = data is List
            ? data.whereType<Map<String, dynamic>>().map(StockSheet.fromJson).toList()
            : <StockSheet>[];
        final p = res['pagination'];
        int intOf(String k, int f) => p is Map && p[k] is num ? (p[k] as num).toInt() : f;
        return StockPage(
          sheets: sheets,
          page: intOf('page', page),
          totalPages: intOf('totalPages', sheets.isEmpty ? 0 : 1),
          total: intOf('total', sheets.length),
        );
      });

  /// Received / dispatched / balance of these count sheets (missing = no items).
  Future<Map<String, StockTotals>> summary(List<String> countSheetNos) => _call(() async {
        if (countSheetNos.isEmpty) return const {};
        final res = await _api.getRaw('/stock/summary', queryParameters: {'sheets': countSheetNos.join(',')});
        final data = res['data'];
        if (data is! Map) return const {};
        return {
          for (final e in data.entries)
            if (e.value is Map<String, dynamic>) e.key.toString(): StockTotals.fromJson(e.value as Map<String, dynamic>),
        };
      });

  /// A stock report: inward / outward between [from] and [to], or the
  /// balance as of [asOf] (now when null; [openOnly]: lines with stock left).
  Future<StockReportResult> report(
    StockReportKind kind, {
    DateTime? from,
    DateTime? to,
    DateTime? asOf,
    String? search,
    bool openOnly = false,
  }) =>
      _call(() async {
        final res = await _api.getRaw('/stock/reports/${kind.apiKind}', queryParameters: {
          if (from != null) 'from': from.toUtc().toIso8601String(),
          if (to != null) 'to': to.toUtc().toIso8601String(),
          if (asOf != null) 'asOf': asOf.toUtc().toIso8601String(),
          if (search != null && search.trim().isNotEmpty) 'q': search.trim(),
          if (openOnly) 'open': '1',
        });
        final data = _map(res);
        final rows = data['rows'] is List
            ? (data['rows'] as List).whereType<Map<String, dynamic>>().toList()
            : <Map<String, dynamic>>[];
        return StockReportResult(
          rows: rows,
          truncated: data['truncated'] == true,
          maxRows: data['maxRows'] is num ? (data['maxRows'] as num).toInt() : rows.length,
          asOf: DateTime.tryParse((data['asOf'] ?? '').toString())?.toLocal(),
        );
      });

  Future<StockSheet> countSheet(String countSheetNo) => _call(() async =>
      StockSheet.fromJson(_map(await _api.getRaw('/stock/count-sheets/${Uri.encodeComponent(countSheetNo)}'))));

  Future<DispatchResult> dispatch({
    required String challanNo,
    required String partyName,
    String? partyCode,
    required String vehicleNo,
    String? transporterName,
    String? driverContactNo,
    DateTime? documentDate,
    String? remarks,
    required List<DispatchLineInput> lines,
  }) =>
      _call(() async {
        final d = documentDate;
        final res = await _api.postRaw('/stock/dispatches', data: {
          'challanNo': challanNo,
          'partyName': partyName,
          if (partyCode != null && partyCode.isNotEmpty) 'partyCode': partyCode,
          'vehicleNo': vehicleNo,
          if (transporterName != null && transporterName.isNotEmpty) 'transporterName': transporterName,
          if (driverContactNo != null && driverContactNo.isNotEmpty) 'driverContactNo': driverContactNo,
          if (d != null)
            'documentDate': '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}',
          if (remarks != null && remarks.isNotEmpty) 'remarks': remarks,
          'lines': lines.map((l) => l.toJson()).toList(),
        });
        final data = _map(res);
        return DispatchResult(
          id: (data['id'] ?? '').toString(),
          gateEntryNo: (data['gateEntryNo'] ?? '').toString(),
          challanNo: (data['challanNo'] ?? '').toString(),
        );
      });
}
