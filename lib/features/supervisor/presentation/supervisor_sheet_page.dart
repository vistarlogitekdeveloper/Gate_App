import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/auth/session_controller.dart';
import '../../../core/auth/session_state.dart';
import '../../../core/auth/user_role.dart';
import '../../../core/ui/responsive.dart';
import '../../../core/ui/widgets/vistar_card.dart';
import '../../stock/domain/stock_models.dart' show qtyLabel;
import '../../stock/presentation/stock_widgets.dart' show StockMessage;
import '../data/supervisor_repository.dart';
import '../domain/supervisor_models.dart';
import 'supervisor_page.dart';

/// One count sheet for the supervisor: Dock In / Dock Out for its vehicle, and
/// every invoice with its items to Accept or Hold.
class SupervisorSheetPage extends ConsumerStatefulWidget {
  const SupervisorSheetPage({super.key, required this.countSheetNo});
  final String countSheetNo;

  @override
  ConsumerState<SupervisorSheetPage> createState() => _SupervisorSheetPageState();
}

class _SupervisorSheetPageState extends ConsumerState<SupervisorSheetPage> {
  SupervisorSheet? _sheet;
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
      final s = await ref.read(supervisorRepositoryProvider).sheet(widget.countSheetNo);
      if (mounted) setState(() => _sheet = s);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _toast(String text, {bool error = false}) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      behavior: SnackBarBehavior.floating,
      backgroundColor: error ? Colors.redAccent : null,
      content: Text(text),
    ));
  }

  Future<void> _run(Future<SupervisorSheet> Function() fn, String done) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final s = await fn();
      if (!mounted) return;
      setState(() => _sheet = s);
      _toast(done);
    } catch (e) {
      if (mounted) _toast(e.toString().replaceFirst('Exception: ', ''), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _dockIn() async {
    final ctrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Dock in ${_sheet?.vehicleNo ?? 'the vehicle'}?'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('The time is taken now.'),
          const SizedBox(height: 12),
          TextField(
            controller: ctrl,
            autofocus: true,
            textCapitalization: TextCapitalization.characters,
            decoration: const InputDecoration(labelText: 'Dock (optional)', hintText: 'e.g. D3', border: OutlineInputBorder()),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Dock in')),
        ],
      ),
    );
    final dockNo = ctrl.text;
    ctrl.dispose();
    if (ok != true || !mounted) return;
    await _run(() => ref.read(supervisorRepositoryProvider).dockIn(widget.countSheetNo, dockNo: dockNo), 'Docked in');
  }

  Future<void> _dockOut() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Dock out ${_sheet?.vehicleNo ?? 'the vehicle'}?'),
        content: Text((_sheet?.pending ?? 0) > 0
            ? '${_sheet!.pending} invoice(s) are not checked yet. You can still check them after dock out.'
            : 'The time is taken now.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Dock out')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await _run(() => ref.read(supervisorRepositoryProvider).dockOut(widget.countSheetNo), 'Docked out');
  }

  Future<void> _accept(SupervisorInvoice inv) =>
      _run(() => ref.read(supervisorRepositoryProvider).check(inv.entryId, accept: true), 'Invoice ${inv.invoiceNo ?? ''} accepted');

  Future<void> _hold(SupervisorInvoice inv) async {
    final ctrl = TextEditingController(text: inv.status == InvoiceCheck.onHold ? inv.remark : '');
    final reason = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Hold invoice ${inv.invoiceNo ?? ''}?'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          maxLines: 3,
          maxLength: 500,
          decoration: const InputDecoration(
            labelText: 'Why is it on hold?',
            hintText: 'e.g. 2 boxes damaged, qty short',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red.shade700),
            onPressed: () {
              if (ctrl.text.trim().length < 3) return;
              Navigator.pop(ctx, ctrl.text.trim());
            },
            child: const Text('Hold'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (reason == null || !mounted) return;
    await _run(() => ref.read(supervisorRepositoryProvider).check(inv.entryId, accept: false, remark: reason),
        'Invoice ${inv.invoiceNo ?? ''} on hold');
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionControllerProvider);
    final role = session is Authenticated ? session.role : null;
    final canAct = role == UserRole.supervisor || role == UserRole.admin;
    final s = _sheet;
    final mob = isMobile(context);
    return Scaffold(
      appBar: AppBar(
        title: Text('Count Sheet ${widget.countSheetNo}'),
        actions: [IconButton(tooltip: 'Refresh', onPressed: _loading ? null : _load, icon: const Icon(Icons.refresh_rounded))],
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
                  _DockCard(sheet: s, canAct: canAct && !_busy, onDockIn: _dockIn, onDockOut: _dockOut),
                  const SizedBox(height: 12),
                  Text(
                    '${s.invoices} invoice${s.invoices == 1 ? '' : 's'} · ${s.accepted} accepted · ${s.onHold} on hold · ${s.pending} to check',
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 8),
                  for (final inv in s.lines)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: _InvoiceCard(
                        invoice: inv,
                        canAct: canAct && !_busy,
                        onAccept: () => _accept(inv),
                        onHold: () => _hold(inv),
                      ),
                    ),
                ],
              ),
            ),
    );
  }
}

