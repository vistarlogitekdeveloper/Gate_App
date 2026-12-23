import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/ui/responsive.dart';
import '../../../core/ui/widgets/vistar_card.dart';
import '../../stock/domain/stock_models.dart' show qtyLabel;
import '../data/put_away_repository.dart';
import '../domain/put_away_models.dart';
import 'put_away_page.dart';
import 'put_away_print.dart';

/// Put one invoice line away: pick suggested locations (bins holding this
/// material in the latest LX02) or type others, give each its qty (as much as
/// fits there), save, and print one sticker per location.
class PutAwayLinePage extends ConsumerStatefulWidget {
  const PutAwayLinePage({super.key, required this.line});
  final PutAwayLine line;

  @override
  ConsumerState<PutAwayLinePage> createState() => _PutAwayLinePageState();
}

class _Row {
  _Row(PlaceInput p)
      : input = p,
        location = TextEditingController(text: p.location),
        qty = TextEditingController(text: p.qty == null ? '' : qtyLabel(p.qty!));
  final PlaceInput input;
  final TextEditingController location;
  final TextEditingController qty;

  PlaceInput read() => input
    ..location = location.text
    ..qty = double.tryParse(qty.text.trim());

  void dispose() {
    location.dispose();
    qty.dispose();
  }
}

class _PutAwayLinePageState extends ConsumerState<PutAwayLinePage> {
  PutAwaySuggestions? _suggest;
  String? _suggestError;
  final List<_Row> _rows = [];
  bool _saving = false;
  String? _error;

  PutAwayLine get line => widget.line;

  @override
  void initState() {
    super.initState();
    _loadSuggestions();
  }

  @override
  void dispose() {
    for (final r in _rows) {
      r.dispose();
    }
    super.dispose();
  }

  Future<void> _loadSuggestions() async {
    final mat = line.materialCode;
    if (mat == null) {
      setState(() => _suggestError = 'This item has no material code: type the locations.');
      return;
    }
    try {
      final s = await ref.read(putAwayRepositoryProvider).suggestions(mat);
      if (mounted) setState(() => _suggest = s);
    } catch (e) {
      if (mounted) setState(() => _suggestError = e.toString().replaceFirst('Exception: ', ''));
    }
  }

  double get _entered => _rows.fold(0, (s, r) => s + (double.tryParse(r.qty.text.trim()) ?? 0));
  double get _left => line.balance - _entered;

  void _add({String location = '', bool suggested = false}) {
    final loc = location.trim().toUpperCase();
    if (loc.isNotEmpty && _rows.any((r) => r.location.text.trim().toUpperCase() == loc)) return;
    final left = _left;
    setState(() {
      _rows.add(_Row(PlaceInput(location: loc, qty: left > 0 ? left : null, suggested: suggested)));
      _error = null;
    });
  }

  void _removeRow(_Row r) => setState(() {
        _rows.remove(r);
        r.dispose();
      });

