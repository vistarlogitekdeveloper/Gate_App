import 'package:flutter/material.dart';

/// One choice in a [CountFilterChips] row: what it filters, its label and
/// how many records it holds (null = count not known yet).
class CountFilter<T> {
  final T value;
  final String label;
  final int? count;
  const CountFilter(this.value, this.label, this.count);
}

/// The counts line that filters: "All · 120  Gate In · 8  Gate Out · 112 …".
/// One row instead of a grid of count tiles, so the list starts near the
/// top of the screen. Scrolls sideways when it does not fit (phone).
class CountFilterChips<T> extends StatelessWidget {
  final List<CountFilter<T>> filters;
  final T selected;
  final ValueChanged<T> onSelected;

  const CountFilterChips({
    super.key,
    required this.filters,
    required this.selected,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final f in filters)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                label: Text(f.count == null ? f.label : '${f.label} · ${f.count}'),
                selected: f.value == selected,
                showCheckmark: false,
                onSelected: (_) => onSelected(f.value),
              ),
            ),
        ],
      ),
    );
  }
}
