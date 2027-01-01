import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gate_reco_app/core/network/api_client.dart';
import 'package:gate_reco_app/core/network/dio_provider.dart';
import 'package:gate_reco_app/core/network/retry_interceptor.dart';
import 'package:gate_reco_app/features/reports/data/reports_repository_impl.dart';
import 'package:gate_reco_app/features/reports/domain/models/report_models.dart';
import 'package:gate_reco_app/features/reports/presentation/export_dates.dart';
import 'package:gate_reco_app/features/reports/presentation/reports_page.dart';
import 'package:gate_reco_app/features/stock/data/stock_repository.dart';

/// The register as the server gives it: the pages asked for, in the order asked
/// for, of entries made one a minute from 1 December, midnight in India.
class _Server implements HttpClientAdapter {
  _Server(this.count);
  int count;
  int most = 1 << 30; // entries in the file's portion of a page
  final asked = <RequestOptions>[];
  void Function(int call)? before;
  Object? fails;
  final gone = <int>{};

  Map<String, dynamic> entry(int i) => {
        'id': 'e$i',
        'gateEntryNo': 'GE-$i',
        'gateMovement': 'in',
        'gateTimestamp': DateTime.utc(2026, 11, 30, 18, 30).add(Duration(minutes: i)).toIso8601String(),
        'createdAt': DateTime.utc(2026, 11, 30, 18, 30).add(Duration(minutes: i)).toIso8601String(),
        'challanNo': 'C$i',
        'vendorName': 'Acme',
        'items': [
          {'materialCode': 'M', 'challanQty': '2.0000'}
        ],
      };

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? body, Future<void>? cancel) async {
    asked.add(options);
    before?.call(asked.length);
    final fail = fails;
    if (fail is DioExceptionType) throw DioException(requestOptions: options, type: fail);
    if (fail is String) return _json({'success': false, 'message': fail}, 400);
    final q = options.uri.queryParameters;
    final all = [for (var i = 0; i < count; i++) if (!gone.contains(i)) entry(i)];
    if (q['sortOrder'] != 'asc') all.setAll(0, all.reversed.toList());
    final limit = int.tryParse(q['limit'] ?? '');
    final from = limit == null ? 0 : (int.parse(q['page'] ?? '1') - 1) * limit;
    final rows = limit == null ? all : all.sublist(min(from, all.length), min(from + limit, all.length));
    return _json({
      'success': true,
      'data': rows,
      'pagination': {'page': 1, 'limit': limit ?? all.length, 'total': all.length, 'totalPages': 1, 'hasNext': false, 'hasPrev': false},
    });
  }

  ResponseBody _json(Object body, [int status = 200]) => ResponseBody.fromString(jsonEncode(body), status, headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      });

  @override
  void close({bool force = false}) {}
}

Dio _dio(_Server server) {
  final dio = Dio(BaseOptions(baseUrl: 'https://api.test', receiveTimeout: const Duration(seconds: 15)))..httpClientAdapter = server;
  return dio..interceptors.add(RetryInterceptor(dio, sleep: (_) async {}));
}

