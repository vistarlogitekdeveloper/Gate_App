import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/ui/responsive.dart';
import '../../../core/ui/widgets/logout_action.dart';
import '../../../core/ui/widgets/ribbon.dart';
import '../../../core/ui/widgets/section_header.dart';
import '../../../core/ui/widgets/skeleton_loader.dart';
import '../../../core/ui/widgets/vistar_card.dart';
import '../../stock/domain/stock_models.dart' show qtyLabel;
import '../../stock/presentation/stock_widgets.dart' show StockMessage;
import '../data/put_away_repository.dart';
import '../domain/put_away_models.dart';
import 'put_away_sheet_page.dart';

final putAwayTime = DateFormat('dd MMM, hh:mm a');
const putAwayGreen = Color(0xFF2E7D32);
const putAwayOrange = Color(0xFFE65100);

/// Put away: count sheets with invoices the supervisor accepted. Open one to
/// put each item's qty into locations and print the stickers.
class PutAwayScreen extends ConsumerStatefulWidget {
  const PutAwayScreen({super.key});

  @override
  ConsumerState<PutAwayScreen> createState() => _PutAwayScreenState();
}

class _PutAwayScreenState extends ConsumerState<PutAwayScreen> {
  static const _pageSize = 20;

  final _searchCtrl = TextEditingController();
  Timer? _debounce;
  String _search = '';
  String _view = 'open';
  bool _loading = true;
  bool _loadingMore = false;
  String? _error;
  List<PutAwaySheet> _sheets = const [];
  PutAwaySettings? _settings;
  int _page = 1;
  int _pages = 0;
  int _total = 0;
  int _seq = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final seq = ++_seq;
    setState(() {
      _loading = true;
      _error = null;
    });
    final repo = ref.read(putAwayRepositoryProvider);
    try {
      final results = await Future.wait([
        repo.list(view: _view, search: _search, limit: _pageSize),
        repo.settings().then<PutAwaySettings?>((s) => s, onError: (_) => null),
      ]);
      if (!mounted || seq != _seq) return;
      final p = results[0] as PutAwayPage;
      setState(() {
        _sheets = p.sheets;
        _page = p.page;
        _pages = p.totalPages;
        _total = p.total;
        _settings = results[1] as PutAwaySettings?;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || seq != _seq) return;
      setState(() {
        _loading = false;
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || _page >= _pages) return;
    setState(() => _loadingMore = true);
    try {
      final p = await ref
          .read(putAwayRepositoryProvider)
          .list(view: _view, search: _search, page: _page + 1, limit: _pageSize);
      if (!mounted) return;
      setState(() {
        _sheets = [..._sheets, ...p.sheets];
        _page = p.page;
        _pages = p.totalPages;
        _loadingMore = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  void _onSearch(String v) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () {
      if (!mounted) return;
      _search = v.trim();
      _load();
    });
  }

  Future<void> _openSheet(String no) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => PutAwaySheetPage(countSheetNo: no)));
    if (mounted) _load();
  }

  Future<void> _editQrdCode() async {
    final s = _settings;
    if (s == null) return;
    final ctrl = TextEditingController(text: s.qrdOrgCode);
    final code = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Locations come from'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('The QR Dispatch organisation whose LX02 upload suggests the locations. '
              'Leave empty to use the one with the same code as this organisation.'),
          const SizedBox(height: 12),
          TextField(
            controller: ctrl,
            textCapitalization: TextCapitalization.characters,
            decoration: const InputDecoration(labelText: 'QR Dispatch organisation code', border: OutlineInputBorder()),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text), child: const Text('Save')),
        ],
      ),
    );
    ctrl.dispose();
    if (code == null || !mounted) return;
    try {
      final next = await ref.read(putAwayRepositoryProvider).setQrdOrgCode(code);
      if (mounted) setState(() => _settings = next);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        behavior: SnackBarBehavior.floating,
        backgroundColor: Colors.redAccent,
        content: Text(e.toString().replaceFirst('Exception: ', '')),
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    final mob = isMobile(context);
    final s = _settings;
    final muted = Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: const Row(children: [RibbonAccentBar(height: 22), SizedBox(width: 10), Flexible(child: Text('Put Away'))]),
        actions: [
          if (s?.canManage ?? false)
            IconButton(tooltip: 'Where locations come from', onPressed: _editQrdCode, icon: const Icon(Icons.tune_rounded)),
          IconButton(tooltip: 'Refresh', onPressed: _loading ? null : _load, icon: const Icon(Icons.refresh_rounded)),
          if (mob) const LogoutAction(),
          const SizedBox(width: 8),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: EdgeInsets.fromLTRB(mob ? 16 : 24, 16, mob ? 16 : 24, mob ? 96 : 24),
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            SectionHeader(
              title: 'Put Away',
              subtitle: '$_total count sheet${_total == 1 ? '' : 's'}'
                  '${_view == 'open' ? ' with qty to put away' : _view == 'done' ? ' fully put away' : ''}. '
                  'Only invoices the supervisor accepted are shown.',
            ),
            if (s != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  s.lx02At != null
                      ? 'Locations from LX02 uploaded ${putAwayTime.format(s.lx02At!)}'
                          '${s.lx02File != null ? ' (${s.lx02File})' : ''} in QR Dispatch ${s.qrdOrgCode}.'
                      : s.qrdOrgFound
                          ? 'No LX02 uploaded in QR Dispatch ${s.qrdOrgCode} yet: type the locations.'
                          : 'No QR Dispatch organisation ${s.qrdOrgCode}: type the locations.',
                  style: muted,
                ),
              ),
            const SizedBox(height: 12),
            TextField(
              controller: _searchCtrl,
              onChanged: _onSearch,
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Search count sheet, invoice, vendor, vehicle, material…',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 10),
            Wrap(spacing: 8, children: [
              for (final (v, label) in const [('open', 'To put away'), ('done', 'Done'), ('all', 'All')])
                ChoiceChip(
                  label: Text(label),
                  selected: _view == v,
                  onSelected: (_) {
                    setState(() => _view = v);
                    _load();
                  },
                ),
            ]),
            const SizedBox(height: 16),
            if (_loading && _sheets.isEmpty)
              ...List.generate(
                3,
                (_) => const Padding(
                  padding: EdgeInsets.only(bottom: 12),
                  child: SkeletonLoader(width: double.infinity, height: 110),
                ),
              )
            else if (_error != null)
              StockMessage(
                icon: Icons.error_outline,
                color: Theme.of(context).colorScheme.error,
                text: _error!,
                action: TextButton(onPressed: _load, child: const Text('Try again')),
              )
            else if (_sheets.isEmpty)
              StockMessage(
                icon: Icons.shelves,
                text: _search.isNotEmpty
                    ? 'No count sheet matches "$_search".'
                    : _view == 'open'
                        ? 'Nothing to put away. Invoices appear here once the supervisor accepts them.'
                        : 'No count sheets here yet.',
              )
            else ...[
              if (_loading) const LinearProgressIndicator(minHeight: 2),
              for (final sh in _sheets)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: _SheetCard(sheet: sh, onTap: () => _openSheet(sh.countSheetNo)),
                ),
              if (_page < _pages)
                Center(
                  child: TextButton.icon(
                    onPressed: _loadingMore ? null : _loadMore,
                    icon: const Icon(Icons.expand_more_rounded),
                    label: const Text('Show more'),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _SheetCard extends StatelessWidget {
  const _SheetCard({required this.sheet, required this.onTap});
  final PutAwaySheet sheet;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final s = sheet;
    return VistarCard(
      padding: const EdgeInsets.all(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(Icons.shelves, color: theme.colorScheme.primary, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Text('Count Sheet ${s.countSheetNo}',
                  style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
            ),
            const Icon(Icons.chevron_right_rounded),
          ]),
          Text(
            [
              if (s.vehicleNo != null) s.vehicleNo!,
              if (s.vendors != null) s.vendors!,
              if (s.acceptedAt != null) 'Accepted ${putAwayTime.format(s.acceptedAt!)}',
            ].join(' · '),
            style: muted,
          ),
          const SizedBox(height: 6),
          PutAwayTotals(qty: s.qty, putAway: s.putAway, balance: s.balance),
          if (s.notAccepted > 0)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                '${s.notAccepted} more invoice${s.notAccepted == 1 ? '' : 's'} not accepted yet',
                style: muted?.copyWith(color: putAwayOrange, fontWeight: FontWeight.w700),
              ),
            ),
        ]),
      ),
    );
  }
}

/// "Qty 50 · Put away 10 · Left 40".
class PutAwayTotals extends StatelessWidget {
  const PutAwayTotals({super.key, required this.qty, required this.putAway, required this.balance, this.dense = false});
  final double qty;
  final double putAway;
  final double balance;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    Widget cell(String label, double v, Color c) => Padding(
          padding: const EdgeInsets.only(right: 14),
          child: Text.rich(TextSpan(children: [
            TextSpan(text: '$label ', style: TextStyle(color: muted, fontSize: dense ? 12 : 13)),
            TextSpan(text: qtyLabel(v), style: TextStyle(color: c, fontWeight: FontWeight.w800, fontSize: dense ? 13 : 15)),
          ])),
        );
    return Wrap(runSpacing: 4, children: [
      cell('Qty', qty, Theme.of(context).colorScheme.onSurface),
      cell('Put away', putAway, putAwayGreen),
      cell('Left', balance, balance > 0 ? putAwayOrange : muted),
    ]);
  }
}
