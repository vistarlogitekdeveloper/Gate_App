import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gate_reco_app/core/network/api_client.dart';
import 'package:gate_reco_app/core/network/dio_provider.dart';
import 'package:gate_reco_app/features/gate_entry/domain/models/gate_entry_query.dart';
import 'package:gate_reco_app/features/gate_entry/presentation/controllers/gate_entry_controller.dart';
import 'package:gate_reco_app/features/reports/data/reports_repository_impl.dart';
import 'package:gate_reco_app/features/reports/domain/models/report_models.dart';
import 'package:gate_reco_app/features/warehouse/data/warehouse_repository_impl.dart';

/// The server: counts only when they are asked for, as the real one.
class _Api implements ApiClient {
  final asked = <Map<String, dynamic>>[];
  int total = 40;

  @override
  Future<Map<String, dynamic>> getRaw(String path, {Map<String, dynamic>? queryParameters, dynamic cancelToken}) async {
    final query = queryParameters ?? const <String, dynamic>{};
    asked.add(query);
    return {
      'success': true,
      'message': '',
      'data': <dynamic>[],
      'pagination': {'page': query['page'] ?? 1, 'limit': 20, 'total': 40, 'totalPages': 2, 'hasNext': false, 'hasPrev': false},
      if (query['includeSummary'] != '0') 'summary': {'total': total},
    };
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  late _Api api;
  late ProviderContainer container;
  setUp(() {
    api = _Api();
    container = ProviderContainer(overrides: [apiClientProvider.overrideWithValue(api)]);
    addTearDown(container.dispose);
  });
  GateEntryController list() => container.read(gateEntryControllerProvider.notifier);
  int shown() => container.read(gateEntryControllerProvider).summary.total;
  bool counted(Map<String, dynamic> q) => q['includeSummary'] != '0';

  test('turning the page does not count everything again, and keeps the counts', () async {
    await list().fetchEntries(page: 1);
    expect(counted(api.asked.last), true);
    expect(shown(), 40);
    await list().fetchEntries(page: 2);
    expect(counted(api.asked.last), false);
    expect(shown(), 40);
  });

  test('the same page again after a change does', () async {
    await list().fetchEntries(page: 1);
    await list().fetchEntries(page: 2);
    api.total = 41;
    await list().fetchEntries();
    expect(api.asked.last['page'], 2);
    expect(shown(), 41);
  });

  test('a page opened with no counts yet asks for them', () async {
    await list().fetchEntries(page: 2);
    expect(shown(), 40);
  });

  test('a search does not, and the list after it does', () async {
    await list().fetchEntries(page: 1);
    api.asked.clear();
    await list().searchEntries('MH12');
    expect(api.asked, isNotEmpty);
    expect(api.asked.where(counted), isEmpty);
    expect(shown(), 40);
    await list().searchEntries('');
    expect(counted(api.asked.last), true);
  });

  test('whatever came before, it is one page that is asked for, never every entry', () async {
    // A list that failed to load, or a search, leaves no page to go by.
    await list().searchEntries('MH12');
    expect(container.read(gateEntryControllerProvider).pagination, isNull);
    await list().fetchEntries(query: const GateEntryQuery(), page: 1);
    expect(api.asked.last['limit'], 20);
  });

  test('nor do the export and the warehouse list, which show no counts', () async {
    await ReportsRepository(apiClient: api).getGateEntryRegister(const ReportFilter(), limit: 1000);
    await WarehouseRepositoryImpl(apiClient: api).getGateEntries();
    expect(api.asked, hasLength(2));
    expect(api.asked.where(counted), isEmpty);
  });
}
