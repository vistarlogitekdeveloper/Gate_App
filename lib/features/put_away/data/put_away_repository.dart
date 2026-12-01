import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/dio_provider.dart';
import '../domain/put_away_models.dart';

final putAwayRepositoryProvider = Provider<PutAwayRepository>(
  (ref) => PutAwayRepository(ref.read(apiClientProvider)),
);

class PutAwayRepository {
  PutAwayRepository(this._api);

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

  Future<PutAwaySettings> settings() =>
      _call(() async => PutAwaySettings.fromJson(_map(await _api.getRaw('/putaway/settings'))));

  /// Admin: which QR Dispatch organisation's LX02 to suggest from ('' = same code).
  Future<PutAwaySettings> setQrdOrgCode(String code) => _call(() async =>
      PutAwaySettings.fromJson(_map(await _api.putRaw('/putaway/settings', data: {'qrdOrgCode': code.trim()}))));

  /// view: open (qty left), done, all.
  Future<PutAwayPage> list({String view = 'open', String? search, int page = 1, int limit = 20}) => _call(() async {
        final res = await _api.getRaw('/putaway/count-sheets', queryParameters: {
          'view': view,
          if (search != null && search.trim().isNotEmpty) 'q': search.trim(),
          'page': '$page',
          'limit': '$limit',
        });
        final data = res['data'];
        final p = res['pagination'];
        int intOf(String k, int f) => p is Map && p[k] is num ? (p[k] as num).toInt() : f;
        return PutAwayPage(
          sheets: data is List ? data.whereType<Map<String, dynamic>>().map(PutAwaySheet.fromJson).toList() : const [],
          page: intOf('page', page),
          totalPages: intOf('totalPages', 1),
          total: intOf('total', 0),
        );
      });

  Future<PutAwaySheetDetail> sheet(String countSheetNo) => _call(() async => PutAwaySheetDetail.fromJson(
      _map(await _api.getRaw('/putaway/count-sheets/${Uri.encodeComponent(countSheetNo)}'))));

  Future<PutAwaySuggestions> suggestions(String materialCode) => _call(() async => PutAwaySuggestions.fromJson(
      _map(await _api.getRaw('/putaway/suggestions', queryParameters: {'materialCode': materialCode}))));

  /// Saves the locations; returns the new rows' ids and the sheet after.
  Future<(List<String>, PutAwaySheetDetail)> save(PutAwayLine line, List<PlaceInput> places) => _call(() async {
        final data = _map(await _api.postRaw('/putaway/lines', data: {
          'entryId': line.entryId,
          'poNumber': line.poNumber ?? '',
          'materialCode': line.materialCode ?? '',
          'places': places.map((p) => p.toJson()).toList(),
        }));
        final ids = (data['ids'] as List? ?? const []).map((e) => e.toString()).toList();
        final sheet = data['sheet'] is Map<String, dynamic>
            ? PutAwaySheetDetail.fromJson(data['sheet'] as Map<String, dynamic>)
            : await this.sheet(line.countSheetNo);
        return (ids, sheet);
      });

  /// Take back a wrong location (not once QR Dispatch used its sticker).
  Future<PutAwaySheetDetail> remove(String id) => _call(() async =>
      PutAwaySheetDetail.fromJson(_map(await _api.deleteRaw('/putaway/lines/${Uri.encodeComponent(id)}'))));

  /// The stickers as a PDF: thermal 100 x 50 mm, one per page, or an A4 sheet of 10.
  Future<Uint8List> labelsPdf(List<String> ids, {bool a4 = false}) => _call(() async => Uint8List.fromList(
      await _api.postBytes('/putaway/labels/pdf', data: {'ids': ids, 'format': a4 ? 'a4' : 'thermal'})));
}
