import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/dio_provider.dart';
import '../domain/supervisor_models.dart';

final supervisorRepositoryProvider = Provider<SupervisorRepository>(
  (ref) => SupervisorRepository(ref.read(apiClientProvider)),
);

class SupervisorRepository {
  SupervisorRepository(this._api);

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

  static String _no(String countSheetNo) => Uri.encodeComponent(countSheetNo);

  /// open: something left to do (invoices to check, or docked in and not out).
  Future<SupervisorPage> list({bool open = true, String? search, int page = 1, int limit = 20}) => _call(() async {
        final res = await _api.getRaw('/supervisor/count-sheets', queryParameters: {
          'view': open ? 'open' : 'all',
          if (search != null && search.trim().isNotEmpty) 'q': search.trim(),
          'page': '$page',
          'limit': '$limit',
        });
        final data = res['data'];
        final p = res['pagination'];
        int intOf(String k, int f) => p is Map && p[k] is num ? (p[k] as num).toInt() : f;
        return SupervisorPage(
          sheets: data is List
              ? data.whereType<Map<String, dynamic>>().map(SupervisorSheet.fromJson).toList()
              : const [],
          page: intOf('page', page),
          totalPages: intOf('totalPages', 1),
          total: intOf('total', 0),
        );
      });

  Future<SupervisorSheet> sheet(String countSheetNo) => _call(() async =>
      SupervisorSheet.fromJson(_map(await _api.getRaw('/supervisor/count-sheets/${_no(countSheetNo)}'))));

  Future<SupervisorSheet> dockIn(String countSheetNo, {String? dockNo}) => _call(() async =>
      SupervisorSheet.fromJson(_map(await _api.postRaw('/supervisor/count-sheets/${_no(countSheetNo)}/dock-in',
          data: {if (dockNo != null && dockNo.trim().isNotEmpty) 'dockNo': dockNo.trim()}))));

  Future<SupervisorSheet> dockOut(String countSheetNo) => _call(() async => SupervisorSheet.fromJson(
      _map(await _api.postRaw('/supervisor/count-sheets/${_no(countSheetNo)}/dock-out', data: const {}))));

  /// accept: true = Accept; false = Hold (needs a reason).
  Future<SupervisorSheet> check(String entryId, {required bool accept, String? remark}) => _call(() async =>
      SupervisorSheet.fromJson(_map(await _api.postRaw('/supervisor/invoices/${Uri.encodeComponent(entryId)}/check',
          data: {'action': accept ? 'accept' : 'hold', if (remark != null && remark.trim().isNotEmpty) 'remark': remark.trim()}))));
}
