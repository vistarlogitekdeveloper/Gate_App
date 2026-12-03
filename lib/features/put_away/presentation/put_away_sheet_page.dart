import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/auth/session_controller.dart';
import '../../../core/auth/session_state.dart';
import '../../../core/auth/user_role.dart';
import '../../../core/ui/responsive.dart';
import '../../../core/ui/widgets/vistar_card.dart';
import '../../stock/domain/stock_models.dart' show qtyLabel;
import '../../gate_entry/presentation/count_sheet_print.dart';
import '../../stock/presentation/stock_widgets.dart' show StockMessage;
import '../data/put_away_repository.dart';
import '../domain/put_away_models.dart';
import 'put_away_line_page.dart';
import 'put_away_page.dart';
import 'put_away_print.dart';

/// One count sheet's accepted lines: what is left, where it went, its stickers.
class PutAwaySheetPage extends ConsumerStatefulWidget {
  const PutAwaySheetPage({super.key, required this.countSheetNo});
  final String countSheetNo;

  @override
  ConsumerState<PutAwaySheetPage> createState() => _PutAwaySheetPageState();
}

class _PutAwaySheetPageState extends ConsumerState<PutAwaySheetPage> {
  PutAwaySheetDetail? _sheet;
  String? _error;
  bool _loading = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final s = await ref.read(putAwayRepositoryProvider).sheet(widget.countSheetNo);
      if (mounted) setState(() => _sheet = s);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _putAway(PutAwayLine line) async {
    final changed = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => PutAwayLinePage(line: line)));
    if (changed == true && mounted) _load();
  }

  Future<void> _remove(PutAwayPlace p) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Remove ${p.location}?'),
        content: Text('${qtyLabel(p.qty)} goes back to "left to put away". '
            'Throw away its sticker (${p.shortCode}); it will no longer be accepted.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red.shade700),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    try {
      final s = await ref.read(putAwayRepositoryProvider).remove(p.id);
      if (mounted) setState(() => _sheet = s);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        behavior: SnackBarBehavior.floating,
        backgroundColor: Colors.redAccent,
        content: Text(e.toString().replaceFirst('Exception: ', '')),
      ));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _print(List<String> ids, {bool a4 = false}) async {
    if (await printPutAwayStickers(context, ref, ids, a4: a4) && mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionControllerProvider);
    final role = session is Authenticated ? session.role : null;
    final canAct = role == UserRole.putAway || role == UserRole.admin;
    final s = _sheet;
    final mob = isMobile(context);
    final allIds = [for (final l in s?.lines ?? const <PutAwayLine>[]) for (final p in l.locations) p.id];
    return Scaffold(
      appBar: AppBar(
        title: Text('Count Sheet ${widget.countSheetNo}'),
        actions: [
          // The count sheet itself (Receipt and Put Away Sheet): suggested
          // LX02 bins until put away, then the actual locations.
          PopupMenuButton<String>(
            tooltip: 'Count sheet',
            icon: const Icon(Icons.description_outlined),
            onSelected: (v) => switch (v) {
              'excel' => downloadCountSheetExcel(context, ref, widget.countSheetNo),
              'print' => printCountSheet(context, ref, widget.countSheetNo),
              _ => viewCountSheet(context, ref, widget.countSheetNo),
            },
            itemBuilder: (_) => const [
              PopupMenuItem(
                value: 'view',
                child: ListTile(
                    dense: true, leading: Icon(Icons.picture_as_pdf_outlined), title: Text('View count sheet (PDF)')),
              ),
              PopupMenuItem(
                value: 'excel',
                child: ListTile(
                    dense: true, leading: Icon(Icons.table_view_outlined), title: Text('Download count sheet (Excel)')),
              ),
              PopupMenuItem(
                value: 'print',
                child: ListTile(dense: true, leading: Icon(Icons.print_outlined), title: Text('Print count sheet')),
              ),
            ],
          ),
          if (canAct && allIds.isNotEmpty)
            PopupMenuButton<String>(
              tooltip: 'Print every sticker',
              icon: const Icon(Icons.print_outlined),
              onSelected: (v) => _print(allIds, a4: v == 'a4'),
              itemBuilder: (_) => [
                PopupMenuItem(value: 'thermal', child: Text('Print all ${allIds.length} stickers (label printer)')),
                const PopupMenuItem(value: 'a4', child: Text('Print all on A4 sheets')),
              ],
            ),
          IconButton(tooltip: 'Refresh', onPressed: _loading ? null : _load, icon: const Icon(Icons.refresh_rounded)),
        ],
      ),
      body: s == null
          ? (_loading
              ? const Center(child: CircularProgressIndicator())
              : StockMessage(
                  icon: Icons.error_outline,
                  color: Theme.of(context).colorScheme.error,
                  text: _error ?? 'Not found.',
                  action: TextButton(onPressed: _load, child: const Text('Try again')),
                ))
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: EdgeInsets.fromLTRB(mob ? 12 : 24, 12, mob ? 12 : 24, 32),
                children: [
                  if (_busy || _loading) const LinearProgressIndicator(minHeight: 2),
                  PutAwayTotals(qty: s.qty, putAway: s.putAway, balance: s.balance),
                  if (s.onHold + s.pending > 0)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        [
                          if (s.onHold > 0) '${s.onHold} invoice${s.onHold == 1 ? '' : 's'} on hold',
                          if (s.pending > 0) '${s.pending} not checked by the supervisor yet',
                        ].join(' · '),
                        style: const TextStyle(color: putAwayOrange, fontWeight: FontWeight.w700),
                      ),
                    ),
                  const SizedBox(height: 12),
                  if (s.lines.isEmpty)
                    const StockMessage(
                      icon: Icons.hourglass_empty_rounded,
                      text: 'No invoice of this count sheet is accepted yet.',
                    ),
                  for (final l in s.lines)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: _LineCard(
                        line: l,
                        canAct: canAct && !_busy,
                        onPutAway: () => _putAway(l),
                        onPrint: (ids) => _print(ids),
                        onRemove: _remove,
                      ),
                    ),
                ],
              ),
            ),
    );
  }
}

