import 'package:flutter/material.dart';

/// Asks before leaving a screen or dialog with unsaved changes.
///
/// Wrap a form's page in it and pass [hasChanges]. Back (the app bar arrow,
/// the phone's back button, Esc) then asks "Discard this entry?" instead of
/// throwing the typing away. A save that closes the page with
/// `Navigator.pop` is not stopped: only "maybe" pops are guarded.
class UnsavedChangesGuard extends StatelessWidget {
  final bool hasChanges;
  final Widget child;
  final String title;
  final String message;
  final String discardLabel;

  const UnsavedChangesGuard({
    super.key,
    required this.hasChanges,
    required this.child,
    this.title = 'Discard this entry?',
    this.message = 'What you typed has not been saved.',
    this.discardLabel = 'Discard',
  });

  @override
  Widget build(BuildContext context) {
    return PopScope<Object?>(
      canPop: !hasChanges,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        final leave = await confirmDiscard(
          context,
          title: title,
          message: message,
          discardLabel: discardLabel,
        );
        if (leave && context.mounted) Navigator.of(context).pop(result);
      },
      child: child,
    );
  }
}

/// The question [UnsavedChangesGuard] asks. True = leave without saving.
Future<bool> confirmDiscard(
  BuildContext context, {
  String title = 'Discard this entry?',
  String message = 'What you typed has not been saved.',
  String discardLabel = 'Discard',
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('Keep editing'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          child: Text(discardLabel),
        ),
      ],
    ),
  );
  return ok == true;
}
