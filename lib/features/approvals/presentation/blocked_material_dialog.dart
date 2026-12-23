import 'package:flutter/material.dart';

/// A blocked material was entered on the gate entry form. True: send the entry
/// to the admin. False: the material has to be changed, nothing can be saved.
Future<bool> askApprovalForBlocked(BuildContext context, {required String code, String? description}) async =>
    await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        icon: Icon(Icons.block, color: Theme.of(ctx).colorScheme.error),
        title: const Text('Blocked material'),
        content: SizedBox(
          width: 420,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text([code, if ((description ?? '').isNotEmpty) description!].join(' · '),
                style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            const Text('This material needs the admin\'s approval. No gate entry is made until the admin approves it.'),
            const SizedBox(height: 8),
            const Text('Close this to enter another material.'),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Close')),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Send for approval')),
        ],
      ),
    ) ??
    false;