  Future<void> _save({required bool print}) async {
    final places = _rows.map((r) => r.read()).toList();
    final problem = checkPlaces(places, line.balance);
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final (ids, _) = await ref.read(putAwayRepositoryProvider).save(line, places);
      if (!mounted) return;
      if (print) await printPutAwayStickers(context, ref, ids);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final mob = isMobile(context);
    final s = _suggest;
    final picked = {for (final r in _rows) r.location.text.trim().toUpperCase()};
    final left = _left;
    return Scaffold(
      appBar: AppBar(title: Text('Put away ${line.title}')),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(_error!, style: TextStyle(color: theme.colorScheme.error, fontWeight: FontWeight.w700)),
              ),
            Row(children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: _saving || _rows.isEmpty ? null : () => _save(print: false),
                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                  child: const Text('Save'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: FilledButton.icon(
                  onPressed: _saving || _rows.isEmpty ? null : () => _save(print: true),
                  icon: _saving
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.print_outlined),
                  label: Text('Save & print ${_rows.length} sticker${_rows.length == 1 ? '' : 's'}'),
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                ),
              ),
            ]),
          ]),
        ),
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(mob ? 12 : 24, 12, mob ? 12 : 24, 24),
        children: [
          VistarCard(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(line.title, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
              Text(
                [
                  if (line.description != null) line.description!,
                  if (line.invoiceNo != null) 'Inv ${line.invoiceNo}',
                  if (line.poNumber != null) 'PO ${line.poNumber}',
                  'CS ${line.countSheetNo}',
                ].join(' · '),
                style: muted,
              ),
              const SizedBox(height: 6),
              PutAwayTotals(qty: line.qty, putAway: line.putAway, balance: line.balance, dense: true),
            ]),
          ),
          const SizedBox(height: 14),
          Text('Suggested locations', style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
          Text(
            s?.lx02At != null
                ? 'Bins holding ${line.materialCode} in the LX02 of ${putAwayTime.format(s!.lx02At!)}, most stock first. '
                    'LX02 does not know how much more fits: put what fits and type its qty.'
                : 'From the latest LX02 uploaded in QR Dispatch.',
            style: muted,
          ),
          const SizedBox(height: 8),
          if (s == null && _suggestError == null)
            const LinearProgressIndicator(minHeight: 2)
          else if (_suggestError != null)
            Text(_suggestError!, style: TextStyle(color: theme.colorScheme.error))
          else ...[
            if (s!.note != null) Padding(padding: const EdgeInsets.only(bottom: 6), child: Text(s.note!, style: muted)),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final loc in s.locations)
                ActionChip(
                  avatar: Icon(picked.contains(loc.location) ? Icons.check_outlined : Icons.add_outlined, size: 20),
                  label: Text('${loc.location}  ·  ${qtyLabel(loc.available)} in stock'
                      '${loc.storageType != null ? '  ·  ${loc.storageType}' : ''}'),
                  backgroundColor: loc.usable ? null : theme.colorScheme.surfaceContainerHighest,
                  onPressed: picked.contains(loc.location) ? null : () => _add(location: loc.location, suggested: true),
                ),
              for (final (loc, qty) in s.recent.where((r) => !s.locations.any((l) => l.location == r.$1)))
                ActionChip(
                  avatar: Icon(picked.contains(loc) ? Icons.check_outlined : Icons.history_outlined, size: 20),
                  label: Text('$loc  ·  ${qtyLabel(qty)} put here since the LX02'),
                  onPressed: picked.contains(loc) ? null : () => _add(location: loc, suggested: true),
                ),
            ]),
          ],
          const SizedBox(height: 18),
          Row(children: [
            Expanded(
              child: Text('Where it goes', style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
            ),
            Text(
              left >= 0 ? '${qtyLabel(left)} left' : '${qtyLabel(-left)} too many',
              style: TextStyle(fontWeight: FontWeight.w800, color: left < 0 ? theme.colorScheme.error : left == 0 ? putAwayGreen : putAwayOrange),
            ),
          ]),
          const SizedBox(height: 8),
          for (final r in _rows)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(children: [
                Expanded(
                  flex: 3,
                  child: TextField(
                    controller: r.location,
                    textCapitalization: TextCapitalization.characters,
                    inputFormatters: [UpperCaseTextFormatter()],
                    onChanged: (_) => setState(() => r.input.suggested = false),
                    decoration: const InputDecoration(labelText: 'Location', border: OutlineInputBorder(), isDense: true),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 2,
                  child: TextField(
                    controller: r.qty,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      labelText: 'Qty',
                      suffixText: line.uom,
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
                IconButton(tooltip: 'Remove', onPressed: () => _removeRow(r), icon: const Icon(Icons.close_outlined)),
              ]),
            ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => _add(),
              icon: const Icon(Icons.add_location_alt_outlined),
              label: const Text('Type a location'),
            ),
          ),
        ],
      ),
    );
  }
}

/// Location codes are upper case.
class UpperCaseTextFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) =>
      newValue.copyWith(text: newValue.text.toUpperCase());
}
