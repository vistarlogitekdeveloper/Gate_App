import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gate_reco_app/core/network/dio_provider.dart';
import 'package:gate_reco_app/core/ui/widgets/status_chip.dart';
import 'package:gate_reco_app/features/reports/presentation/reports_page.dart';
import 'package:gate_reco_app/features/stock/data/stock_repository.dart';

/// The server's labels, and the colour each must have. Both mismatches contain
/// the word "match".
const _colours = {
  'Matched': Colors.green,
  'Quantity Mismatch': Colors.red,
  'Invoice Date Mismatch': Colors.red,
};

class _Server implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? body, Future<void>? cancel) async {
    final statuses = _colours.keys.toList();
    final rows = switch (options.uri.path) {
      '/reconciliation/exceptions' => [
          for (final (i, s) in statuses.indexed) {'id': 'x$i', 'gateEntryNo': 'GE-$i', 'statusLabel': s},
        ],
      '/reconciliations' => [
          for (final (i, s) in statuses.indexed) {'gateEntryNo': 'GE-$i', 'matchedStatus': s},
        ],
      _ => const <Map<String, dynamic>>[],
    };
    return ResponseBody.fromString(jsonEncode({'success': true, 'data': rows}), 200, headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    });
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  for (final report in ['GRN Reconciliation Report', 'Exception Report']) {
    testWidgets('$report: a mismatch is red, only a match is green', (tester) async {
      tester.view.physicalSize = const Size(1400, 1400);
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
      await tester.tap(find.byType(DropdownButtonFormField<String>).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text(report).last);
      await tester.pumpAndSettle();

      final chips = tester.widgetList<StatusChip>(find.byType(StatusChip, skipOffstage: false));
      expect({for (final c in chips) c.label: c.color}, _colours);
    });
  }
}
