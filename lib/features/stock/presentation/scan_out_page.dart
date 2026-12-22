import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/ui/responsive.dart';
import '../../../core/ui/widgets/vistar_card.dart';
import '../data/stock_repository.dart';
import '../domain/stock_models.dart';
import 'label_scanner.dart';
import 'stock_widgets.dart';

/// Scan out: the labels of the pieces going on this dispatch, for one line.
/// Each label is checked at once: in stock, and came in on this very line.
/// Pops the labels (the server checks them again when the dispatch is saved).
class ScanOutPage extends ConsumerStatefulWidget {
  const ScanOutPage({super.key, required this.line, this.already = const []});
  final StockLine line;
  final List<String> already;

  @override
  ConsumerState<ScanOutPage> createState() => _ScanOutPageState();
}

class _ScanOutPageState extends ConsumerState<ScanOutPage> {
  late final List<String> _labels = [...widget.already];
  String? _message;
  bool _messageOk = true;

  StockLine get l => widget.line;

  /// Why this label cannot go on this line, or null when it can.
  String? _problem(String label, List<StockSerial> history) {
    if (history.isEmpty) return '$label was never scanned in.';
    final inStock = history.where((h) => h.inStock).toList();
    if (inStock.isEmpty) {
      final last = history.first;
      return '$label has already been dispatched${last.outGateEntryNo == null ? '' : ' (Gate Out ${last.outGateEntryNo})'}.';
    }
    final h = inStock.first;
    if (!h.isOn(l)) {
      return '$label came in on count sheet ${h.countSheetNo} (${h.materialCode ?? h.poNumber ?? 'another item'}, '
          'invoice ${h.invoiceNo}), not on this item.';
    }
    return null;
  }

  Future<void> _onLabel(String label, {required bool typed}) async {
    if (_labels.contains(label)) {
      labelFeedback(ok: false);
      setState(() => _say('$label is already on this dispatch.', ok: false));
      return;
    }
    if (_labels.length >= l.inStock) {
      labelFeedback(ok: false);
      setState(() => _say('Only ${l.inStock} piece${l.inStock == 1 ? '' : 's'} of this item are in stock.', ok: false));
      return;
    }
    try {
      final history = await ref.read(stockRepositoryProvider).lookup(label);
      final problem = _problem(label, history);
      if (!mounted) return;
      if (problem != null) {
        labelFeedback(ok: false);
        setState(() => _say(problem, ok: false));
        return;
      }
      labelFeedback(ok: true);
      setState(() {
        _labels.insert(0, label);
        _say('$label added · ${_labels.length}', ok: true);
      });
    } catch (e) {
      labelFeedback(ok: false);
      if (mounted) setState(() => _say(e.toString().replaceFirst('Exception: ', ''), ok: false));
    }
  }

  void _say(String text, {required bool ok}) {
    _message = text;
    _messageOk = ok;
  }

  @override
  Widget build(BuildContext context) {
    final mob = isMobile(context);
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    return Scaffold(
      appBar: AppBar(
        title: Text('Scan out · ${l.title}'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: FilledButton.icon(
              onPressed: () => Navigator.of(context).pop(List<String>.from(_labels)),
              icon: const Icon(Icons.check_outlined),
              label: Text('Done (${_labels.length})'),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(mob ? 12 : 24, 12, mob ? 12 : 24, 32),
        children: [
          VistarCard(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Count sheet ${l.countSheetNo} · Inv ${l.invoiceNo}', style: muted),
                const SizedBox(height: 4),
                Text('${_labels.length} scanned · ${l.inStock} in stock',
                    style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w900, color: theme.colorScheme.primary)),
                Text('Scan the label of every piece going on this vehicle.', style: muted),
              ],
            ),
          ),
          const SizedBox(height: 12),
          LabelScanner(onLabel: _onLabel),
          if (_message != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Container(
                padding: const EdgeInsets.all(10),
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
          Text('On this dispatch (${_labels.length})', style: theme.textTheme.titleSmall),
          const SizedBox(height: 6),
          if (_labels.isEmpty)
            Text('None yet.', style: muted)
          else
            for (final s in _labels)
              Card(
                margin: const EdgeInsets.only(bottom: 6),
                child: ListTile(
                  dense: true,
                  leading: const Icon(Icons.outbox_outlined, color: stockBlue),
                  title: Text(s, style: const TextStyle(fontWeight: FontWeight.w700, letterSpacing: 0.5)),
                  trailing: IconButton(
                    tooltip: 'Leave this piece out',
                    icon: const Icon(Icons.close_outlined),
                    onPressed: () => setState(() => _labels.remove(s)),
                  ),
                ),
              ),
        ],
      ),
    );
  }
}
