import 'package:flutter/material.dart';

import '../theme.dart';

/// Surface card. [glowOnHover] now only darkens the border on hover (no lift,
/// no glow) and [cornerAccent] is ignored: decoration competed with the data.
class VistarCard extends StatefulWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final bool cornerAccent;
  final bool glowOnHover;
  final VoidCallback? onTap;
  final double radius;

  const VistarCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.cornerAccent = false,
    this.glowOnHover = false,
    this.onTap,
    this.radius = VistarTokens.radius,
  });

  @override
  State<VistarCard> createState() => _VistarCardState();
}

class _VistarCardState extends State<VistarCard> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final surface = theme.colorScheme.surface;
    final surface2 = isDark
        ? VistarTokens.darkSurface2
        : VistarTokens.lightSurface2;

    final card = AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            surface2.withValues(alpha: isDark ? 0.7 : 1.0),
            surface.withValues(alpha: isDark ? 0.7 : 1.0),
          ],
        ),
        border: Border.all(
          color: widget.glowOnHover && _hover
              ? theme.colorScheme.outline
              : theme.colorScheme.outlineVariant,
        ),
        borderRadius: BorderRadius.circular(widget.radius),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(widget.radius),
        child: Stack(
          children: [
            Padding(padding: widget.padding, child: widget.child),
          ],
        ),
      ),
    );

    if (widget.onTap == null && !widget.glowOnHover) return card;
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      cursor: widget.onTap != null
          ? SystemMouseCursors.click
          : SystemMouseCursors.basic,
      child: GestureDetector(onTap: widget.onTap, child: card),
    );
  }
}
