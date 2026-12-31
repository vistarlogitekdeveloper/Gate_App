import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/network/dio_provider.dart';
import '../../../../core/network/pagination_model.dart';
import '../../domain/models/warehouse_reconciliation.dart';
import '../../../reconciliation/domain/reconciliation_period_filter.dart';

const _kUnset = Object();

class WarehouseReconciliationListState {
  const WarehouseReconciliationListState({
    this.isLoading = false,
    this.error,
    this.items = const [],
    this.pagination,
    this.counts = const ReconciliationCounts(),
    this.activeFilter = ReconciliationPeriodFilter.all,
    this.search = '',
    this.statusFilter,
  });

  final bool isLoading;
  final String? error;

  /// The rows of this page, as the server chose them.
  final List<WarehouseReconciliationRecord> items;
  final PaginationModel? pagination;

  /// Of the period and the search, whatever status is chosen.
  final ReconciliationCounts counts;
  final ReconciliationPeriodFilter activeFilter;
  final String search;

  /// What `status=` takes: a status, 'open' or 'resolved'. Null: all.
  final String? statusFilter;

  WarehouseReconciliationListState copyWith({
    bool? isLoading,
    Object? error = _kUnset,
    ReconciliationPeriodFilter? activeFilter,
    String? search,
    Object? statusFilter = _kUnset,
  }) {
    return WarehouseReconciliationListState(
      isLoading: isLoading ?? this.isLoading,
      error: identical(error, _kUnset) ? this.error : error as String?,
      items: items,
      pagination: pagination,
      counts: counts,
      activeFilter: activeFilter ?? this.activeFilter,
      search: search ?? this.search,
      statusFilter: identical(statusFilter, _kUnset)
          ? this.statusFilter
          : statusFilter as String?,
    );
  }
}

class WarehouseReconciliationListController
    extends StateNotifier<WarehouseReconciliationListState> {
  WarehouseReconciliationListController(this.ref, String? status)
      : super(WarehouseReconciliationListState(statusFilter: status)) {
    refresh();
  }

  static const int pageSize = 50;

  final Ref ref;

  /// So that a slow answer cannot replace a newer one.
  int _asked = 0;

  /// The same page again.
  Future<void> reload() => refresh(page: state.pagination?.page ?? 1);

  /// The first page of what is asked for, unless [page] says another.
  Future<void> refresh({
    ReconciliationPeriodFilter? filter,
    String? search,
    Object? statusFilter = _kUnset,
    int page = 1,
  }) async {
    final asked = ++_asked;
    state = state.copyWith(
      isLoading: true,
      error: null,
      activeFilter: filter,
      search: search?.trim(),
      statusFilter: statusFilter,
    );
    final wanted = state;
    try {
      final response = await ref.read(apiClientProvider).getRaw(
        '/reconciliations',
        queryParameters: {
          'view': 'page',
          'page': page,
          'limit': pageSize,
          if (wanted.activeFilter != ReconciliationPeriodFilter.all)
            'filter': wanted.activeFilter.apiValue,
          if (wanted.search.isNotEmpty) 'q': wanted.search,
          if (wanted.statusFilter != null) 'status': wanted.statusFilter,
        },
      );
      if (asked != _asked || !mounted) return;
      if (response['success'] != true) {
        throw Exception(
          response['message']?.toString() ?? 'Failed to load reconciliations',
        );
      }

      final data = response['data'];
      final pagination = response['pagination'];
      state = WarehouseReconciliationListState(
        items: (data is List ? data : const [])
            .whereType<Map<String, dynamic>>()
            .map(WarehouseReconciliationRecord.fromJson)
            .toList(),
        pagination: pagination is Map<String, dynamic>
            ? PaginationModel.fromJson(pagination)
            : null,
        counts: ReconciliationCounts.fromResponse(response),
        activeFilter: wanted.activeFilter,
        search: wanted.search,
        statusFilter: wanted.statusFilter,
      );
    } catch (e) {
      if (asked != _asked || !mounted) return;
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }
}

/// The list of a page that starts with one status (null: all). Read afresh
/// each time the page is opened.
final reconciliationListProvider = StateNotifierProvider.autoDispose.family<
    WarehouseReconciliationListController,
    WarehouseReconciliationListState,
    String?>(WarehouseReconciliationListController.new);
