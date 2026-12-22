import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gate_reco_app/core/ui/widgets/card_columns.dart';
import 'package:gate_reco_app/core/ui/widgets/count_filter_chips.dart';
import 'package:gate_reco_app/features/warehouse/domain/models/warehouse_reconciliation.dart';

void main() {
  group('CountFilterChips (counts line that filters)', () {
    testWidgets('shows label · count, and a tap selects that filter',
        (tester) async {
      String selected = 'All';
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => CountFilterChips<String>(
              filters: const [
                CountFilter('All', 'All', 120),
                CountFilter('Gate In', 'Gate In', 8),
                CountFilter('Open', 'Open', null),
              ],
              selected: selected,
              onSelected: (v) => setState(() => selected = v),
            ),
          ),
        ),
      ));
      expect(find.text('All · 120'), findsOneWidget);
      expect(find.text('Gate In · 8'), findsOneWidget);
      expect(find.text('Open'), findsOneWidget, reason: 'no count = label only');

      await tester.tap(find.text('Gate In · 8'));
      await tester.pump();
      expect(selected, 'Gate In');
      final chip = tester.widget<ChoiceChip>(
          find.widgetWithText(ChoiceChip, 'Gate In · 8'));
      expect(chip.selected, isTrue);
    });
  });

  group('CardColumns', () {
    Future<List<Offset>> layout(WidgetTester tester, double width) async {
      await tester.binding.setSurfaceSize(Size(width, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: CardColumns(children: [
            for (var i = 0; i < 3; i++)
              SizedBox(height: 50, child: Text('card $i')),
          ]),
        ),
      ));
      return [
        for (var i = 0; i < 3; i++) tester.getTopLeft(find.text('card $i'))
      ];
    }

    testWidgets('two columns on a wide screen', (tester) async {
      final p = await layout(tester, 1400);
      expect(p[0].dy, p[1].dy, reason: 'cards 0 and 1 share a row');
      expect(p[1].dx, greaterThan(p[0].dx));
      expect(p[2].dy, greaterThan(p[0].dy), reason: 'card 2 starts row 2');
    });

    testWidgets('one column on a phone', (tester) async {
      final p = await layout(tester, 375);
      expect(p[0].dx, p[1].dx);
      expect(p[1].dy, greaterThan(p[0].dy));
    });
  });

  group('Reconciliation rows', () {
    WarehouseReconciliationRecord row(Map<String, dynamic> extra) =>
        WarehouseReconciliationRecord.fromJson(
            {'id': 'r1', 'status': 'quantity_mismatch', ...extra});

    test('date falls back to gate time, then GRN posting date (no "N/A")', () {
      final gate = DateTime.utc(2026, 11, 27, 9);
      final posted = DateTime.utc(2026, 11, 28);
      expect(row({'gateTimestamp': gate.toIso8601String()}).shownDate, gate);
      expect(row({'grnPostingDate': posted.toIso8601String()}).shownDate,
          posted);
      expect(row({}).shownDate, isNull);
    });

    test('reason only when it says more than the status', () {
      expect(row({'displayReason': 'Quantity Mismatch'}).extraReason, '');
      expect(row({'displayReason': 'quantity_mismatch'}).extraReason, '');
      expect(row({'displayReason': 'Gate qty 10, GRN qty 8'}).extraReason,
          'Gate qty 10, GRN qty 8');
      expect(row({}).extraReason, '');
    });
  });
}
