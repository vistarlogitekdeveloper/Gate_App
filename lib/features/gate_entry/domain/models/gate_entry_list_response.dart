import '../../../../core/network/pagination_model.dart';
import 'gate_entry.dart';
import 'gate_entry_summary.dart';

class GateEntryListResponse {
  const GateEntryListResponse({
    required this.items,
    this.summary,
    this.pagination,
  });

  final List<GateEntry> items;

  /// Null when it was not asked for.
  final GateEntrySummary? summary;
  final PaginationModel? pagination;
}
