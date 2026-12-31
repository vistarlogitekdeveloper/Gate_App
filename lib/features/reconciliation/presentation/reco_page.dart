import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:data_table_2/data_table_2.dart';
import 'package:intl/intl.dart';

import '../../../core/auth/session_controller.dart';
import '../../../core/auth/session_state.dart';
import '../../../core/auth/user_role.dart';
import '../../../core/ui/responsive.dart';
import '../../../core/ui/widgets/logout_action.dart';
import '../domain/reconciliation_period_filter.dart';
import 'reco_exception_detail_page.dart';
import 'open_exceptions_view.dart';
import 'reconciliation_security_view.dart';
import 'widgets/reconciliation_status_chip.dart';

import '../../gate_entry/presentation/gate_entry_detail_page.dart';
import '../../warehouse/domain/models/warehouse_reconciliation.dart';
import '../../warehouse/presentation/controllers/warehouse_providers.dart';
import '../../warehouse/presentation/controllers/warehouse_reconciliation_list_controller.dart';
import '../../../core/ui/widgets/skeleton_loader.dart';
import '../../../core/ui/formatters.dart';
import '../../../core/ui/widgets/count_filter_chips.dart';
import '../../../core/ui/widgets/list_pager.dart';
import '../../../core/ui/widgets/server_search_field.dart';

// Shared DateFormat instances. Constructing DateFormat is expensive (it
// parses the pattern + allocates intl symbols), so reusing one instance
// across every row save ~10-40µs/row and a noticeable chunk of frame time
// on large tables.
final DateFormat _kListDateFormat = AppDates.full;
final DateFormat _kShortDateFormat = AppDates.date;

class RecoPage extends ConsumerWidget {
  const RecoPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionControllerProvider);
    final role = session is Authenticated ? session.role : null;
    
    if (role == UserRole.gateSecurity) {
      return const ReconciliationSecurityView();
    }
    
    if (role.isAdminOrWarehouseManager) {
      return const _WarehouseReconciliationView();
    }
    
    return const OpenExceptionsView();
  }
}

// ---------------------------------------------------------------------------
// WAREHOUSE RECO VIEW (merged from warehouse_reconciliation_list_page.dart)
// ---------------------------------------------------------------------------

class _WarehouseReconciliationView extends ConsumerStatefulWidget {
  const _WarehouseReconciliationView();

  @override
  ConsumerState<_WarehouseReconciliationView> createState() =>
      __WarehouseReconciliationViewState();
}

