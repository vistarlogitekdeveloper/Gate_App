import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../gate_entry/presentation/controllers/gate_entry_controller.dart';
import '../data/approvals_repository.dart';

/// Tells people about blocked-material approvals wherever they are in the app:
///  - a guard sees a bar above the screen when the admin approves or rejects
///    an entry, until they close it;
///  - an approver gets a message when another entry starts waiting.
class ApprovalNotice extends ConsumerWidget {
  final Widget child;
  final VoidCallback onOpen;
  const ApprovalNotice({super.key, required this.child, required this.onOpen});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen(approvalStatusProvider, (before, now) {
      // An approved entry is in Gate Entry now: show it there too (same search
      // and page), when that list has been opened.
      final known = {for (final d in before?.decisions ?? const <HeldEntry>[]) d.id};
      if (now.decisions.any((d) => d.isApproved && !known.contains(d.id)) && ref.exists(gateEntryControllerProvider)) {
        ref.read(gateEntryControllerProvider.notifier).fetchEntries();
      }
      if (!now.canDecide || !(before?.enabled ?? false) || now.pending <= before!.pending) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(now.pending == 1 ? '1 entry is waiting for your approval' : '${now.pending} entries are waiting for your approval'),
        action: SnackBarAction(label: 'View', onPressed: onOpen),
        duration: const Duration(seconds: 6),
      ));
    });
    final decisions = ref.watch(approvalStatusProvider.select((s) => s.decisions));
    // The child keeps its place in the tree, so a bar arriving never resets a
    // half-filled form.
    return Column(children: [
      if (decisions.isNotEmpty)
        DecisionBar(
          decisions: decisions,
          onView: () {
            ref.read(approvalsTabProvider.notifier).state = decisions.last.status;
            ref.read(approvalStatusProvider.notifier).seen(decisions);
            onOpen();
          },
          onClose: () => ref.read(approvalStatusProvider.notifier).seen(decisions),
        ),
      // Its own semantics container: a page's route hides everything painted
      // before it (this bar, the desktop menu) from screen readers otherwise.
      Expanded(key: const ValueKey('approval-notice-child'), child: Semantics(container: true, child: child)),
    ]);
  }
}

/// "MH12AB1234 approved by Asha. Count Sheet 00012. Remark: ..."
String decisionText(HeldEntry d) => [
      '${d.title} ${d.isApproved ? 'approved' : 'rejected'}${d.decidedBy == null ? '' : ' by ${d.decidedBy}'}.',
      if (d.isApproved && d.countSheetNo != null) 'Count Sheet ${d.countSheetNo}.',
      if (d.decisionRemark != null) 'Remark: ${d.decisionRemark}',
    ].join(' ');

class DecisionBar extends StatelessWidget {
  final List<HeldEntry> decisions;
  final VoidCallback onView;
  final VoidCallback onClose;
  const DecisionBar({super.key, required this.decisions, required this.onView, required this.onClose});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final rejected = decisions.any((d) => !d.isApproved);
    final color = rejected ? theme.colorScheme.error : Colors.green.shade700;
    return Semantics(
      liveRegion: true,
      child: Material(
        color: Color.alphaBlend(color.withValues(alpha: 0.12), theme.colorScheme.surface),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 6, 6),
          child: Row(children: [
            Icon(rejected ? Icons.block : Icons.check_circle_outline, color: color, size: 20),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                decisions.length == 1
                    ? decisionText(decisions.first)
                    : '${decisions.length} of your entries were decided: '
                        '${decisions.map((d) => '${d.title} ${d.status}').join(', ')}',
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium,
              ),
            ),
            TextButton(onPressed: onView, child: const Text('View')),
            IconButton(tooltip: 'Close', icon: const Icon(Icons.close, size: 20), onPressed: onClose),
          ]),
        ),
      ),
    );
  }
}