class _DockCard extends StatelessWidget {
  const _DockCard({required this.sheet, required this.canAct, required this.onDockIn, required this.onDockOut});
  final SupervisorSheet sheet;
  final bool canAct;
  final VoidCallback onDockIn;
  final VoidCallback onDockOut;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final s = sheet;
    String at(DateTime? t, String? by) => t == null ? '—' : '${supervisorTime.format(t)}${by != null ? ' · $by' : ''}';
    return VistarCard(
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(Icons.local_shipping_outlined, color: theme.colorScheme.primary),
          const SizedBox(width: 8),
          Expanded(
            child: Text(s.vehicleNo ?? 'Vehicle', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
          ),
          dockChip(s),
        ]),
        if (s.vendors != null) Text(s.vendors!, style: muted),
        const SizedBox(height: 10),
        Wrap(spacing: 24, runSpacing: 6, children: [
          _kv(context, 'Gate in', at(s.gateInAt, null)),
          _kv(context, 'Dock in${s.dockNo != null ? ' (${s.dockNo})' : ''}', at(s.dockInAt, s.dockInBy)),
          _kv(context, 'Dock out', at(s.dockOutAt, s.dockOutBy)),
          if (s.gateOutAt != null) _kv(context, 'Gate out', at(s.gateOutAt, null)),
        ]),
        if (canAct && (s.canDockIn || s.canDockOut)) ...[
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: s.canDockIn
                ? FilledButton.icon(
                    onPressed: onDockIn,
                    icon: const Icon(Icons.login_rounded),
                    label: const Text('Dock In'),
                    style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(46)),
                  )
                : FilledButton.icon(
                    onPressed: onDockOut,
                    icon: const Icon(Icons.logout_rounded),
                    label: const Text('Dock Out'),
                    style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(46), backgroundColor: supervisorBlue),
                  ),
          ),
        ],
      ]),
    );
  }

  Widget _kv(BuildContext context, String k, String v) {
    final theme = Theme.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      Text(k, style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
      Text(v, style: const TextStyle(fontWeight: FontWeight.w700)),
    ]);
  }
}

class _InvoiceCard extends StatelessWidget {
  const _InvoiceCard({required this.invoice, required this.canAct, required this.onAccept, required this.onHold});
  final SupervisorInvoice invoice;
  final bool canAct;
  final VoidCallback onAccept;
  final VoidCallback onHold;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final inv = invoice;
    final (label, color, icon) = switch (inv.status) {
      InvoiceCheck.accepted => ('Accepted', supervisorGreen, Icons.check_circle_rounded),
      InvoiceCheck.onHold => ('On hold', Colors.red.shade700, Icons.pause_circle_rounded),
      InvoiceCheck.pending => ('To check', supervisorOrange, Icons.help_outline_rounded),
    };
    final locked = inv.putAway > 0;
    return VistarCard(
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Text('Invoice ${inv.invoiceNo ?? '—'}',
                style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
          ),
          SupervisorChip(text: label, color: color, icon: icon),
        ]),
        Text(
          [
            inv.gateEntryNo,
            if (inv.invoiceDate != null) inv.invoiceDate!,
            if (inv.vendorName != null) inv.vendorName!,
          ].join(' · '),
          style: muted,
        ),
        if (inv.status != InvoiceCheck.pending && inv.checkedBy != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              '${inv.status == InvoiceCheck.onHold && inv.remark != null ? '“${inv.remark}” · ' : ''}'
              '${inv.checkedBy}${inv.checkedAt != null ? ', ${supervisorTime.format(inv.checkedAt!)}' : ''}',
              style: muted?.copyWith(color: inv.status == InvoiceCheck.onHold ? Colors.red.shade700 : null),
            ),
          ),
        const Divider(height: 18),
        for (final it in inv.items)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(it.materialCode ?? '—', style: const TextStyle(fontWeight: FontWeight.w700)),
                  Text(
                    [if (it.description != null) it.description!, if (it.poNumber != null) 'PO ${it.poNumber}'].join(' · '),
                    style: muted,
                  ),
                ]),
              ),
              Text('${it.qty == null ? '—' : qtyLabel(it.qty!)}${it.uom != null ? ' ${it.uom}' : ''}',
                  style: const TextStyle(fontWeight: FontWeight.w800)),
            ]),
          ),
        if (locked)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text('${qtyLabel(inv.putAway)} already put away', style: muted?.copyWith(fontWeight: FontWeight.w700)),
          ),
        if (canAct) ...[
          const SizedBox(height: 10),
          Row(children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: locked ? null : onHold,
                icon: const Icon(Icons.pause_rounded),
                label: Text(inv.status == InvoiceCheck.onHold ? 'Change reason' : 'Hold'),
                style: OutlinedButton.styleFrom(foregroundColor: Colors.red.shade700),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton.icon(
                onPressed: inv.status == InvoiceCheck.accepted ? null : onAccept,
                icon: const Icon(Icons.check_rounded),
                label: const Text('Accept'),
                style: FilledButton.styleFrom(backgroundColor: supervisorGreen),
              ),
            ),
          ]),
        ],
      ]),
    );
  }
}
