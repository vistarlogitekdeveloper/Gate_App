// ignore_for_file: uri_does_not_exist, undefined_method

import 'package:data_table_2/data_table_2.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/auth/session_controller.dart';
import '../../../core/auth/session_state.dart';
import '../../../core/auth/user_role.dart';
import '../../../core/ui/responsive.dart';
import '../../../core/ui/widgets/skeleton_loader.dart';
import '../../../core/ui/widgets/status_chip.dart';
import '../../../core/ui/widgets/logout_action.dart';
import '../../gate_entry/presentation/gate_entry_detail_page.dart';
import '../domain/entities/reconciliation_item.dart';
import '../domain/reconciliation_period_filter.dart';
import 'controllers/reconciliation_security_controller.dart';
import '../../../core/ui/formatters.dart';

// Shared once-allocated DateFormat — constructing this is expensive and was
// happening per row inside the desktop table's .map().
final DateFormat _kListDateFormat = AppDates.full;

class ReconciliationSecurityView extends ConsumerStatefulWidget {
  const ReconciliationSecurityView({super.key});

  @override
  ConsumerState<ReconciliationSecurityView> createState() =>
      _ReconciliationSecurityViewState();
}

class _ReconciliationSecurityViewState
    extends ConsumerState<ReconciliationSecurityView> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(reconciliationSecurityControllerProvider.notifier).refresh();
    });
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionControllerProvider);
    final role = session is Authenticated ? session.role : null;
    if (role != UserRole.gateSecurity) {
      return const SizedBox.shrink();
    }

    final state = ref.watch(reconciliationSecurityControllerProvider);
    final filter = ref.watch(reconciliationFilterProvider);
    final isMob = isMobile(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Reconciliation Dashboard'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh),
            onPressed: () => ref
                .read(reconciliationSecurityControllerProvider.notifier)
                .refresh(),
          ),
          const LogoutAction(),
          const SizedBox(width: 8),
        ],
      ),
      body: state.isLoading && state.items.isEmpty
          ? _buildLoading(context, isMob)
          : RefreshIndicator(
              onRefresh: () async => ref
                  .read(reconciliationSecurityControllerProvider.notifier)
                  .refresh(),
              child: ListView(
                padding: const EdgeInsets.all(24),
                children: [
                  _buildFilterRow(context, ref, filter),
                  const SizedBox(height: 16),
                  _buildSummary(context, state.items, isMob),
                  const SizedBox(height: 16),
                  _buildExceptionBanner(context, state.items),
                  const SizedBox(height: 16),
                  if (state.error != null) ...[
                    _buildErrorBanner(context, state.error!),
                    const SizedBox(height: 12),
                  ],
                  state.items.isEmpty
                      ? _buildEmptyState(context)
                      : isMob
                          ? _buildMobileList(context, state.items)
                          : _buildDesktopTable(context, state.items),
                ],
              ),
            ),
    );
  }

  Widget _buildFilterRow(
      BuildContext context, WidgetRef ref, ReconciliationFilterState filter) {
    return Wrap(
      spacing: 12,
      runSpacing: 12,
      children: [
        for (final period in ReconciliationPeriodFilter.values)
          FilterChip(
            label: Text(period.label),
            selected:
                filter.hasExplicitSelection && filter.period == period,
            onSelected: (_) {
              ref.read(reconciliationFilterProvider.notifier).state =
                  ReconciliationFilterState(
                    period: period,
                    hasExplicitSelection: true,
                  );
              ref
                  .read(reconciliationSecurityControllerProvider.notifier)
                  .refresh();
            },
          ),
      ],
    );
  }

  Widget _buildSummary(
      BuildContext context, List<ReconciliationItem> items, bool isMob) {
    final matched = _countByStatus(items, 'matched');
    final unresolved = items.where((i) => !i.isResolved && i.isException).length;
    final resolved = items.where((i) => i.isResolved && i.isException).length;

    final cards = [
      _summaryCard(
          context, 'Matched', matched, Icons.check_circle, Colors.green),
      _summaryCard(context, 'Unresolved', unresolved, Icons.warning_amber_outlined,
          Colors.red),
      _summaryCard(
          context, 'Resolved', resolved, Icons.verified, Colors.blue),
    ];

    final cardHeight = isMob ? 60.0 : null;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: SizedBox(height: cardHeight, child: cards[0])),
        const SizedBox(width: 0),
        Expanded(child: SizedBox(height: cardHeight, child: cards[1])),
        const SizedBox(width: 0),
        Expanded(child: SizedBox(height: cardHeight, child: cards[2])),
      ],
    );
  }

  Widget _summaryCard(BuildContext context, String title, int value,
      IconData icon, Color color) {
    return Card(
      elevation: 0,
      margin: const EdgeInsets.all(2),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: Theme.of(context)
              .colorScheme
              .outlineVariant
              .withValues(alpha: 0.5),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(8.0),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(icon, color: color, size: 20),
              ),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w500,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    value.toString(),
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildExceptionBanner(
      BuildContext context, List<ReconciliationItem> items) {
    final exceptionCount = items.where((i) => i.isException && !i.isResolved).length;
    if (exceptionCount == 0) return const SizedBox.shrink();

    return Card(
      elevation: 0,
      color: Colors.red.withValues(alpha: 0.06),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: Colors.red.withValues(alpha: 0.2)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Row(
          children: [
            const Icon(Icons.warning_amber_outlined, color: Colors.red),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                '$exceptionCount entries have reconciliation issues',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMobileList(
      BuildContext context, List<ReconciliationItem> items) {
    return ListView.separated(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: items.length,
      separatorBuilder: (_, __) => const SizedBox(height: 12),
      itemBuilder: (context, index) {
        final item = items[index];
        return InkWell(
          onTap: () => _openDetail(context, item),
          child: Card(
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(
                color: _statusVisual(item).color.withValues(alpha: 0.45),
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Gate Entry No: ${item.gateEntryNo}',
                    style: Theme.of(context)
                        .textTheme
                        .titleMedium
                        ?.copyWith(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      _statusChip(item),
                      const SizedBox(width: 8),
                      Text(item.isResolved ? 'Resolved' : 'Open'),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    item.displayReason.isEmpty ? '-' : item.displayReason,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Qty variance: ${item.qtyVariance}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Matched GRN: ${item.matchedGrnNumber.isEmpty ? '-' : item.matchedGrnNumber}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildDesktopTable(
      BuildContext context, List<ReconciliationItem> items) {
    return DataTable2(
      columnSpacing: 12,
      horizontalMargin: 12,
      minWidth: 1100,
      columns: const [
        DataColumn(label: Text('Gate Entry')),
        DataColumn(label: Text('Status')),
        DataColumn(label: Text('Reason')),
        DataColumn(label: Text('Variance')),
        DataColumn(label: Text('Matched GRN')),
        DataColumn(label: Text('Reconciled At')),
        DataColumn(label: Text('Resolution')),
      ],
      rows: items.map((item) {
        return DataRow(
          onSelectChanged: (_) => _openDetail(context, item),
          cells: [
            DataCell(Text(item.gateEntryNo)),
            DataCell(_statusChip(item)),
            DataCell(SizedBox(
              width: 260,
              child: Text(
                item.displayReason.isEmpty ? '-' : item.displayReason,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            )),
            DataCell(Text(item.qtyVariance.toString())),
            DataCell(Text(item.matchedGrnNumber.isEmpty ? '-' : item.matchedGrnNumber)),
            DataCell(Text(_formatDate(item.reconciledAt))),
            DataCell(Text(item.isResolved ? 'Resolved' : 'Open')),
          ],
        );
      }).toList(),
    );
  }

  Widget _statusChip(ReconciliationItem item) {
    final visual = _statusVisual(item);
    return StatusChip(label: visual.label, color: visual.color);
  }

  int _countByStatus(List<ReconciliationItem> items, String type) {
    return items.where((i) {
      if (type == 'matched') return i.isMatched;
      if (type == 'pending') {
        return i.normalizedStatus == 'pending_grn' ||
            i.normalizedStatus == 'grn_not_posted';
      }
      return i.isException;
    }).length;
  }

  ({String label, Color color}) _statusVisual(ReconciliationItem item) {
    final key = item.normalizedStatus;
    final label = item.displayStatus;
    if (key == 'matched') {
      return (label: label, color: Colors.green);
    }
    if (key.contains('grn_not_posted') || key.contains('missing')) {
      return (label: label, color: Colors.red);
    }
    if (key.contains('duplicate_grn') || key.contains('duplicate')) {
      return (label: label, color: Colors.orange);
    }
    if (key.contains('pending') || key.contains('not_posted')) {
      return (label: label, color: Colors.orange);
    }
    if (key.contains('exception') || key.contains('mismatch')) {
      return (label: label, color: Colors.red);
    }
    return (label: label, color: Colors.grey);
  }

  Widget _buildEmptyState(BuildContext context) {
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
            color: Theme.of(context)
                .colorScheme
                .outlineVariant
                .withValues(alpha: 0.5)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          children: [
            Icon(Icons.inbox, size: 40, color: Colors.grey.shade500),
            const SizedBox(height: 12),
            Text(
              'No reconciliation records found.',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
            ),
          ],
        ),
      ),
    );
  }

  String _formatDate(DateTime? value) {
    if (value == null) return '-';
    return _kListDateFormat.format(value.toLocal());
  }

  Widget _buildErrorBanner(BuildContext context, String error) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.errorContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        error,
        style: TextStyle(color: Theme.of(context).colorScheme.onErrorContainer),
      ),
    );
  }

  Widget _buildLoading(BuildContext context, bool isMob) {
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        const SkeletonLoader(width: double.infinity, height: 80),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: SkeletonLoader(
                width: double.infinity,
                height: isMob ? 90 : 120,
              ),
            ),
            if (!isMob) ...[
              const SizedBox(width: 12),
              const Expanded(
                child: SkeletonLoader(width: double.infinity, height: 120),
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: SkeletonLoader(width: double.infinity, height: 120),
              ),
            ],
          ],
        ),
        const SizedBox(height: 16),
        const SkeletonLoader(width: double.infinity, height: 240),
      ],
    );
  }

  void _openDetail(BuildContext context, ReconciliationItem item) {
    final id = item.gateEntryId.isNotEmpty ? item.gateEntryId : item.id;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => GateEntryDetailPage(entryId: id),
      ),
    );
  }
}
