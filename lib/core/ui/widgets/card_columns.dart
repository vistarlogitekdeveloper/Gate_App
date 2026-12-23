import 'package:flutter/material.dart';

/// Cards in two columns on a wide screen, one column otherwise. On a desktop
/// a single column of cards left half the screen empty and showed only a
/// few records at a time.
class CardColumns extends StatelessWidget {
  final List<Widget> children;

  /// Width from which two columns are used.
  final double twoColumnsFrom;
  final double gap;

  const CardColumns({
    super.key,
    required this.children,
    this.twoColumnsFrom = 1000,
    this.gap = 12,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      if (c.maxWidth < twoColumnsFrom) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final w in children)
              Padding(padding: EdgeInsets.only(bottom: gap), child: w),
          ],
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < children.length; i += 2)
            Padding(
              padding: EdgeInsets.only(bottom: gap),
              // No IntrinsicHeight: cards may hold LayoutBuilders, which
              // cannot report an intrinsic height. Cards align at the top.
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: children[i]),
                  SizedBox(width: gap),
                  Expanded(
                    child: i + 1 < children.length
                        ? children[i + 1]
                        : const SizedBox.shrink(),
                  ),
                ],
              ),
            ),
        ],
      );
    });
  }
}
