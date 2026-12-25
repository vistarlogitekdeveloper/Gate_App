import 'package:flutter/material.dart';

import '../data/approvals_repository.dart';

/// After Save, when the entry has a blocked material. [formNumber]: the count
/// sheet number the form showed, which the next vehicle gets unless the entry
/// kept it.
Future<void> showHeldDialog(BuildContext context, EntryHeldForApproval held, {String? formNumber}) => showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.approval_outlined),
        title: const Text('Sent to the admin for approval'),
        content: SizedBox(
          width: 420,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (held.materials.isNotEmpty)
              Text('Blocked material: ${held.materials.join(', ')}', style: const TextStyle(fontWeight: FontWeight.w600)),
            if (held.countSheetNo != null) ...[
              const SizedBox(height: 8),
              Text('Count Sheet No. ${held.countSheetNo}', style: const TextStyle(fontWeight: FontWeight.w600)),
            ] else if (formNumber != null) ...[
              const SizedBox(height: 8),
              Text('No count sheet number yet. Do not use $formNumber for this vehicle: the next vehicle gets it.',
                  style: const TextStyle(fontWeight: FontWeight.w600)),
            ],
            const SizedBox(height: 8),
            const Text('The gate entry is saved when the admin approves it. '
                'You will see the decision and the count sheet number in the app. Do not enter it again.'),
            if (held.photoFailed) ...[
              const SizedBox(height: 8),
              Text('The invoice photo could not be uploaded. Add it to the gate entry after approval.',
                  style: TextStyle(color: Theme.of(ctx).colorScheme.error)),
            ],
          ]),
        ),
        actions: [FilledButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('OK'))],
      ),
    );
