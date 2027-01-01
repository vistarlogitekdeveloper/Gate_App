import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/ui/formatters.dart';
import '../data/gate_entry_repository_impl.dart';
import '../data/waiting_entries_store.dart';
import '../domain/services/gate_pass_pdf_service.dart';
import 'controllers/waiting_entries_controller.dart';
import 'count_sheet_print.dart';
import 'gate_entry_form_page.dart';

const _amber = Color(0xFFB45309);

String _count(int n, String one) => n == 1 ? '1 $one' : '$n ${one.replaceFirst('entry', 'entries')}';

/// Above every screen while a gate entry of this person is not on the server, was
/// refused by it, or got its number only now.
class WaitingEntriesBar extends ConsumerWidget {
  const WaitingEntriesBar({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final kept = ref.watch(waitingEntriesProvider);
    return Column(children: [
      if (kept.mine.isNotEmpty || kept.others.isNotEmpty) _bar(context, ref, kept),
      // The child keeps its place in the tree, so a bar arriving never resets a
      // half-filled form.
      Expanded(
        key: const ValueKey('waiting-entries-child'),
        child: Semantics(container: true, child: child),
      ),
    ]);
  }

  Widget _bar(BuildContext context, WidgetRef ref, WaitingEntries kept) {
    final theme = Theme.of(context);
    int of(WaitingStatus s) => kept.mine.where((e) => e.status == s).length;
    final refused = of(WaitingStatus.refused);
    final waiting = of(WaitingStatus.waiting);
    final photos = kept.mine.where((e) => !e.isWaiting && e.hasWork).length;
    final done = kept.mine.length - refused - waiting - photos;

    final color = refused > 0
        ? theme.colorScheme.error
        : waiting + photos > 0 || done == 0
            ? _amber
            : Colors.green.shade700;
    final text = [
      if (refused > 0)
        '${_count(refused, 'gate entry')} ${refused == 1 ? 'was' : 'were'} refused by the server: correct ${refused == 1 ? 'it' : 'them'}.',
      if (waiting > 0) '${_count(waiting, 'gate entry')} waiting to be sent.',
      if (photos > 0) '${photos == 1 ? '1 photo is' : '$photos photos are'} waiting to be sent.',
      if (done > 0) '${_count(done, 'gate entry')} ${done == 1 ? 'has' : 'have'} arrived.',
      if (kept.mine.isEmpty) '${_count(kept.others.length, 'gate entry')} of other users waiting to be sent.',
    ].join(' ');

    return Semantics(
      liveRegion: true,
      child: Material(
        color: Color.alphaBlend(color.withValues(alpha: 0.12), theme.colorScheme.surface),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 6, 6),
          child: Row(children: [
            if (kept.sending.isNotEmpty)
              SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: color))
            else
              Icon(refused > 0 ? Icons.error_outline : waiting + photos > 0 || done == 0 ? Icons.cloud_upload_outlined : Icons.cloud_done_outlined,
                  color: color, size: 20),
            const SizedBox(width: 12),
            Expanded(child: Text(text, style: theme.textTheme.bodyMedium)),
            if (waiting + photos > 0)
              TextButton(
                onPressed: kept.sending.isNotEmpty ? null : ref.read(waitingEntriesProvider.notifier).sendNow,
                child: const Text('Send now'),
              ),
            TextButton(
              onPressed: () => Navigator.of(context, rootNavigator: true)
                  .push(MaterialPageRoute<void>(builder: (_) => const WaitingEntriesPage())),
              child: const Text('View'),
            ),
          ]),
        ),
      ),
    );
  }
}

