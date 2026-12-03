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

  test('the reconciliation list sends the gate entry time as gateTimestamp', () {
    final item = GrnReconReportItem.fromJson({
      'gateEntryNo': 'GE-20261130-0316-86',
      'gateTimestamp': '2026-11-30T05:40:00.000Z',
      'matchedGrnNumber': '5029620029',
    });
    expect(item.gateEntryNo, 'GE-20261130-0316-86');
    expect(item.gateEntryAt, '2026-11-30T05:40:00.000Z');
    expect(gateEntryDateLabel(item.gateEntryAt), isNotEmpty);
  });
}