class _LineCard extends StatelessWidget {
  const _LineCard({
    required this.line,
    required this.canAct,
    required this.onPutAway,
    required this.onPrint,
    required this.onRemove,
  });
  final PutAwayLine line;
  final bool canAct;
  final VoidCallback onPutAway;
  final void Function(List<String> ids) onPrint;
  final void Function(PutAwayPlace) onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final l = line;
    return VistarCard(
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(l.title, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800))),
          if (l.done) const Icon(Icons.check_circle_rounded, color: putAwayGreen),
        ]),
        Text(
          [
            if (l.description != null) l.description!,
            if (l.invoiceNo != null) 'Inv ${l.invoiceNo}',
            if (l.poNumber != null) 'PO ${l.poNumber}',
          ].join(' · '),
          style: muted,
        ),
        const SizedBox(height: 6),
        PutAwayTotals(qty: l.qty, putAway: l.putAway, balance: l.balance, dense: true),
        if (l.locations.isNotEmpty) ...[
          const Divider(height: 18),
          for (final p in l.locations)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(children: [
                const Icon(Icons.place_outlined, size: 18),
                const SizedBox(width: 6),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${p.location}  ·  ${qtyLabel(p.qty)}', style: const TextStyle(fontWeight: FontWeight.w700)),
                    Text(
                      [
                        'Box ${p.seq}/${p.of}',
                        'code ${p.shortCode}',
                        p.printCount == 0 ? 'not printed' : 'printed ${p.printCount}×',
                        if (p.used) 'on challan ${p.usedRef ?? ''}'.trim(),
                      ].join(' · '),
                      style: muted?.copyWith(color: p.printCount == 0 ? putAwayOrange : null),
                    ),
                  ]),
                ),
                if (canAct) ...[
                  IconButton(
                    tooltip: p.printCount == 0 ? 'Print sticker' : 'Print again',
                    icon: const Icon(Icons.print_outlined),
                    onPressed: () => onPrint([p.id]),
                  ),
                  IconButton(
                    tooltip: p.used ? 'On a delivery challan' : 'Remove',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: p.used ? null : () => onRemove(p),
                  ),
                ],
              ]),
            ),
        ],
        if (canAct && !l.done) ...[
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: onPutAway,
              icon: const Icon(Icons.move_to_inbox_rounded),
              label: Text('Put away ${qtyLabel(l.balance)}'),
            ),
          ),
        ],
      ]),
    );
  }
}
