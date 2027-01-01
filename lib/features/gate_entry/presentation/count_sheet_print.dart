import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';

import '../../../core/auth/session_controller.dart';
import '../../../core/auth/session_state.dart';
import '../../../core/auth/user_role.dart';
import '../../../core/network/dio_provider.dart';
import '../../../core/ui/widgets/progress_dialog.dart';
import '../../reports/domain/services/export_file_helper.dart';
import '../data/gate_entry_repository_impl.dart';
import '../domain/models/count_sheet.dart';
import '../domain/models/count_sheet_locations.dart';
import '../domain/models/gate_entry.dart';
import '../domain/services/count_sheet_excel_service.dart';
import '../domain/services/count_sheet_pdf_service.dart';

// Viewing and printing a count sheet (the Receipt and Put Away Sheet), from
// the Count Sheets screens and right after a gate entry is saved.

String _fileName(String countSheetNo) => countSheetFileName(countSheetNo, 'pdf');

/// Where each item went (put away) or the suggested LX02 bins. Null when the
/// server cannot say (an older server, no rights): the sheet prints without.
Future<CountSheetLocations?> _locations(WidgetRef ref, String countSheetNo) async {
  try {
    final res = await ref
        .read(apiClientProvider)
        .getRaw('/putaway/count-sheets/${Uri.encodeComponent(countSheetNo)}/locations');
    final data = res['data'];
    return data is Map<String, dynamic> ? CountSheetLocations.fromJson(data) : null;
  } catch (_) {
    return null;
  }
}

/// The sheet's gate entries: [entries] when the caller already has them,
/// otherwise every gate entry on the count sheet.
Future<List<GateEntry>> _entries(WidgetRef ref, String countSheetNo, List<GateEntry>? entries) async {
  var lines = entries;
  if (lines == null) {
    final response = await ref
        .read(gateEntryRepositoryProvider)
        .getCountSheetEntries(countSheetNo);
    if (!response.success || response.data == null) {
      throw Exception(response.message.isNotEmpty
          ? response.message
          : 'Could not load count sheet $countSheetNo.');
    }
    lines = response.data!;
  }
  if (lines.isEmpty) {
    throw Exception('Count sheet $countSheetNo has no gate entries.');
  }
  return lines;
}

/// Who gets the count sheet with the Suggested Put Away Location column (and
/// Location / Qty rows to write on): the Put Away user and Gate Security.
/// Everyone else gets the usual sheet with the actual put-away rows.
bool countSheetWithSuggestions(UserRole? role) =>
    role == UserRole.putAway || role == UserRole.gateSecurity;

/// The sheet's PDF, with each item's put-away locations (or suggestions).
Future<Uint8List> _buildPdf(
  WidgetRef ref,
  String countSheetNo, {
  List<GateEntry>? entries,
}) async {
  final results = await Future.wait([
    _entries(ref, countSheetNo, entries),
    _locations(ref, countSheetNo),
  ]);
  final session = ref.read(sessionControllerProvider);
  final auth = session is Authenticated ? session : null;
  return CountSheetPdfService.build(
    countSheetNo: countSheetNo,
    entries: results[0] as List<GateEntry>,
    orgCode: auth?.organization.code ?? '',
    orgName: auth?.organization.name ?? '',
    printedBy: auth?.fullName ?? '',
    locations: results[1] as CountSheetLocations?,
    withSuggestions: countSheetWithSuggestions(auth?.role),
  );
}

