import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/ui/responsive.dart';
import '../../../core/ui/widgets/vistar_card.dart';
import '../data/stock_repository.dart';
import '../domain/stock_models.dart';
import 'label_scanner.dart';
import 'stock_widgets.dart';

/// Scan in: every piece of one invoice line, while unloading. Progress
/// "7 / 10"; a wrong scan can be taken back. Pops true when anything changed.
class ScanInPage extends ConsumerStatefulWidget {
  const ScanInPage({super.key, required this.line});
  final StockLine line;

  @override
  ConsumerState<ScanInPage> createState() => _ScanInPageState();
}

class _ScanInPageState extends ConsumerState<ScanInPage> {
  List<StockSerial> _labels = const [];
  bool _loading = true;
  bool _changed = false;
  String? _message;
  bool _messageOk = true;

  StockLine get l => widget.line;
  int get _pieces => l.pieces;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final labels = await ref.read(stockRepositoryProvider).serials(l);
      if (mounted) {
        setState(() {
          _labels = labels;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _say(e.toString().replaceFirst('Exception: ', ''), ok: false);
        });
      }
    }
  }

  void _say(String text, {required bool ok}) {
    _message = text;
    _messageOk = ok;
  }

  Future<void> _onLabel(String label, {required bool typed}) async {
    if (_labels.length >= _pieces) {
      labelFeedback(ok: false);
      setState(() => _say('All $_pieces pieces are already scanned.', ok: false));
      return;
    }
    try {
      final r = await ref.read(stockRepositoryProvider).scanIn(l, label, typed: typed);
      labelFeedback(ok: true);
      _changed = true;
      if (!mounted) return;
      setState(() => _say('${r.serial} scanned in · ${r.scanned} / ${r.pieces}', ok: true));
      await _load();
    } catch (e) {
      labelFeedback(ok: false);
      if (mounted) setState(() => _say(e.toString().replaceFirst('Exception: ', ''), ok: false));
    }
  }

  Future<void> _remove(StockSerial s) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Remove ${s.serial}?'),
        content: const Text('Use this for a label scanned by mistake. The piece no longer counts as scanned.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Remove')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await ref.read(stockRepositoryProvider).removeScan(s.id);
      _changed = true;
      if (mounted) setState(() => _say('${s.serial} removed', ok: true));
      await _load();
    } catch (e) {
      if (mounted) setState(() => _say(e.toString().replaceFirst('Exception: ', ''), ok: false));
    }
  }

  @override
  Widget build(BuildContext context) {
    final mob = isMobile(context);
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final done = _labels.length;
    final left = (_pieces - done).clamp(0, _pieces);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.of(context).pop(_changed);
      },
      child: Scaffold(
        appBar: AppBar(title: Text('Scan in · ${l.title}')),
        body: ListView(
          padding: EdgeInsets.fromLTRB(mob ? 12 : 24, 12, mob ? 12 : 24, 32),
          children: [
            VistarCard(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Count sheet ${l.countSheetNo} · Inv ${l.invoiceNo}'
                      '${l.poNumber != null && l.materialCode != null ? ' · PO ${l.poNumber}' : ''}', style: muted),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Text('$done / $_pieces',
                          style: theme.textTheme.headlineSmall?.copyWith(
                              fontWeight: FontWeight.w900, color: left == 0 ? stockGreen : theme.colorScheme.primary)),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(left == 0 ? 'All pieces scanned' : '$left more to scan',
                            style: TextStyle(fontWeight: FontWeight.w700, color: left == 0 ? stockGreen : null)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: LinearProgressIndicator(value: _pieces == 0 ? 0 : done / _pieces, minHeight: 8),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            if (left > 0) LabelScanner(onLabel: _onLabel),
            if (_message != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: (_messageOk ? stockGreen : theme.colorScheme.error).withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(children: [
                    Icon(_messageOk ? Icons.check_circle_outlined : Icons.error_outlined,
                        color: _messageOk ? stockGreen : theme.colorScheme.error),
                    const SizedBox(width: 8),
                    Expanded(child: Text(_message!, style: const TextStyle(fontWeight: FontWeight.w600))),
                  ]),
                ),
              ),
            const SizedBox(height: 16),
            Text('Scanned labels ($done)', style: theme.textTheme.titleSmall),
            const SizedBox(height: 8),
            if (_loading)
              const Center(child: Padding(padding: EdgeInsets.all(16), child: CircularProgressIndicator()))
            else if (_labels.isEmpty)
              Text('None yet. Scan the label on each piece.', style: muted)
            else
              for (final s in _labels)
                Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    dense: true,
                    leading: Icon(s.inStock ? Icons.inventory_2_outlined : Icons.outbox_outlined,
                        color: s.inStock ? stockGreen : stockBlue),
                    title: Text(s.serial, style: const TextStyle(fontWeight: FontWeight.w700, letterSpacing: 0.5)),
                    subtitle: Text([
                      if (s.scannedAt != null) stockDateTime.format(s.scannedAt!),
                      if (s.scannedBy != null) 'by ${s.scannedBy}',
                      if (s.scannedHow == 'typed') 'typed',
                      if (!s.inStock) 'dispatched${s.outGateEntryNo == null ? '' : ' (${s.outGateEntryNo})'}',
                    ].join(' · ')),
                    trailing: s.inStock
                        ? IconButton(
                            tooltip: 'Remove (scanned by mistake)',
                            icon: const Icon(Icons.delete_outline_outlined),
                            onPressed: () => _remove(s),
                          )
                        : null,
                  ),
                ),
          ],
        ),
      ),
    );
  }
}
