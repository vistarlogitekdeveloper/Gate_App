import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gate_reco_app/core/network/dio_provider.dart';
import 'package:gate_reco_app/core/ui/formatters.dart';
import 'package:gate_reco_app/features/reports/presentation/reports_page.dart';
import 'package:gate_reco_app/features/stock/data/stock_repository.dart';

/// 20:00 UTC on 31 December is 1:30 AM on 1 January in India: a time shown
/// without conversion gets the hour, the day and the year wrong.
const _sent = '2026-12-31T20:00:00.000Z';

class _Server implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? body, Future<void>? cancel) async {
    final rows = switch (options.uri.path) {
      '/reconciliation/exceptions' => [
          {'id': 'x1', 'gateEntryNo': 'GE-1', 'status': 'open', 'displayReason': 'Short', 'reconciledAt': _sent},
        ],
      '/reconciliations' => [
          {'gateEntryNo': 'GE-1', 'matchedStatus': 'Matched', 'reconciledAt': _sent},
        ],
      _ => [
          {'id': 'e1', 'gateEntryNo': 'GE-1', 'gateMovement': 'in', 'gateTimestamp': _sent, 'challanNo': 'C1'},
        ],
    };
    return ResponseBody.fromString(jsonEncode({'success': true, 'data': rows}), 200, headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    });
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  final here = DateTime.parse(_sent).toLocal();
  final dateAndTime = AppDates.full.format(here);

  Future<void> open(WidgetTester tester, String report, {required Size size}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        dioProvider.overrideWithValue(Dio(BaseOptions(baseUrl: 'https://api.test'))..httpClientAdapter = _Server()),
        stockSettingsProvider.overrideWith((ref) async => throw Exception('off')),
      ],
      child: const MaterialApp(home: ReportsPage()),
    ));
    await tester.pumpAndSettle();
    if (report != 'Gate Entry Register') {
      await tester.tap(find.byType(DropdownButtonFormField<String>).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text(report).last);
      await tester.pumpAndSettle();
    }
  }

  const wide = Size(1400, 1400);
  const phone = Size(420, 1400);

  for (final (screen, size) in [('a wide screen', wide), ('a phone', phone)]) {
    testWidgets('on $screen the gate entry time is the time here, not UTC', (tester) async {
      await open(tester, 'Gate Entry Register', size: size);
      expect(find.text(dateAndTime), findsOneWidget);
    });

    testWidgets('on $screen the reconciliation time is the time here', (tester) async {
      await open(tester, 'GRN Reconciliation Report', size: size);
      expect(find.text(dateAndTime), findsOneWidget);
    });
  }

  testWidgets('on a wide screen the exception time is the time here', (tester) async {
    await open(tester, 'Exception Report', size: wide);
    expect(find.text(dateAndTime), findsOneWidget);
  });

  testWidgets('on a phone the exception date is the day here', (tester) async {
    await open(tester, 'Exception Report', size: phone);
    expect(find.text(AppDates.date.format(here)), findsOneWidget);
  });
}
