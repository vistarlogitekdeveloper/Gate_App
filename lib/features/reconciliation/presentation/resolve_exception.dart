import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/auth/session_controller.dart';
import '../../../core/auth/session_state.dart';
import '../../../core/ui/widgets/progress_dialog.dart';
import '../../reports/data/audit_repository_impl.dart';
import '../../warehouse/domain/models/warehouse_reconciliation.dart';
import '../../warehouse/presentation/controllers/warehouse_providers.dart';
import '../data/reco_repository_impl.dart';

/// Asks for a note and resolves [record] with it. True once it is resolved;
/// what went wrong is said here.
Future<bool> resolveException(BuildContext context, WidgetRef ref,
    WarehouseReconciliationRecord record) async {
  final note = await showDialog<String>(
    context: context,
    builder: (_) => const _NoteDialog(),
  );
  if (note == null || !context.mounted) return false;

  final messenger = ScaffoldMessenger.of(context);
  final error = await runWithProgressDialog<String?>(
    context,
    () async {
      try {
        await ref
            .read(recoRepositoryProvider)
            .resolveException(record.id, note);
        return null;
      } catch (e) {
        return e.toString().replaceFirst('Exception: ', '');
      }
    },
    label: 'Resolving exception...',
  );
  messenger.showSnackBar(SnackBar(
    content: Text(error ?? 'Exception resolved'),
    behavior: SnackBarBehavior.floating,
    backgroundColor: error == null ? Colors.green : Colors.redAccent,
  ));
  if (error != null) return false;
  if (!context.mounted) return true;

  ref.invalidate(managerDashboardProvider);
  ref.invalidate(reconciliationCountsProvider);
  final session = ref.read(sessionControllerProvider);
  // Not waited for: it is resolved, with or without this line in the log.
  ref
      .read(auditRepositoryProvider)
      .logAction(
        session is Authenticated ? session.userId : 'Unknown',
        session is Authenticated ? session.role.label : 'Unknown',
        'Reconciliation',
        'Resolve',
        'User resolved Exception ID ${record.id} with notes: $note',
      )
      .ignore();
  return true;
}

class _NoteDialog extends StatefulWidget {
  const _NoteDialog();

  @override
  State<_NoteDialog> createState() => _NoteDialogState();
}

class _NoteDialogState extends State<_NoteDialog> {
  final _note = TextEditingController();

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final note = _note.text.trim();
    return AlertDialog(
      title: const Text('Resolve exception'),
      content: TextField(
        controller: _note,
        autofocus: true,
        maxLines: 3,
        onChanged: (_) => setState(() {}),
        decoration: const InputDecoration(
          labelText: 'What was found, and what was done',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: note.isEmpty ? null : () => Navigator.of(context).pop(note),
          child: const Text('Resolve'),
        ),
      ],
    );
  }
}
