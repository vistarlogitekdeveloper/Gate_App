import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/ui/responsive.dart';
import '../../../core/ui/widgets/logout_action.dart';
import '../../../core/ui/widgets/ribbon.dart';
import '../../../core/ui/widgets/section_header.dart';
import '../../../core/ui/widgets/skeleton_loader.dart';
import '../../../core/ui/widgets/vistar_card.dart';
import '../../stock/presentation/stock_widgets.dart' show StockMessage;
import '../data/supervisor_repository.dart';
import '../domain/supervisor_models.dart';
import 'supervisor_sheet_page.dart';
import '../../../core/ui/formatters.dart';
import '../../../core/ui/widgets/updated_ago.dart';

final supervisorTime = AppDates.short;

/// Supervisor: count sheets of vehicles that came in. Open one to dock it in
/// and out and to Accept or Hold each invoice.
class SupervisorScreen extends ConsumerStatefulWidget {
  const SupervisorScreen({super.key});

  @override
  ConsumerState<SupervisorScreen> createState() => _SupervisorScreenState();
}

class _SupervisorScreenState extends ConsumerState<SupervisorScreen> {
  static const _pageSize = 20;

  final _searchCtrl = TextEditingController();
  Timer? _debounce;
  Timer? _autoRefresh;
  DateTime? _loadedAt;
  String _search = '';
  bool _open = true;
  bool _loading = true;
  bool _loadingMore = false;
  String? _error;
  List<SupervisorSheet> _sheets = const [];
  int _page = 1;
  int _pages = 0;
  int _total = 0;
  int _seq = 0;

