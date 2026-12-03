import 'package:flutter_test/flutter_test.dart';
import 'package:gate_reco_app/features/reports/domain/models/report_models.dart';
import 'package:gate_reco_app/features/reports/domain/services/report_export_service.dart';

void main() {
  test('GRN reconciliation rows carry the gate entry date', () {
    final item = GrnReconReportItem.fromJson({
      'gate_entry_no': 'GE-20261201-0031-86',
      'gate_entry_at': '2026-12-01T07:28:00.000Z',
      'grn_no': '5000123',
    });
    expect(item.gateEntryAt, '2026-12-01T07:28:00.000Z');
    final label = gateEntryDateLabel(item.gateEntryAt);
    final local = DateTime.parse('2026-12-01T07:28:00.000Z').toLocal();
    expect(label, startsWith('${local.day.toString().padLeft(2, '0')} Dec 2026, '));
    expect(gateEntryDateLabel(null), '', reason: 'a GRN with no gate entry');
    expect(gateEntryDateLabel(''), '');
  });
}
