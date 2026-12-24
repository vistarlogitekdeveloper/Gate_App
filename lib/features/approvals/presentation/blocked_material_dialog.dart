import 'package:flutter/material.dart';

/// What the guard does about a blocked material on the gate entry form.
enum BlockedChoice {
  /// Enter another material; nothing can be saved until then.
  change,

  /// Take this invoice off the entry and go on with the others.
  removeInvoice,

  /// Send the whole entry to the admin.
  approval,
}

/// A blocked material was entered. [invoice] names its invoice when there are
/// others on the entry, which can then go on without it.
Future<BlockedChoice> askAboutBlocked(
  BuildContext context, {
  required String code,
  String? description,
  String? invoice,
}) async =>
    await showDialog<BlockedChoice>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        icon: Icon(Icons.block, color: Theme.of(ctx).colorScheme.error),
        title: const Text('Blocked material'),
        scrollable: true,
        content: SizedBox(
          width: 420,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text([code, if ((description ?? '').isNotEmpty) description!].join(' · '),
                style: const TextStyle(fontWeight: FontWeight.w600)),
            if (invoice != null) ...[const SizedBox(height: 4), Text(invoice)],
            const SizedBox(height: 8),
            if (invoice == null) ...const [
              Text('This material needs the admin\'s approval. No gate entry is made until the admin approves it.'),
              SizedBox(height: 8),
              Text('Close this to enter another material.'),
            ] else ...const [
              Text('Remove this invoice to go on with the others, or send the entry for approval.'),
              SizedBox(height: 8),
              Text('If you send it, all invoices of this vehicle wait until the admin approves.'),
            ],
          ]),
        ),
        actionsOverflowButtonSpacing: 8,
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(BlockedChoice.change), child: const Text('Close')),
          if (invoice != null)
            OutlinedButton(
                onPressed: () => Navigator.of(ctx).pop(BlockedChoice.removeInvoice),
                child: const Text('Remove this invoice')),
          FilledButton(
              onPressed: () => Navigator.of(ctx).pop(BlockedChoice.approval), child: const Text('Send for approval')),
        ],
      ),
    ) ??
    BlockedChoice.change;
