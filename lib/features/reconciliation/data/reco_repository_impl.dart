import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/dio_provider.dart';
import '../domain/entities/reconciliation_item.dart';
import '../domain/reconciliation_period_filter.dart';
import '../domain/reco_repository.dart';

final recoRepositoryProvider = Provider<RecoRepository>((ref) {
  return RecoRepositoryImpl(apiClient: ref.read(apiClientProvider));
});

class RecoRepositoryImpl implements RecoRepository {
  final ApiClient _apiClient;

  RecoRepositoryImpl({required ApiClient apiClient}) : _apiClient = apiClient;

  // Hard client-side cap so a misbehaving server or huge backlog can never
  // pull the entire history of reconciliations into the app.
  static const int _maxRecords = 500;

  @override
  Future<List<ReconciliationItem>> getReconciliations({
    DateTime? dateFrom,
    DateTime? dateTo,
    ReconciliationPeriodFilter? filter,
  }) async {
    final query = <String, dynamic>{'limit': _maxRecords};
    final hasExplicitRange = dateFrom != null || dateTo != null;
    if (dateFrom != null) {
      query['dateFrom'] = dateFrom.toIso8601String();
    }
    if (dateTo != null) {
      query['dateTo'] = dateTo.toIso8601String();
    }
    if (!hasExplicitRange &&
        filter != null &&
        filter != ReconciliationPeriodFilter.all) {
      query['filter'] = filter.apiValue;
    }

    final response = await _apiClient.getRaw(
      '/reconciliations',
      queryParameters: query,
    );

    final success = response['success'] as bool? ?? false;
    if (!success) {
      return const [];
    }

    final data = response['data'];
    final list = data is List ? data : (response['items'] as List? ?? []);
    return list
        .map((e) => ReconciliationItem.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<void> resolveException(String id, String resolutionNotes) async {
    final response = await _apiClient.postRaw(
      '/reconciliation/exceptions/$id/resolve',
      data: {'resolutionNotes': resolutionNotes},
    );

    final success = response['success'] as bool? ?? false;
    if (!success) {
      final message = response['message']?.toString() ?? 'Resolve failed';
      final error = response['error'];
      if (error is Map<String, dynamic> && error['message'] != null) {
        throw Exception(error['message'].toString());
      }
      throw Exception(message);
    }
  }

  void clearForTest() {}
}