  @override
  void initState() {
    super.initState();
    _load();
    // Others dock and check vehicles too: keep the list current, like
    // Vehicles at Gate. Skipped while a sheet is open or more pages are shown.
    _autoRefresh = Timer.periodic(const Duration(seconds: 30), (_) {
      if (!mounted || _loading || _loadingMore || _page > 1) return;
      if (!(ModalRoute.of(context)?.isCurrent ?? true)) return;
      _load(quiet: true);
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _autoRefresh?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load({bool quiet = false}) async {
    final seq = ++_seq;
    if (!quiet) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final p = await ref.read(supervisorRepositoryProvider).list(open: _open, search: _search, limit: _pageSize);
      if (!mounted || seq != _seq) return;
      setState(() {
        _sheets = p.sheets;
        _page = p.page;
        _pages = p.totalPages;
        _total = p.total;
        _loading = false;
        _error = null;
        _loadedAt = DateTime.now();
      });
    } catch (e) {
      if (!mounted || seq != _seq) return;
      setState(() {
        _loading = false;
        if (!quiet) _error = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || _page >= _pages) return;
    setState(() => _loadingMore = true);
    try {
      final p = await ref
          .read(supervisorRepositoryProvider)
          .list(open: _open, search: _search, page: _page + 1, limit: _pageSize);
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
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => SupervisorSheetPage(countSheetNo: no)));
    if (mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    final mob = isMobile(context);
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: const Row(children: [RibbonAccentBar(height: 22), SizedBox(width: 10), Flexible(child: Text('Dock & Check'))]),
        actions: [
          IconButton(tooltip: 'Refresh', onPressed: _loading ? null : () => _load(), icon: const Icon(Icons.refresh_outlined)),
          if (mob) const LogoutAction(),
          const SizedBox(width: 8),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => _load(),
        child: ListView(
          padding: EdgeInsets.fromLTRB(mob ? 16 : 24, 16, mob ? 16 : 24, mob ? 96 : 24),
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            PageSummary(
              text: '$_total count sheet${_total == 1 ? '' : 's'}${_open ? ' with work left' : ''}. '
                  'Open one to dock the vehicle in / out and accept or hold its invoices.',
              trailing: mob ? null : UpdatedAgo(at: _loadedAt),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _searchCtrl,
              onChanged: _onSearch,
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Search count sheet, vehicle, vendor, invoice…',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 10),
            Wrap(spacing: 8, children: [
              ChoiceChip(
                label: const Text('Work left'),
                selected: _open,
                onSelected: (_) {
                  setState(() => _open = true);
                  _load();
                },
              ),
              ChoiceChip(
                label: const Text('All'),
                selected: !_open,
                onSelected: (_) {
                  setState(() => _open = false);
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
                action: TextButton(onPressed: () => _load(), child: const Text('Try again')),
              )
            else if (_sheets.isEmpty)
              StockMessage(
                icon: Icons.fact_check_outlined,
                text: _search.isNotEmpty
                    ? 'No count sheet matches "$_search".'
                    : _open
                        ? 'Nothing waiting: every count sheet is checked and docked out.'
                        : 'No count sheets yet.',
              )
            else ...[
              if (_loading) const LinearProgressIndicator(minHeight: 2),
              for (final s in _sheets)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: SupervisorSheetCard(sheet: s, onTap: () => _openSheet(s.countSheetNo)),
                ),
              if (_page < _pages)
                Center(
                  child: TextButton.icon(
                    onPressed: _loadingMore ? null : _loadMore,
                    icon: const Icon(Icons.expand_more_outlined),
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

/// A small coloured label: "2 accepted", "Docked in 10:30".
class SupervisorChip extends StatelessWidget {
  const SupervisorChip({super.key, required this.text, required this.color, this.icon});
  final String text;
  final Color color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null) ...[Icon(icon, size: 16, color: color), const SizedBox(width: 4)],
          Text(text, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: color)),
        ]),
      );
}

const supervisorGreen = Color(0xFF2E7D32);
const supervisorOrange = Color(0xFFE65100);
const supervisorBlue = Color(0xFF1565C0);

/// Dock state of a sheet as a chip.
Widget dockChip(SupervisorSheet s) {
  if (s.dockOutAt != null) {
    return SupervisorChip(
        text: 'Docked out ${supervisorTime.format(s.dockOutAt!)}', color: Colors.blueGrey, icon: Icons.logout_outlined);
  }
  if (s.dockInAt != null) {
    return SupervisorChip(
        text: 'At dock${s.dockNo != null ? ' ${s.dockNo}' : ''} since ${supervisorTime.format(s.dockInAt!)}',
        color: supervisorBlue,
        icon: Icons.login_outlined);
  }
  if (s.gone) return const SupervisorChip(text: 'Gone out of gate', color: Colors.grey, icon: Icons.exit_to_app_outlined);
  return const SupervisorChip(text: 'Not docked yet', color: supervisorOrange, icon: Icons.schedule_outlined);
}

class SupervisorSheetCard extends StatelessWidget {
  const SupervisorSheetCard({super.key, required this.sheet, required this.onTap});
  final SupervisorSheet sheet;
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
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Icon(Icons.fact_check_outlined, color: theme.colorScheme.primary, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text('Count Sheet ${s.countSheetNo}',
                    style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
              ),
              const Icon(Icons.chevron_right_outlined),
            ]),
            Text(
              [
                if (s.vehicleNo != null) s.vehicleNo!,
                if (s.vendors != null) s.vendors!,
                if (s.gateInAt != null) 'Gate in ${supervisorTime.format(s.gateInAt!)}',
              ].join(' · '),
              style: muted,
            ),
            const SizedBox(height: 8),
            Wrap(spacing: 6, runSpacing: 6, children: [
              dockChip(s),
              SupervisorChip(
                text: '${s.invoices} invoice${s.invoices == 1 ? '' : 's'}',
                color: theme.colorScheme.onSurfaceVariant,
              ),
              if (s.accepted > 0) SupervisorChip(text: '${s.accepted} accepted', color: supervisorGreen, icon: Icons.check_outlined),
              if (s.onHold > 0) SupervisorChip(text: '${s.onHold} on hold', color: Colors.red.shade700, icon: Icons.pause_outlined),
              if (s.pending > 0) SupervisorChip(text: '${s.pending} to check', color: supervisorOrange, icon: Icons.help_outline_outlined),
            ]),
          ],
        ),
      ),
    );
  }
}