/// The gate entries kept on this device: whether each has reached the server, and
/// what to do about it if not.
class WaitingEntriesPage extends ConsumerWidget {
  const WaitingEntriesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final kept = ref.watch(waitingEntriesProvider);
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Entries on this device')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(
                'Saved while the server did not answer. They are sent by themselves as soon as it does, '
                'also after the app was closed. Do not enter them again.',
                style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: 12),
              if (kept.mine.isEmpty && kept.others.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 48),
                  child: Text('Everything is on the server.', textAlign: TextAlign.center),
                ),
              for (final e in kept.mine)
                _EntryCard(key: ValueKey(e.id), entry: e, sending: kept.sending.contains(e.id)),
              for (final e in kept.others)
                Card(
                  margin: const EdgeInsets.only(bottom: 12),
                  child: ListTile(
                    leading: const Icon(Icons.person_outline),
                    title: Text(_title(e)),
                    subtitle: Text('Saved by ${e.userName}, ${AppDates.full.format(e.savedAt.toLocal())}. '
                        'It is sent when they sign in on this device.'),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

String _title(WaitingEntry e) {
  final invoices = e.request.invoiceEntries;
  return [
    if (e.request.vehicleNo.isNotEmpty) e.request.vehicleNo,
    invoices.length == 1 ? 'Invoice ${invoices.first.challanNo}' : '${invoices.length} invoices',
    if (e.request.vendorName.isNotEmpty) e.request.vendorName,
  ].join(' · ');
}

class _EntryCard extends ConsumerWidget {
  const _EntryCard({super.key, required this.entry, required this.sending});

  final WaitingEntry entry;
  final bool sending;

  ({IconData icon, Color color, String text}) _standing(ThemeData theme) {
    final e = entry;
    final green = Colors.green.shade700;
    switch (e.status) {
      case WaitingStatus.waiting:
        return (
          icon: Icons.cloud_upload_outlined,
          color: _amber,
          text: sending
              ? 'Sending…'
              : 'Waiting to be sent. ${e.problem == null ? 'The server did not answer.' : 'The server has a problem: ${e.problem}'}',
        );
      case WaitingStatus.refused:
        return (icon: Icons.error_outline, color: theme.colorScheme.error, text: 'Not saved. ${e.problem ?? ''}');
      case WaitingStatus.held:
        return (
          icon: Icons.approval_outlined,
          color: _amber,
          text: 'Blocked material: sent to the admin for approval. It gets its count sheet number when approved.'
              '${e.sheetNo == null ? '' : ' Do not use ${e.sheetNo} for this vehicle.'}',
        );
      case WaitingStatus.sent:
        final no = e.savedSheetNo;
        return (
          icon: Icons.cloud_done_outlined,
          color: green,
          text: 'Saved as ${e.entryNo ?? 'gate entry'}.'
              '${no == null ? '' : ' Count Sheet No. $no.'}'
              '${no != null && e.sheetNo != null && e.sheetNo != no ? ' ${e.sheetNo} was already used: write $no on the paper.' : ''}',
        );
    }
  }

  Future<void> _remove(BuildContext context, WidgetRef ref) async {
    final repository = ref.read(gateEntryRepositoryProvider);
    final entries = ref.read(waitingEntriesProvider.notifier);
    final sure = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remove this entry?'),
        content: Text('${_title(entry)}\n\nThe server did not take it. Removed here, it is gone.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Keep it')),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Remove')),
        ],
      ),
    );
    if (sure != true) return;
    await entries.remove(entry);
    final sheet = entry.request.countSheetId;
    if (sheet != null) await repository.giveBackCountSheet(sheet);
  }

  Future<void> _printPass() => gatePassPdfService.printGatePassFromFields(
        gatePassNo: entry.entryNo ?? entry.entryId!,
        isInward: entry.request.gateMovement == 'in',
        entryDate: entry.gateTimestamp,
        vendorName: entry.request.vendorName,
        challanNo: entry.request.invoiceEntries.first.challanNo,
        vehicleNo: entry.request.vehicleNo,
        lrNumber: entry.request.lrNumber,
        countSheetNo: entry.savedSheetNo,
        items: [
          for (final i in entry.request.invoiceEntries)
            GatePassItemInfo(
                materialCode: i.partNumber, poNumber: i.poNumber, challanQty: i.quantity, uom: i.uom, challanNo: i.challanNo),
        ],
      );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final standing = _standing(theme);
    final entries = ref.read(waitingEntriesProvider.notifier);
    final sheet = entry.savedSheetNo;
    final note = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(_title(entry), style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
          Text(
            '${entry.request.gateMovement == 'in' ? 'Gate In' : 'Gate Out'}, '
            'saved ${AppDates.full.format(entry.savedAt.toLocal())}'
            '${entry.isWaiting && entry.sheetNo != null ? ', Count Sheet No. ${entry.sheetNo}' : ''}',
            style: note,
          ),
          const SizedBox(height: 8),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(standing.icon, size: 20, color: standing.color),
            const SizedBox(width: 8),
            Expanded(
              child: Text(standing.text,
                  style: theme.textTheme.bodyMedium?.copyWith(color: standing.color, fontWeight: FontWeight.w600)),
            ),
          ]),
          if (entry.status == WaitingStatus.refused && entry.unanswered > 0)
            Text(
              'It was sent before without an answer. If the entry named above is this vehicle, it arrived then: remove it here.',
              style: note,
            ),
          if (entry.isWaiting)
            Text('It has no gate entry number yet. The gate pass can be printed once it is sent.', style: note),
          if (!entry.isWaiting && entry.hasWork) Text('Its photo is still waiting to be sent.', style: note),
          if (entry.photoProblem != null)
            Text('Its photo is missing. ${entry.photoProblem} Add it to the gate entry once that is saved.', style: note),
          const SizedBox(height: 4),
          Wrap(spacing: 8, children: [
            if (entry.hasWork)
              TextButton(onPressed: sending ? null : entries.sendNow, child: const Text('Send now')),
            if (entry.status == WaitingStatus.refused) ...[
              FilledButton(
                onPressed: () => Navigator.of(context)
                    .push(MaterialPageRoute<void>(builder: (_) => GateEntryFormPage(refused: entry))),
                child: const Text('Correct'),
              ),
              TextButton(onPressed: () => _remove(context, ref), child: const Text('Remove')),
            ],
            if (entry.status == WaitingStatus.sent) ...[
              TextButton(onPressed: _printPass, child: const Text('Print gate pass')),
              if (sheet != null)
                TextButton(
                    onPressed: () => printCountSheet(context, ref, sheet), child: const Text('Print count sheet')),
            ],
            if (!entry.hasWork && entry.status != WaitingStatus.refused)
              TextButton(onPressed: () => entries.remove(entry), child: const Text('Done')),
          ]),
        ]),
      ),
    );
  }
}
