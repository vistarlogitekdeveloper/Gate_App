import 'package:data_table_2/data_table_2.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/ui/responsive.dart';
import '../../../../core/ui/widgets/list_pager.dart';
import '../../../../core/ui/widgets/section_header.dart';
import '../../../../core/ui/widgets/server_search_field.dart';
import '../../../../core/ui/widgets/skeleton_loader.dart';
import '../../domain/models/warehouse_reconciliation.dart';
import '../controllers/warehouse_reconciliation_list_controller.dart';

/// The gate entries of one reconciliation [status], page by page: a table, or
/// cards on a phone. The server chooses, searches and counts them.
class PagedReconciliationList extends ConsumerStatefulWidget {
  const PagedReconciliationList({
    super.key,
    required this.status,
    required this.title,
    required this.subtitle,
    required this.counted,
    required this.searchHint,
    required this.nothing,
    required this.columns,
    required this.cells,
    required this.card,
    required this.open,
    this.above,
  });

  /// What `status=` of the server takes.
  final String status;
  final String title;
  final String subtitle;

  /// "6233 [counted]".
  final String counted;
  final String searchHint;
  final String nothing;
  final List<DataColumn> columns;
  final List<Widget> Function(WarehouseReconciliationRecord row) cells;
  final Widget Function(WarehouseReconciliationRecord row) card;

  /// The page of one row. The list is read again when it closes.
  final Widget Function(WarehouseReconciliationRecord row) open;
  final Widget? above;

  @override
  ConsumerState<PagedReconciliationList> createState() =>
      _PagedReconciliationListState();
}

class _PagedReconciliationListState
    extends ConsumerState<PagedReconciliationList> {
  late final _provider = reconciliationListProvider(widget.status);

  WarehouseReconciliationListController get _list =>
      ref.read(_provider.notifier);

  Future<void> _open(WarehouseReconciliationRecord row) async {
    await Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => widget.open(row)));
    if (mounted) await _list.reload();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(_provider);
    final pagination = state.pagination;
    final isMob = isMobile(context);

    final search = ServerSearchField(
      hint: widget.searchHint,
      isLoading: state.isLoading,
      onSearch: (text) => _list.refresh(search: text),
    );
    final count = Text(
      pagination == null ? '' : '${pagination.total} ${widget.counted}',
      style: Theme.of(context)
          .textTheme
          .labelLarge
          ?.copyWith(fontWeight: FontWeight.bold),
    );
    final refresh = IconButton(
      tooltip: 'Refresh',
      icon: const Icon(Icons.refresh),
      onPressed: state.isLoading ? null : _list.reload,
    );
    final pager = pagination == null || state.items.isEmpty
        ? const SizedBox.shrink()
        : ListPager(
            pagination: pagination,
            shown: state.items.length,
            isLoading: state.isLoading,
            onPage: (page) => _list.refresh(page: page),
          );

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: isMob ? 16 : 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(title: widget.title, subtitle: widget.subtitle),
          if (widget.above != null) widget.above!,
          if (isMob) ...[
            search,
            Row(children: [count, const Spacer(), refresh]),
          ] else
            Row(children: [
              SizedBox(width: 400, child: search),
              const Spacer(),
              count,
              const SizedBox(width: 8),
              refresh,
            ]),
          SizedBox(
            height: 12,
            child: state.isLoading
                ? const Center(child: LinearProgressIndicator(minHeight: 2))
                : null,
          ),
          if (state.error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                'Not loaded: ${state.error!.replaceFirst('Exception: ', '')}',
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: _list.reload,
              child: _rows(context, state, isMob, pager),
            ),
          ),
          if (!isMob)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: pager,
            ),
        ],
      ),
    );
  }

  Widget _rows(BuildContext context, WarehouseReconciliationListState state,
      bool isMob, Widget pager) {
    if (state.items.isEmpty) {
      return ListView(children: [
        if (state.isLoading)
          for (var i = 0; i < 4; i++)
            const Padding(
              padding: EdgeInsets.only(bottom: 12),
              child: SkeletonLoader(width: double.infinity, height: 72),
            )
        else if (state.error == null)
          Padding(
            padding: const EdgeInsets.only(top: 80),
            child: Center(
              child: Text(state.search.isEmpty
                  ? widget.nothing
                  : 'Nothing found for "${state.search}".'),
            ),
          ),
      ]);
    }
    // Another page starts at its top.
    final key = ValueKey(state.pagination?.page);
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
      side: BorderSide(
        color: Theme.of(context)
            .colorScheme
            .outlineVariant
            .withValues(alpha: 0.5),
      ),
    );
    if (isMob) {
      return ListView.builder(
        key: key,
        // The menu lies over the end of the page.
        padding: const EdgeInsets.only(bottom: 110),
        itemCount: state.items.length + 1,
        itemBuilder: (context, i) => i == state.items.length
            ? pager
            : Card(
                elevation: 0,
                margin: const EdgeInsets.only(bottom: 12),
                clipBehavior: Clip.antiAlias,
                shape: shape,
                child: InkWell(
                  onTap: () => _open(state.items[i]),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: widget.card(state.items[i]),
                  ),
                ),
              ),
      );
    }
    return Card(
      elevation: 0,
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      shape: shape,
      child: DataTable2(
        key: key,
        columnSpacing: 12,
        horizontalMargin: 24,
        minWidth: 700,
        showCheckboxColumn: false,
        columns: widget.columns,
        rows: [
          for (final row in state.items)
            DataRow(
              onSelectChanged: (_) => _open(row),
              cells: [for (final cell in widget.cells(row)) DataCell(cell)],
            ),
        ],
      ),
    );
  }
}