void main() {
  ReportsRepository repo(_Server server) => ReportsRepository(apiClient: ApiClient(_dio(server)));
  final december = ReportFilter(startDate: DateTime(2026, 12, 1), endDate: DateTime(2026, 12, 31));

  test('the register is read in portions: every entry once, newest first as before', () async {
    final server = _Server(2500);
    final read = <String>[];
    final rows = await repo(server).getWholeGateEntryRegister(december, onRead: (n, of) => read.add('$n/$of'));
    expect(server.asked.map((r) => r.uri.queryParameters['limit']).toSet(), {'1000'});
    expect(server.asked, hasLength(3));
    expect(rows.map((r) => r.gateEntryNo).toList(), [for (var i = 2499; i >= 0; i--) 'GE-$i']);
    expect(rows.first.qty, 2);
    expect(read, ['1000/2500', '2000/2500', '2500/2500']);
  });

  test('exactly the days that were chosen, in India, wherever the device is', () async {
    final server = _Server(3);
    await repo(server).getWholeGateEntryRegister(december);
    final q = server.asked.single.uri.queryParameters;
    // It was one day more, from 05:30 to 05:30: the server's clock is on UTC.
    expect(q['dateFrom'], '2026-12-01T00:00:00.000+05:30');
    expect(q['dateTo'], '2026-12-31T23:59:59.999+05:30');
    expect(server.asked.single.uri.query, contains('%2B05%3A30'));
  });

  test('an entry deleted while the file is read: read again, none is left out', () async {
    final server = _Server(2500);
    server.before = (call) {
      if (call == 2) server.gone.add(5);
    };
    final rows = await repo(server).getWholeGateEntryRegister(december);
    expect(rows.map((r) => r.gateEntryNo).toSet(), {for (var i = 0; i < 2500; i++) if (i != 5) 'GE-$i'});
    expect(rows, hasLength(2499));
  });

  test('a portion is waited for longer than a screen is, and asked for again if the line drops', () async {
    final server = _Server(1500);
    server.before = (call) => server.fails = call == 2 ? DioExceptionType.connectionError : null;
    expect(await repo(server).getWholeGateEntryRegister(december), hasLength(1500));
    expect(server.asked, hasLength(3));
    expect(server.asked.first.receiveTimeout, greaterThanOrEqualTo(const Duration(seconds: 60)));
  });

  test('a report that comes in one answer is asked for once and waited for', () async {
    final server = _Server(0)..fails = DioExceptionType.receiveTimeout;
    await expectLater(repo(server).getGrnReconReport(december, fullDataSet: true), throwsA(anything));
    expect(server.asked, hasLength(1));
    expect(server.asked.single.receiveTimeout, greaterThanOrEqualTo(const Duration(minutes: 2)));
  });

  group('the page', () {
    Future<_Server> open(WidgetTester tester, {int entries = 3}) async {
      tester.view.physicalSize = const Size(1400, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final server = _Server(entries);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          dioProvider.overrideWithValue(_dio(server)),
          stockSettingsProvider.overrideWith((ref) async => throw Exception('off')),
        ],
        child: const MaterialApp(home: ReportsPage()),
      ));
      await tester.pumpAndSettle();
      server.asked.clear();
      return server;
    }

    Future<void> excel(WidgetTester tester) async {
      await tester.tap(find.text('Export'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Excel (.xlsx)'));
      await tester.pumpAndSettle();
    }

    testWidgets('no dates chosen: it proposes some and reads nothing before', (tester) async {
      final server = await open(tester);
      await excel(tester);
      expect(find.text('Which dates?'), findsOneWidget);
      expect(server.asked, isEmpty);
      server.fails = 'The database is resting';
      await tester.tap(find.text('Last month'));
      await tester.pumpAndSettle();
      final q = server.asked.first.uri.queryParameters;
      final month = lastMonth(DateTime.now());
      expect(q['dateFrom'], startsWith(month.start.toIso8601String().substring(0, 10)));
      expect(q['dateTo'], startsWith(month.end.toIso8601String().substring(0, 10)));
    });

    testWidgets('it failed: the reason, not "no data"', (tester) async {
      final server = await open(tester)
        ..fails = 'The database is resting';
      await excel(tester);
      await tester.tap(find.text('This month'));
      await tester.pumpAndSettle();
      expect(find.text('The file was not made. The database is resting'), findsOneWidget);
      expect(find.textContaining('Nothing to export'), findsNothing);

      server.fails = DioExceptionType.receiveTimeout;
      ScaffoldMessenger.of(tester.element(find.byType(ReportsPage))).clearSnackBars();
      await tester.pumpAndSettle();
      await excel(tester);
      expect(find.textContaining('The server could not be reached, or did not answer in time.'), findsOneWidget);
    });

    testWidgets('there is nothing: it says that', (tester) async {
      await open(tester, entries: 0);
      await excel(tester);
      await tester.tap(find.text('This month'));
      await tester.pumpAndSettle();
      expect(find.text('Nothing to export: no rows for these dates and filters.'), findsOneWidget);
    });
  });

  test('the ranges it proposes, and what is too long for one file', () {
    final now = DateTime(2027, 1, 15);
    String of(DateTimeRange r) => '${r.start.toIso8601String().substring(0, 10)} ${r.end.toIso8601String().substring(0, 10)}';
    expect(of(thisMonth(now)), '2027-01-01 2027-01-15');
    expect(of(lastMonth(now)), '2026-12-01 2026-12-31');
    expect(of(lastMonths(3, now)), '2026-10-16 2027-01-15');
    expect(tooLong(lastMonths(3, now), 3), isFalse);
    expect(tooLong(DateTimeRange(start: DateTime(2026, 10, 15), end: DateTime(2027, 1, 15)), 3), isTrue);
    expect(tooLong(lastMonths(12, now), 12), isFalse);
    expect(tooLong(lastMonths(12, now), 3), isTrue);
  });
}
