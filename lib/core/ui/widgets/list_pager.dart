import 'package:flutter/material.dart';

import '../../network/pagination_model.dart';
import '../responsive.dart';

/// "Showing 51–100 of 6233", Previous and Next, below a list the server pages.
class ListPager extends StatelessWidget {
  const ListPager({
    super.key,
    required this.pagination,
    required this.shown,
    required this.isLoading,
    required this.onPage,
  });

  final PaginationModel pagination;

  /// Rows on this page.
  final int shown;
  final bool isLoading;
  final ValueChanged<int> onPage;

  @override
  Widget build(BuildContext context) {
    final first = (pagination.page - 1) * pagination.limit + 1;
    final showing = Text(
      'Showing $first–${first + shown - 1} of ${pagination.total}',
      style: Theme.of(context).textTheme.bodyMedium,
    );
    final previous = OutlinedButton.icon(
      onPressed: pagination.hasPrev && !isLoading
          ? () => onPage(pagination.page - 1)
          : null,
      icon: const Icon(Icons.chevron_left),
      label: const Text('Previous'),
    );
    final next = FilledButton.icon(
      onPressed: pagination.hasNext && !isLoading
          ? () => onPage(pagination.page + 1)
          : null,
      icon: const Icon(Icons.chevron_right),
      label: const Text('Next'),
    );
    if (isMobile(context)) {
      return Column(children: [
        showing,
        const SizedBox(height: 8),
        Row(children: [
          Expanded(child: previous),
          const SizedBox(width: 12),
          Expanded(child: next),
        ]),
      ]);
    }
    return Row(children: [
      showing,
      const Spacer(),
      previous,
      const SizedBox(width: 8),
      next,
    ]);
  }
}
