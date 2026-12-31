import 'package:data_table_2/data_table_2.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/auth/permissions.dart';
import '../../../core/ui/formatters.dart';
import '../../../core/ui/widgets/logout_action.dart';
import '../../../core/ui/widgets/progress_dialog.dart';
import '../../warehouse/domain/models/warehouse_reconciliation.dart';
import '../../warehouse/presentation/controllers/warehouse_providers.dart';
import '../../warehouse/presentation/controllers/warehouse_reconciliation_list_controller.dart';
import '../../warehouse/presentation/widgets/paged_reconciliation_list.dart';
import '../domain/usecases/import_sap_grns.dart';
import 'controllers/import_history_controller.dart';
import 'reco_exception_detail_page.dart';
import 'widgets/reconciliation_status_chip.dart';

/// The exceptions nobody has resolved yet, for who is not a manager: managers
/// have the whole Reconciliation page.
class OpenExceptionsView extends ConsumerWidget {
  const OpenExceptionsView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final canImport =
        ref.watch(permissionsProvider).can('reconciliation.sap_upload');
    final importHistory = ref.watch(importHistoryProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Reconciliation Exceptions'),
        actions: [
          if (canImport)
            TextButton.icon(
              onPressed: () => _importSap(context, ref),
              icon: const Icon(Icons.upload_file),
              label: const Text('Import SAP GRNs'),
            ),
          const LogoutAction(),
          const SizedBox(width: 8),
        ],
      ),
      body: PagedReconciliationList(
        status: 'open',
        title: 'Open exceptions',
        subtitle: 'Gate entries that do not agree with the SAP GRNs.',
        counted: 'open',
        searchHint: 'Search entry no, invoice, GRN, vendor, vehicle, status',
        nothing: 'No open exceptions',
        above: importHistory.isEmpty
            ? null
            : Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: _buildImportHistory(context, importHistory),
              ),
        open: (row) => RecoExceptionDetailPage(record: row),
        columns: const [
          DataColumn2(label: Text('Status'), size: ColumnSize.L),
          DataColumn2(label: Text('Gate Entry'), size: ColumnSize.M),
          DataColumn2(label: Text('Vendor'), size: ColumnSize.M),
          DataColumn2(label: Text('Matched GRN'), size: ColumnSize.M),
          DataColumn2(label: Text('Description'), size: ColumnSize.L),
          DataColumn2(label: Text('Reconciled At'), size: ColumnSize.M),
        ],
        cells: (row) => [
          ReconciliationStatusChip(row),
          Text(row.gateEntryNo ?? '-',
              style: const TextStyle(fontWeight: FontWeight.bold)),
          Text(row.vendorName),
          Text(row.matchedGrnNumber.isEmpty ? '-' : row.matchedGrnNumber),
          Text(_description(row), maxLines: 2, overflow: TextOverflow.ellipsis),
          Text(_date(row)),
        ],
        card: (row) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(row.gateEntryNo ?? '-',
                style: const TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            ReconciliationStatusChip(row),
            const SizedBox(height: 12),
            Text(_description(row)),
            const SizedBox(height: 8),
            Text('Vendor: ${row.vendorName}'),
            const SizedBox(height: 8),
            Text(_date(row), style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
      ),
    );
  }

  String _description(WarehouseReconciliationRecord row) => [
        if (row.displayReason.isNotEmpty) row.displayReason,
        if (row.qtyVariance != 0) '(Qty variance: ${row.qtyVariance})',
      ].join(' ');

  String _date(WarehouseReconciliationRecord row) => row.shownDate == null
      ? '-'
      : AppDates.full.format(row.shownDate!.toLocal());

  Future<void> _importSap(BuildContext context, WidgetRef ref) async {
    final fileResult = await ref.read(importSapGrnsUseCaseProvider).pickFile();
    if (fileResult == null) return;

    if (!context.mounted) return;

    // Simple confirmation — no date options needed, reconciliation is automatic
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Import GRN Data'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('File: ${fileResult.name}'),
            const SizedBox(height: 12),
            const Text(
              'GRN records will be imported immediately. Reconciliation will run in the background.',
              style: TextStyle(fontSize: 13),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Import GRNs'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;
    if (!context.mounted) return;

    final response = await runWithProgressDialog(
      context,
      () => ref.read(importSapGrnsUseCaseProvider).execute(fileResult),
      label: 'Uploading ${fileResult.name}...',
    );

    if (!context.mounted) return;

    ref.read(importHistoryProvider.notifier).addItem(
          ImportHistoryItem(
            timestamp: DateTime.now(),
            fileName: fileResult.name,
            success: response.success,
            message: response.message.isNotEmpty
                ? response.message
                : (response.success ? 'Import completed' : 'Import failed'),
          ),
        );

    if (context.mounted) {
      if (response.success) {
        final result = response.data;
        final imported = result?.importedCount ?? result?.processed ?? 0;
        final msg = imported > 0
            ? 'Import complete, reconciliation running in background. Imported $imported GRN records.'
            : 'Import complete, reconciliation running in background.';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(msg),
            behavior: SnackBarBehavior.floating,
            backgroundColor: Colors.green,
          ),
        );
        ref.invalidate(reconciliationListProvider);
        ref.invalidate(reconciliationCountsProvider);
        ref.invalidate(managerDashboardProvider);
        ref.invalidate(reconciliationDashboardProvider);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(response.message.isNotEmpty
                ? response.message
                : 'Import failed'),
            behavior: SnackBarBehavior.floating,
            backgroundColor: Colors.redAccent,
          ),
        );
      }
    }
  }

  Widget _buildImportHistory(
      BuildContext context, List<ImportHistoryItem> history) {
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
            color: Theme.of(context)
                .colorScheme
                .outlineVariant
                .withValues(alpha: 0.5)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Import History',
              style: Theme.of(context)
                  .textTheme
                  .titleMedium
                  ?.copyWith(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            ...history.take(5).map((item) {
              final time = AppDates.full.format(item.timestamp);
              return ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  item.success ? Icons.check_circle : Icons.error,
                  color: item.success ? Colors.green : Colors.redAccent,
                ),
                title: Text(item.fileName),
                subtitle: Text('$time - ${item.message}'),
              );
            }),
          ],
        ),
      ),
    );
  }
}
