import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../formatters.dart';

/// "Updated 20 s ago" for screens that refresh on their own, so people can
/// trust (or doubt) what they see. Ticks itself; shows nothing before the
/// first load.
class UpdatedAgo extends StatefulWidget {
  final DateTime? at;
  const UpdatedAgo({super.key, required this.at});

  @override
  State<UpdatedAgo> createState() => _UpdatedAgoState();
}

class _UpdatedAgoState extends State<UpdatedAgo> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 10), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final at = widget.at;
    if (at == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.schedule_outlined,
            size: 16, color: theme.colorScheme.onSurfaceVariant),
        const SizedBox(width: 4),
        Text(
          updatedAgo(at),
          style: theme.textTheme.bodySmall
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
      ],
    );
  }
}

/// [UpdatedAgo] for a screen whose data comes from a Riverpod provider:
/// the time is taken each time the provider delivers fresh data.
class ProviderUpdatedAgo extends ConsumerStatefulWidget {
  final ProviderListenable<AsyncValue<Object?>> provider;
  const ProviderUpdatedAgo({super.key, required this.provider});

  @override
  ConsumerState<ProviderUpdatedAgo> createState() => _ProviderUpdatedAgoState();
}

class _ProviderUpdatedAgoState extends ConsumerState<ProviderUpdatedAgo> {
  DateTime? _at;

  @override
  Widget build(BuildContext context) {
    final now = ref.watch(widget.provider);
    if (_at == null && now.hasValue && !now.isLoading) _at = DateTime.now();
    ref.listen(widget.provider, (prev, next) {
      if (next.hasValue && !next.isLoading) setState(() => _at = DateTime.now());
    });
    return UpdatedAgo(at: _at);
  }
}