class __WarehouseReconciliationViewState
    extends ConsumerState<_WarehouseReconciliationView> {
  final ScrollController _scroll = ScrollController();

  static final _provider = reconciliationListProvider(null);

  WarehouseReconciliationListController get _list =>
      ref.read(_provider.notifier);

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    ref.invalidate(managerDashboardProvider);
    await _list.reload();
  }

  Future<void> _goTo(int page) async {
    await _list.refresh(page: page);
    if (mounted && _scroll.hasClients) _scroll.jumpTo(0);
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionControllerProvider);
    final role = session is Authenticated ? session.role : null;
    final isManager =
        role == UserRole.warehouseManager || role == UserRole.whMgr || role == UserRole.admin;
    final state = ref.watch(_provider);
    final isMob = isMobile(context);
    final isTab = isTablet(context);

    if (!isManager) {
      return const Scaffold(
        body: Center(child: Text('Manager/Admin access required.')),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Reconciliation'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh),
            onPressed: _refresh,
          ),
          const LogoutAction(),
          const SizedBox(width: 8),
        ],
      ),
      body: state.isLoading && state.items.isEmpty
          ? _buildLoadingView(isMob, isTab)
          : RefreshIndicator(
              onRefresh: _refresh,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final contentWidth = constraints.maxWidth > 1440
                      ? 1440.0
                      : constraints.maxWidth;
                  final items = state.items;

                  return Align(
                    alignment: Alignment.topCenter,
                    child: SizedBox(
                      width: contentWidth,
                      child: ListView(
                        controller: _scroll,
                        physics: const AlwaysScrollableScrollPhysics(),
                        // On a phone the menu lies over the end of the page.
                        padding: isMob
                            ? const EdgeInsets.fromLTRB(16, 16, 16, 110)
                            : const EdgeInsets.all(24),
                        children: [
                          _buildFilters(context, state, isMob),
                          const SizedBox(height: 12),
                          _buildSummarySection(state),
                          SizedBox(
                            height: 16,
                            child: state.isLoading
                                ? const Center(
                                    child: LinearProgressIndicator(minHeight: 2))
                                : null,
                          ),
                          if (state.error != null) ...[
                            _buildErrorBanner(context, state.error!),
                            const SizedBox(height: 16),
                          ],
                          // The new API embeds synthetic pending-GRN and
                          // orphan-GRN rows directly inside `data`, so empty
                          // filtered list = nothing to render in any case.
                          if (items.isEmpty)
                            _buildEmptyState(context)
                          else ...[
                            isMob
                                ? _buildMobileList(context, items)
                                : _buildDesktopTable(context, items, isTab),
                            const SizedBox(height: 12),
                            if (state.pagination != null)
                              ListPager(
                                pagination: state.pagination!,
                                shown: items.length,
                                isLoading: state.isLoading,
                                onPage: _goTo,
                              ),
                          ],
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
    );
  }

  /// The counts line that filters (replaces 4 count tiles and the status
  /// dropdown). Counts are the server's, over every entry of the chosen
  /// period; the values are what its `status=` takes.
  Widget _buildSummarySection(WarehouseReconciliationListState state) {
    final counts = state.counts;
    final byStatus = counts.byStatus;
    return CountFilterChips<String?>(
      filters: [
        CountFilter(null, 'All', counts.entries + counts.orphanGrns),
        CountFilter('matched', 'Matched', byStatus.matched),
        CountFilter('pending_grn', 'Pending GRN', byStatus.pendingGrn),
        CountFilter('grn_not_posted', 'GRN Not Posted', byStatus.grnNotPosted),
        CountFilter('quantity_mismatch', 'Quantity Mismatch',
            byStatus.quantityMismatch),
        CountFilter('duplicate_grn', 'Duplicate GRN', byStatus.duplicateGrn),
        CountFilter('wrong_po_material', 'Wrong PO/Material',
            byStatus.wrongPoMaterial),
        CountFilter(
            'pending_gate_entry', 'Pending Gate Entry', counts.orphanGrns),
        CountFilter('open', 'Open exceptions', counts.openExceptions),
        CountFilter('resolved', 'Resolved', counts.resolved),
      ],
      selected: state.statusFilter,
      onSelected: (status) {
        if (status != state.statusFilter) _list.refresh(statusFilter: status);
      },
    );
  }

  Widget _buildFilters(BuildContext context,
      WarehouseReconciliationListState state, bool isMob) {
    final theme = Theme.of(context);
    final search = ServerSearchField(
      hint: 'Search challan, gate entry no, GRN, vehicle, reason, status',
      isLoading: state.isLoading,
      onSearch: (text) => _list.refresh(search: text),
    );
    final period = DropdownButtonFormField<ReconciliationPeriodFilter>(
      initialValue: state.activeFilter,
      isExpanded: true,
      decoration: InputDecoration(
        labelText: 'Period',
        isDense: true,
        contentPadding:
            const EdgeInsets.symmetric(vertical: 12, horizontal: 12),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      ),
      items: [
        for (final p in ReconciliationPeriodFilter.values)
          DropdownMenuItem(value: p, child: Text(p.label)),
      ],
      onChanged: (p) {
        if (p != null && p != state.activeFilter) _list.refresh(filter: p);
      },
    );
    final records = Text(
      '${state.pagination?.total ?? state.items.length} records',
      style: theme.textTheme.bodyMedium
          ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
    );
    if (isMob) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          search,
          const SizedBox(height: 8),
          Row(children: [
            SizedBox(width: 180, child: period),
            const Spacer(),
            records,
          ]),
        ],
      );
    }
    return Row(
      children: [
        SizedBox(width: 400, child: search),
        const SizedBox(width: 12),
        SizedBox(width: 180, child: period),
        const Spacer(),
        records,
      ],
    );
  }

  Widget _buildLoadingView(bool isMob, bool isTab) {
    return ListView(
      padding: EdgeInsets.symmetric(
        horizontal: isMob ? 16 : 24,
        vertical: isMob ? 16 : 24,
      ),
      children: [
        const SkeletonLoader(width: double.infinity, height: 150),
        const SizedBox(height: 16),
        if (isMob)
          const SkeletonLoader(width: double.infinity, height: 88)
        else
          Row(
            children: [
              Expanded(
                child: SkeletonLoader(
                  width: double.infinity,
                  height: isTab ? 82 : 92,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: SkeletonLoader(
                  width: double.infinity,
                  height: isTab ? 82 : 92,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: SkeletonLoader(
                  width: double.infinity,
                  height: isTab ? 82 : 92,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: SkeletonLoader(
                  width: double.infinity,
                  height: isTab ? 82 : 92,
                ),
              ),
            ],
          ),
        const SizedBox(height: 16),
        const SkeletonLoader(width: double.infinity, height: 88),
        const SizedBox(height: 16),
        const SkeletonLoader(width: double.infinity, height: 420),
      ],
    );
  }

  Widget _buildMobileList(
    BuildContext context,
    List<WarehouseReconciliationRecord> items,
  ) {
    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 24),
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: items.length,
      itemBuilder: (context, index) {
        final item = items[index];
        final color = reconciliationStatusColor(item);
        return InkWell(
          onTap: () => _openDetail(context, item),
          child: Card(
            elevation: 0,
            margin: const EdgeInsets.only(bottom: 12),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(
                color: color.withValues(alpha: 0.4),
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          _rowDisplayId(item),
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                          ),
                        ),
                      ),
                      ReconciliationStatusChip(item),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (item.extraReason.isNotEmpty) ...[
                    Text(
                      item.extraReason,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 8),
                  ],
                  Text(
                    'Matched GRN: ${item.matchedGrnNumber.isEmpty ? '-' : item.matchedGrnNumber}',
                  ),
                  const SizedBox(height: 8),
                  Text('Qty Variance: ${item.qtyVariance}'),
                  const SizedBox(height: 8),
                  Text(
                    'Date: ${item.shownDate != null ? _kListDateFormat.format(item.shownDate!.toLocal()) : '-'}',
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
    BuildContext context,
    List<WarehouseReconciliationRecord> items,
    bool isTab,
  ) {
    // Fills the window below the filters (header stays in view); short
    // lists shrink to fit. Was a fixed 560 px box of about 6 rows.
    const rowH = 48.0, headH = 48.0;
    final fit = headH + items.length * rowH + 2;
    final room = MediaQuery.sizeOf(context).height - 200;
    return SizedBox(
      height: fit < room ? fit : (room < 400 ? 400 : room),
      child: Container(
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: Theme.of(context)
                .colorScheme
                .outlineVariant
                .withValues(alpha: 0.5),
          ),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: DataTable2(
            // Another page starts at its top.
            key: ValueKey(ref.read(_provider).pagination?.page),
            columnSpacing: isTab ? 10 : 14,
            horizontalMargin: isTab ? 16 : 24,
            minWidth: 1150,
            headingRowHeight: headH,
            dataRowHeight: rowH,
            showCheckboxColumn: false,
            columns: const [
              DataColumn2(label: Text('Gate Entry No'), size: ColumnSize.M),
              // Bumped from S to M: the seven status labels now include
              // "Wrong PO/Material" + "Pending Gate Entry" + the chip icon,
              // which together don't fit in the previous narrow column.
              DataColumn2(label: Text('Status'), size: ColumnSize.M),
              DataColumn2(label: Text('Reason'), size: ColumnSize.L),
              DataColumn2(label: Text('Qty Variance'), size: ColumnSize.S),
              DataColumn2(label: Text('Matched GRN'), size: ColumnSize.M),
              DataColumn2(label: Text('Date'), size: ColumnSize.M),
              DataColumn2(label: Text('Resolution'), size: ColumnSize.M),
            ],
            rows: items.map((item) {
              return DataRow(
                onSelectChanged: (_) => _openDetail(context, item),
                cells: [
                  DataCell(Text(
                    _rowDisplayId(item),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  )),
                  DataCell(ReconciliationStatusChip(item)),
                  DataCell(SizedBox(
                    width: 280,
                    child: Text(
                      item.extraReason.isEmpty ? '-' : item.extraReason,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  )),
                  DataCell(Text(item.qtyVariance.toString())),
                  DataCell(Text(
                    item.matchedGrnNumber.isEmpty ? '-' : item.matchedGrnNumber,
                  )),
                  DataCell(Text(
                    item.shownDate != null
                        ? _kListDateFormat.format(item.shownDate!.toLocal())
                        : '-',
                  )),
                  DataCell(Text(item.isResolved ? 'Resolved' : 'Open')),
                ],
              );
            }).toList(),
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(28),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: Theme.of(context)
              .colorScheme
              .outlineVariant
              .withValues(alpha: 0.5),
        ),
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.08),
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.rule_folder_outlined,
              size: 36,
              color: Theme.of(context).colorScheme.primary,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'No reconciliations found',
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
          ),
          const SizedBox(height: 8),
          Text(
            'Try changing search text or filter to see more records.',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
          ),
        ],
      ),
    );
  }

  /// Best-effort display label for a row's id column.
  /// - Real / pending-GRN rows: prefer `gateEntryNo`, fall back to `id`.
  /// - Orphan GRN rows: show the GRN number so the row is identifiable.
  String _rowDisplayId(WarehouseReconciliationRecord item) {
    final ge = item.gateEntryNo;
    if (ge != null && ge.isNotEmpty) return ge;
    if (item.isPendingGateEntry) {
      if (item.grnNumber.isNotEmpty) return 'GRN ${item.grnNumber}';
    }
    return item.id;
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

  Future<void> _openDetail(
      BuildContext context, WarehouseReconciliationRecord item) async {
    // Real reconciliation rows → the reconciliation detail screen.
    // Pending-GRN rows (`gate_<uuid>`) → the gate entry detail screen, since
    //   there's no reconciliation record yet but the gate entry exists.
    // Orphan GRN rows (`orphan_<uuid>`) → an info sheet, since there's no
    //   gate entry to navigate to.
    if (!item.isSyntheticRow) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => RecoExceptionDetailPage(record: item),
        ),
      );
      // It may have been resolved there.
      if (mounted) await _list.reload();
      return;
    }

    if (item.isPendingGrn && item.gateEntryId != null) {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => GateEntryDetailPage(entryId: item.gateEntryId!),
        ),
      );
      return;
    }

    if (item.isPendingGateEntry) {
      _showOrphanGrnSheet(context, item);
      return;
    }
  }

  void _showOrphanGrnSheet(
      BuildContext context, WarehouseReconciliationRecord item) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        TableRow row(String label, String value) => TableRow(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    label,
                    style: TextStyle(
                      color: Theme.of(sheetContext)
                          .colorScheme
                          .onSurfaceVariant,
                      fontSize: 12,
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    value.isEmpty ? '—' : value,
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                    ),
                  ),
                ),
              ],
            );

        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.upload_file,
                      color: Colors.amber.shade700,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Pending Gate Entry',
                      style: Theme.of(sheetContext)
                          .textTheme
                          .titleMedium
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  'A SAP GRN was imported but no matching gate entry exists yet.',
                  style: Theme.of(sheetContext).textTheme.bodySmall?.copyWith(
                        color: Theme.of(sheetContext)
                            .colorScheme
                            .onSurfaceVariant,
                      ),
                ),
                const SizedBox(height: 16),
                Table(
                  columnWidths: const {
                    0: IntrinsicColumnWidth(),
                    1: FlexColumnWidth(),
                  },
                  children: [
                    row('GRN Number', item.grnNumber),
                    row('Challan', item.challanNo),
                    row('PO Number', item.poNumber),
                    row('Material', item.materialCode),
                    row('Vendor', item.vendorName),
                    row('Vendor Code', item.vendorCode),
                    row('GRN Qty', item.grnQty.toString()),
                    row(
                      'Posting Date',
                      item.grnPostingDate != null
                          ? _kShortDateFormat
                              .format(item.grnPostingDate!.toLocal())
                          : '—',
                    ),
                    row(
                      'Invoice Date',
                      item.grnInvoiceDate != null
                          ? _kShortDateFormat
                              .format(item.grnInvoiceDate!.toLocal())
                          : '—',
                    ),
                    row(
                      'Imported',
                      item.importedAt != null
                          ? _kListDateFormat.format(item.importedAt!.toLocal())
                          : '—',
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