/// The count sheet as an Excel file (the warehouse's layout), with each
/// item's put-away locations or the suggested bins.
Future<void> downloadCountSheetExcel(
  BuildContext context,
  WidgetRef ref,
  String countSheetNo, {
  List<GateEntry>? entries,
}) async {
  try {
    final bytes = await runWithProgressDialog(
      context,
      () async {
        final results = await Future.wait([
          _entries(ref, countSheetNo, entries),
          _locations(ref, countSheetNo),
        ]);
        final session = ref.read(sessionControllerProvider);
        final auth = session is Authenticated ? session : null;
        return CountSheetExcelService.build(
          countSheetNo: countSheetNo,
          entries: results[0] as List<GateEntry>,
          orgCode: auth?.organization.code ?? '',
          orgName: auth?.organization.name ?? '',
          printedBy: auth?.fullName ?? '',
          locations: results[1] as CountSheetLocations?,
          withSuggestions: countSheetWithSuggestions(auth?.role),
        );
      },
      label: 'Preparing count sheet...',
    );
    await getExportFileHelper().saveAndShare(
      fileName: countSheetFileName(countSheetNo, 'xlsx'),
      bytes: bytes,
      mimeType: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    );
  } catch (e) {
    if (context.mounted) _showError(context, e);
  }
}

void _showError(BuildContext context, Object e) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
    behavior: SnackBarBehavior.floating,
    backgroundColor: Colors.redAccent,
    content: Text(e.toString().replaceFirst('Exception: ', '')),
  ));
}

/// Opens the system print dialog for the count sheet (on the web: the
/// browser's print dialog, which can also save it as a PDF).
Future<void> printCountSheet(
  BuildContext context,
  WidgetRef ref,
  String countSheetNo, {
  List<GateEntry>? entries,
}) async {
  try {
    final bytes = await runWithProgressDialog(
      context,
      () => _buildPdf(ref, countSheetNo, entries: entries),
      label: 'Preparing count sheet...',
    );
    await Printing.layoutPdf(
      name: _fileName(countSheetNo),
      format: PdfPageFormat.a4.landscape,
      onLayout: (_) async => bytes,
    );
  } catch (e) {
    if (context.mounted) _showError(context, e);
  }
}

/// Shows the count sheet on screen, with print, share and download in the
/// viewer's toolbar.
Future<void> viewCountSheet(
  BuildContext context,
  WidgetRef ref,
  String countSheetNo, {
  List<GateEntry>? entries,
}) async {
  try {
    final bytes = await runWithProgressDialog(
      context,
      () => _buildPdf(ref, countSheetNo, entries: entries),
      label: 'Preparing count sheet...',
    );
    if (!context.mounted) return;
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => _CountSheetPdfPage(countSheetNo: countSheetNo, bytes: bytes),
    ));
  } catch (e) {
    if (context.mounted) _showError(context, e);
  }
}

class _CountSheetPdfPage extends StatelessWidget {
  const _CountSheetPdfPage({required this.countSheetNo, required this.bytes});

  final String countSheetNo;
  final Uint8List bytes;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('Count Sheet $countSheetNo')),
      body: PdfPreview(
        build: (_) async => bytes,
        pdfFileName: _fileName(countSheetNo),
        initialPageFormat: PdfPageFormat.a4.landscape,
        canChangePageFormat: false,
        canChangeOrientation: false,
        canDebug: false,
        allowPrinting: true,
        allowSharing: true,
      ),
    );
  }
}

/// After a save: offer to view or print the count sheet the entries went on.
Future<void> offerCountSheetPrint(
  BuildContext context,
  WidgetRef ref,
  String countSheetNo,
) async {
  final choice = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      icon: Icon(Icons.fact_check_outlined,
          color: Theme.of(ctx).colorScheme.primary, size: 32),
      title: Text('Saved on Count Sheet $countSheetNo'),
      content: const Text(
        'Print the count sheet (Receipt and Put Away Sheet) for this vehicle now? '
        'You can also print it later from Count Sheets.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('Not now'),
        ),
        OutlinedButton.icon(
          onPressed: () => Navigator.of(ctx).pop('view'),
          icon: const Icon(Icons.visibility_outlined, size: 20),
          label: const Text('View'),
        ),
        FilledButton.icon(
          onPressed: () => Navigator.of(ctx).pop('print'),
          icon: const Icon(Icons.print_outlined, size: 20),
          label: const Text('Print Count Sheet'),
        ),
      ],
    ),
  );
  if (!context.mounted) return;
  if (choice == 'print') {
    await printCountSheet(context, ref, countSheetNo);
  } else if (choice == 'view') {
    await viewCountSheet(context, ref, countSheetNo);
  }
}
