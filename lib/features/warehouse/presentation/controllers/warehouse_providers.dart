import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/auth/session_state.dart';
import '../../../../core/auth/session_controller.dart';
import '../../../../core/network/api_endpoints.dart';
import '../../../../core/network/dio_provider.dart';
import '../../../dashboard/domain/entities/manager_dashboard.dart';
import '../../data/warehouse_repository_impl.dart';
import '../../domain/models/warehouse_gate_entry.dart';
import '../../domain/models/warehouse_grn.dart';
import '../../domain/models/warehouse_reconciliation.dart';
import '../../domain/models/reconciliation_dashboard.dart';
import '../../domain/warehouse_repository.dart';
import '../../../reconciliation/domain/reconciliation_period_filter.dart';

final warehouseGateEntriesProvider =
    FutureProvider.autoDispose<List<WarehouseGateEntrySummary>>((ref) async {
  final repo = ref.read(warehouseRepositoryProvider);
  return repo.getGateEntries();
});

/// What the executive's dashboard counts, by the server over every entry.
final reconciliationCountsProvider = FutureProvider.autoDispose
    .family<ReconciliationCounts, ReconciliationPeriodFilter>((ref, period) =>
        ref.read(warehouseRepositoryProvider).getReconciliationCounts(period));

final warehouseGateEntryDetailProvider = FutureProvider.autoDispose
    .family<WarehouseGateEntryDetail, String>((ref, id) async {
  final repo = ref.read(warehouseRepositoryProvider);
  return repo.getGateEntryDetail(id);
});

class WarehouseGateEntryVerificationController
    extends StateNotifier<AsyncValue<void>> {
  WarehouseGateEntryVerificationController(this._repo)
      : super(const AsyncData(null));

  final WarehouseRepository _repo;

  Future<bool> verifyEntry(
    String id,
    WarehouseGateEntryVerificationRequest request,
  ) async {
    state = const AsyncLoading();
    try {
      await _repo.verifyGateEntry(id, request);
      state = const AsyncData(null);
      return true;
    } catch (e, st) {
      state = AsyncError(e, st);
      return false;
    }
  }
}

final warehouseGateEntryVerificationControllerProvider = StateNotifierProvider
    .autoDispose<WarehouseGateEntryVerificationController, AsyncValue<void>>(
        (ref) {
  final repo = ref.read(warehouseRepositoryProvider);
  return WarehouseGateEntryVerificationController(repo);
});


class WarehouseGateEntryManagerActionController
    extends StateNotifier<AsyncValue<void>> {
  WarehouseGateEntryManagerActionController(this._repo)
      : super(const AsyncData(null));

  final WarehouseRepository _repo;

  Future<bool> approve(String id) async {
    state = const AsyncLoading();
    try {
      await _repo.approveGateEntry(id);
      state = const AsyncData(null);
      return true;
    } catch (e, st) {
      state = AsyncError(e, st);
      return false;
    }
  }

  Future<bool> close(String id) async {
    state = const AsyncLoading();
    try {
      await _repo.closeGateEntry(id);
      state = const AsyncData(null);
      return true;
    } catch (e, st) {
      state = AsyncError(e, st);
      return false;
    }
  }
}

final warehouseGateEntryManagerActionControllerProvider =
    StateNotifierProvider.autoDispose<WarehouseGateEntryManagerActionController,
        AsyncValue<void>>((ref) {
  final repo = ref.read(warehouseRepositoryProvider);
  return WarehouseGateEntryManagerActionController(repo);
});
/// The manager's dashboard. It used to be counted here from the newest 100
/// entries and 500 reconciliations, which is not what a manager reads there.
final managerDashboardProvider =
    FutureProvider.autoDispose<ManagerDashboard>((ref) async {
  final response = await ref
      .read(apiClientProvider)
      .getRaw(ApiEndpoints.reportDashboardSummary);
  final data = response['data'];
  if (response['success'] != true || data is! Map<String, dynamic>) {
    throw Exception(
        response['message']?.toString() ?? 'Failed to load the dashboard');
  }
  return ManagerDashboard.fromJson(data);
});

/// Today's entries: how many are matched, and five that are not.
final reconciliationDashboardProvider =
    FutureProvider.autoDispose<ReconciliationDashboardData>((ref) async {
  final apiClient = ref.read(apiClientProvider);
  final response = await apiClient.getRaw(
    '/reconciliations',
    queryParameters: const {
      'view': 'page',
      'page': 1,
      'limit': 5,
      'filter': 'today',
      'status': 'pending_grn,grn_not_posted,quantity_mismatch,'
          'duplicate_grn,wrong_po_material',
    },
  );

  final success = response['success'] as bool? ?? false;
  if (!success) {
    throw Exception(
      response['message']?.toString() ??
          'Failed to load reconciliation dashboard data',
    );
  }
  return ReconciliationDashboardData.fromApiResponse(response);
});
class WarehouseReconciliationActionController
    extends StateNotifier<AsyncValue<void>> {
  WarehouseReconciliationActionController(this._repo)
      : super(const AsyncData(null));

  final WarehouseRepository _repo;

  Future<bool> approve(
    String id,
    WarehouseReconciliationActionRequest request,
  ) async {
    state = const AsyncLoading();
    try {
      await _repo.approveReconciliation(id, request);
      state = const AsyncData(null);
      return true;
    } catch (e, st) {
      state = AsyncError(e, st);
      return false;
    }
  }

  Future<bool> close(
    String id,
    WarehouseReconciliationActionRequest request,
  ) async {
    state = const AsyncLoading();
    try {
      await _repo.closeReconciliation(id, request);
      state = const AsyncData(null);
      return true;
    } catch (e, st) {
      state = AsyncError(e, st);
      return false;
    }
  }
}

final warehouseReconciliationActionControllerProvider = StateNotifierProvider
    .autoDispose<WarehouseReconciliationActionController, AsyncValue<void>>(
        (ref) {
  final repo = ref.read(warehouseRepositoryProvider);
  return WarehouseReconciliationActionController(repo);
});

final warehouseManagerUserIdProvider = Provider.autoDispose<String?>((ref) {
  final session = ref.watch(sessionControllerProvider);
  return session is Authenticated ? session.userId : null;
});

class WarehouseGrnController extends StateNotifier<AsyncValue<void>> {
  WarehouseGrnController(this._repo) : super(const AsyncData(null));

  final WarehouseRepository _repo;

  Future<bool> submitGrn(WarehouseGrnRequest request) async {
    state = const AsyncLoading();
    try {
      await _repo.createGrn(request);
      state = const AsyncData(null);
      return true;
    } catch (e, st) {
      state = AsyncError(e, st);
      return false;
    }
  }
}

final warehouseGrnControllerProvider =
    StateNotifierProvider.autoDispose<WarehouseGrnController, AsyncValue<void>>(
        (ref) {
  final repo = ref.read(warehouseRepositoryProvider);
  return WarehouseGrnController(repo);
});
