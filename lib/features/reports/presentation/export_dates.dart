import 'package:flutter/material.dart';

import '../../../core/ui/formatters.dart';

DateTimeRange thisMonth(DateTime now) =>
    DateTimeRange(start: DateTime(now.year, now.month), end: _day(now));

DateTimeRange lastMonth(DateTime now) => DateTimeRange(
    start: DateTime(now.year, now.month - 1), end: DateTime(now.year, now.month, 0));

DateTimeRange lastMonths(int months, DateTime now) => DateTimeRange(
    start: DateTime(now.year, now.month - months, now.day + 1), end: _day(now));

/// Longer than one file may be.
bool tooLong(DateTimeRange range, int months) => range.start
    .isBefore(DateTime(range.end.year, range.end.month - months, range.end.day + 1));

DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

/// Asks which dates go into the file: none are chosen, or [chosen] is longer
/// than the [months] one file holds. Null: no file after all.
Future<DateTimeRange?> askExportDates(
  BuildContext context, {
  required int months,
  DateTimeRange? chosen,
  required Future<DateTimeRange?> Function() pick,
}) =>
    showDialog<DateTimeRange>(
      context: context,
      builder: (_) => _ExportDates(months: months, chosen: chosen, pick: pick),
    );

class _ExportDates extends StatefulWidget {
  const _ExportDates({required this.months, required this.chosen, required this.pick});

  final int months;
  final DateTimeRange? chosen;
  final Future<DateTimeRange?> Function() pick;

  @override
  State<_ExportDates> createState() => _ExportDatesState();
}

class _ExportDatesState extends State<_ExportDates> {
  late DateTimeRange? _chosen = widget.chosen;

  String _text(DateTimeRange r) => '${AppDates.date.format(r.start)} – ${AppDates.date.format(r.end)}';

  Future<void> _pick() async {
    final picked = await widget.pick();
    if (picked == null || !mounted) return;
    if (tooLong(picked, widget.months)) {
      setState(() => _chosen = picked);
    } else {
      Navigator.of(context).pop(picked);
    }
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final chosen = _chosen;
    final proposals = {
      'This month': thisMonth(now),
      'Last month': lastMonth(now),
      'Last 3 months': lastMonths(3, now),
      if (widget.months >= 12) 'Last 12 months': lastMonths(12, now),
    };
    return SimpleDialog(
      title: const Text('Which dates?'),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
          child: Text(chosen == null
              ? 'One file holds up to ${widget.months} months.'
              : '${_text(chosen)} is too long for one file. It holds up to ${widget.months} months.'),
        ),
        for (final MapEntry(:key, :value) in proposals.entries)
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 24),
            title: Text(key),
            subtitle: Text(_text(value)),
            onTap: () => Navigator.of(context).pop(value),
          ),
        ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 24),
          leading: const Icon(Icons.date_range_outlined, size: 20),
          title: const Text('Other dates…'),
          onTap: _pick,
        ),
      ],
    );
  }
}
