import 'package:flutter/material.dart';

import '../../../../core/ui/widgets/status_chip.dart';
import '../../../warehouse/domain/models/warehouse_reconciliation.dart';

/// What reconciliation made of an entry, in its colour.
class ReconciliationStatusChip extends StatelessWidget {
  const ReconciliationStatusChip(this.row, {super.key});

  final WarehouseReconciliationRecord row;

  @override
  Widget build(BuildContext context) => StatusChip(
        label: row.displayStatus,
        color: reconciliationStatusColor(row),
        icon: _icon,
      );

  IconData get _icon {
    if (row.isResolved) return Icons.verified;
    return switch (row.normalizedStatus) {
      'matched' => Icons.check_circle,
      'pending_grn' => Icons.hourglass_top,
      // A GRN waiting for its entry, the other way round.
      'pending_gate_entry' => Icons.upload_file,
      'grn_not_posted' => Icons.hourglass_empty,
      'quantity_mismatch' => Icons.warning_amber_outlined,
      'duplicate_grn' => Icons.copy_all,
      'wrong_po_material' => Icons.swap_horiz,
      _ => Icons.error_outline,
    };
  }
}

/// Waiting is amber, an exception red to indigo; blue once resolved.
Color reconciliationStatusColor(WarehouseReconciliationRecord row) {
  if (row.isResolved) return Colors.blue;
  return switch (row.normalizedStatus) {
    'matched' => Colors.green,
    'pending_grn' || 'pending_gate_entry' => Colors.amber.shade700,
    'grn_not_posted' => Colors.red,
    'quantity_mismatch' => Colors.orange,
    'duplicate_grn' => Colors.deepOrange,
    'wrong_po_material' => Colors.indigo,
    _ => Colors.grey,
  };
}
