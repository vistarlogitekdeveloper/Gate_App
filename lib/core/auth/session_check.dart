import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../ui/widgets/s_orbit_loader.dart';
import 'session_controller.dart';
import 'session_state.dart';

/// Stands in for the app while the saved session is checked with the server,
/// and says so when the server cannot be reached. Before, the sign-in page showed
/// meanwhile, and a guard on weak Wi-Fi was asked for everything again.
class SessionCheck extends ConsumerWidget {
  const SessionCheck({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final checking = ref.watch(
      sessionControllerProvider.select((s) => s is SessionRestoring ? s : null),
    );
    // Not built until then: a screen that opened first would load with a
    // session nobody has confirmed, and keep its errors once it is.
    if (checking == null) return child;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: checking.unreachable ? const _Unreachable() : const SOrbitLoader(),
        ),
      ),
    );
  }
}

class _Unreachable extends ConsumerWidget {
  const _Unreachable();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final session = ref.read(sessionControllerProvider.notifier);
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.wifi_off_rounded, size: 48, color: theme.colorScheme.onSurfaceVariant),
            const SizedBox(height: 12),
            Text('Cannot reach the server', style: theme.textTheme.titleLarge, textAlign: TextAlign.center),
            const SizedBox(height: 8),
            Text(
              'You are still signed in. The app opens by itself once the server answers.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: session.retryRestore,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Try again'),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: session.invalidateSession,
              child: const Text('Sign in as someone else'),
            ),
          ],
        ),
      ),
    );
  }
}
