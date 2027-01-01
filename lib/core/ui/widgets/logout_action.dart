import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../features/gate_entry/presentation/controllers/waiting_entries_controller.dart';
import '../../auth/session_controller.dart';

/// Signs out. With gate entries that are not on the server yet it asks first:
/// they stay on this device and are sent when the same person signs in again.
Future<void> signOut(BuildContext context, WidgetRef ref) async {
  final session = ref.read(sessionControllerProvider.notifier);
  final unsent = ref.read(waitingEntriesProvider).unsent;
  if (unsent > 0) {
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(unsent == 1 ? '1 gate entry is not sent yet' : '$unsent gate entries are not sent yet'),
        content: Text('${unsent == 1 ? 'It stays' : 'They stay'} on this device. '
            'Sign in here again to send ${unsent == 1 ? 'it' : 'them'}: nobody else can.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Log out')),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Stay')),
        ],
      ),
    );
    if (go != true) return;
  }
  await session.logout();
}

class LogoutAction extends ConsumerWidget {
  const LogoutAction({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return IconButton(
      tooltip: 'Logout',
      onPressed: () => signOut(context, ref),
      icon: const Icon(Icons.logout),
    );
  }
}
