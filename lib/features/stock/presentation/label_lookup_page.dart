import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/ui/responsive.dart';
import '../../../core/ui/widgets/vistar_card.dart';
import '../data/stock_repository.dart';
import '../domain/stock_models.dart';
import 'label_scanner.dart';
import 'stock_widgets.dart';

/// Find a label: where the piece came in, and where it went.
class LabelLookupPage extends ConsumerStatefulWidget {
  const LabelLookupPage({super.key});

  @override
  ConsumerState<LabelLookupPage> createState() => _LabelLookupPageState();
}

class _LabelLookupPageState extends ConsumerState<LabelLookupPage> {
  String? _label;
  List<StockSerial>? _history;
  String? _error;

  Future<void> _onLabel(String label, {required bool typed}) async {
    try {
      final h = await ref.read(stockRepositoryProvider).lookup(label);
      if (!mounted) return;
      setState(() {
        _label = label;
        _history = h;
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    }
  }

  @override
  Widget build(BuildContext context) {
    final mob = isMobile(context);
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final h = _history;
    return Scaffold(
      appBar: AppBar(title: const Text('Find a label')),
      body: ListView(
        padding: EdgeInsets.fromLTRB(mob ? 12 : 24, 12, mob ? 12 : 24, 32),
        children: [
          LabelScanner(onLabel: _onLabel),
          const SizedBox(height: 16),
          if (_error != null) Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
          if (h != null && h.isEmpty)
            StockMessage(icon: Icons.help_outline_outlined, text: '$_label was never scanned in.'),
          if (h != null && h.isNotEmpty) ...[
            Text(_label!, style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w900, letterSpacing: 1)),
            const SizedBox(height: 8),
            for (final s in h)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: VistarCard(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        Icon(s.inStock ? Icons.inventory_2_outlined : Icons.outbox_outlined,
                            color: s.inStock ? stockGreen : stockBlue),
                        const SizedBox(width: 8),
                        Text(s.inStock ? 'In stock' : 'Dispatched',
                            style: TextStyle(fontWeight: FontWeight.w800, color: s.inStock ? stockGreen : stockBlue)),
                      ]),
                      const SizedBox(height: 6),
                      Text('Came in: count sheet ${s.countSheetNo} · Inv ${s.invoiceNo}'
                          '${s.vendorName == null ? '' : ' · ${s.vendorName}'}'),
                      Text([
                        s.materialCode ?? s.poNumber ?? 'Item',
                        if (s.scannedAt != null) 'scanned ${stockDateTime.format(s.scannedAt!)}',
                        if (s.scannedBy != null) 'by ${s.scannedBy}',
                      ].join(' · '), style: muted),
                      if (!s.inStock) ...[
                        const SizedBox(height: 6),
                        Text('Went out: ${s.outGateEntryNo ?? 'Gate Out entry'}'
                            '${s.dcNo == null ? '' : ' · DC ${s.dcNo}'}${s.partyName == null ? '' : ' · ${s.partyName}'}'),
                        Text([
                          if (s.dispatchedAt != null) 'dispatched ${stockDateTime.format(s.dispatchedAt!)}',
                          s.gatedOutAt == null ? 'vehicle not gated out yet' : 'gated out ${stockDateTime.format(s.gatedOutAt!)}',
                        ].join(' · '), style: muted),
                      ],
                    ],
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}
