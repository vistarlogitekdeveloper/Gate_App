import 'package:data_table_2/data_table_2.dart';
import 'package:flutter/material.dart';

import '../../../core/ui/formatters.dart';
import '../../../core/ui/responsive.dart';
import '../../../core/ui/widgets/logout_action.dart';
import '../../../core/ui/widgets/status_chip.dart';
import '../../warehouse/domain/models/warehouse_reconciliation.dart';
import '../../warehouse/presentation/widgets/paged_reconciliation_list.dart';
import 'count_sheets_page.dart';
import 'gate_entry_detail_page.dart';

/// The warehouse executive's Gate Entry page: the entries still waiting for
/// their GRN, the newest first.
class PendingGrnView extends StatelessWidget {
  const PendingGrnView({super.key});

  @override
  Widget build(BuildContext context) {
    void countSheets() => Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => const CountSheetsPage()));
    return Scaffold(
      appBar: AppBar(
        title: const Text('Pending GRNs'),
        actions: [
          // Count sheets: one per vehicle, with all of its invoices.
          isMobile(context)
              ? IconButton(
                  tooltip: 'Count Sheets',
                  icon: const Icon(Icons.fact_check_outlined),
                  onPressed: countSheets,
                )
              : TextButton.icon(
                  onPressed: countSheets,
                  icon: const Icon(Icons.fact_check_outlined, size: 20),
                  label: const Text('Count Sheets'),
                ),
          const LogoutAction(),
          const SizedBox(width: 8),
        ],
      ),
      body: PagedReconciliationList(
        status: 'pending_grn',
        title: 'Gate Entries Pending GRN',
        subtitle: 'Tap an entry to see its details.',
        counted: 'waiting',
        searchHint: 'Search entry no, invoice, vendor, vehicle',
        nothing: 'No pending GRNs',
        open: (row) => GateEntryDetailPage(entryId: row.gateEntryId ?? ''),
        columns: const [
          DataColumn2(label: Text('Gate Entry No'), size: ColumnSize.M),
          DataColumn2(label: Text('Invoice'), size: ColumnSize.M),
          DataColumn2(label: Text('Vendor'), size: ColumnSize.L),
          DataColumn2(label: Text('Vehicle'), size: ColumnSize.M),
          DataColumn2(label: Text('Date'), size: ColumnSize.M),
          DataColumn2(label: Text('Waiting'), size: ColumnSize.M),
        ],
        cells: (row) => [
          Text(row.gateEntryNo ?? '-'),
          Text(row.challanNo),
          Text(row.vendorName),
          Text(row.vehicleNo),
          Text(_date(row)),
          _Waiting(row.gateTimestamp),
        ],
        card: (row) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    row.gateEntryNo ?? '-',
                    style: const TextStyle(
                        fontWeight: FontWeight.bold, fontSize: 16),
                  ),
                ),
                _Waiting(row.gateTimestamp),
              ],
            ),
            const SizedBox(height: 12),
            Text('Invoice: ${row.challanNo}'),
            const SizedBox(height: 8),
            Text('Vendor: ${row.vendorName}'),
            const SizedBox(height: 8),
            Text('Vehicle: ${row.vehicleNo.isEmpty ? 'N/A' : row.vehicleNo}'),
            const SizedBox(height: 8),
            Text('Date: ${_date(row)}'),
          ],
        ),
      ),
    );
  }
}

String _date(WarehouseReconciliationRecord row) => row.gateTimestamp == null
    ? 'N/A'
    : AppDates.full.format(row.gateTimestamp!.toLocal());

/// How many days since the vehicle came; red once more than three.
class _Waiting extends StatelessWidget {
  const _Waiting(this.since);

  final DateTime? since;

  @override
  Widget build(BuildContext context) {
    final since = this.since;
    if (since == null) return const Text('-');
    final days = DateUtils.dateOnly(DateTime.now())
        .difference(DateUtils.dateOnly(since.toLocal()))
        .inDays;
    return StatusChip(
      label: switch (days) {
        <= 0 => 'Since today',
        1 => '1 day',
        _ => '$days days',
      },
      color: days > 3 ? Colors.red : Colors.orange,
    );
  }
}
