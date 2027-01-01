import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gate_reco_app/features/reports/domain/models/report_models.dart';
import 'package:gate_reco_app/features/reports/domain/services/export_file_helper.dart';
import 'package:gate_reco_app/features/reports/domain/services/report_export_service.dart';
import 'package:intl/intl.dart';

/// 20:00 UTC on 31 December is 1:30 AM on 1 January in India.
const _sent = '2026-12-31T20:00:00.000Z';

class _Kept implements ExportFileHelper {
  late List<int> bytes;

  @override
  Future<void> saveAndShare({required String fileName, required List<int> bytes, required String mimeType}) async {
    this.bytes = bytes;
  }
}

/// The text of the sheet, cell by cell.
String _sheetText(List<int> xlsx) => ZipDecoder()
    .decodeBytes(xlsx)
    .files
    .where((f) => f.name.endsWith('.xml'))
    .map((f) => utf8.decode(f.content as List<int>))
    .join();

/// The words drawn on the pages: the streams of a PDF are zlib-packed.
String _pdfText(List<int> pdf) {
  final raw = latin1.decode(pdf);
  final words = StringBuffer();
  for (final m in RegExp(r'stream\r?\n([\s\S]*?)\r?\nendstream').allMatches(raw)) {
    final String page;
    try {
      page = latin1.decode(const ZLibDecoder().decodeBytes(latin1.encode(m[1]!)));
    } on Exception {
      continue; // not a packed stream
    }
    for (final word in RegExp(r'\(((?:\\.|[^\\)])*)\)').allMatches(page)) {
      words.write('${word[1]} ');
    }
  }
  return words.toString();
}

void main() {
  final item = GrnReconReportItem.fromJson({'gateEntryNo': 'GE-1', 'reconciledAt': _sent});
  final here = DateFormat('dd MMM yyyy, hh:mm a').format(DateTime.parse(_sent).toLocal());

  test('the Excel file has the reconciliation time here, not UTC', () async {
    final kept = _Kept();
    await ReportExportService(fileHelper: kept).exportGrnReconReportToExcel([item]);
    final text = _sheetText(kept.bytes);
    expect(text, contains(here));
    expect(text, isNot(contains('2026-12-31T20')));
  });

  test('the PDF has the reconciliation time here, not UTC', () async {
    final kept = _Kept();
    await ReportExportService(fileHelper: kept).exportGrnReconReportToPdf([item]);
    final text = _pdfText(kept.bytes);
    expect(text, contains('GE-1'), reason: 'the words of the PDF were read');
    for (final word in here.split(' ')) {
      expect(text, contains(word));
    }
    expect(text, isNot(contains('2026-12-31')));
  });
}
