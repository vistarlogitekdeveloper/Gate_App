import 'package:flutter/material.dart';

/// The entry is saved; its photo goes now ([send]: null once it is there, else
/// why not). Says how that is going, and if it
/// does not get through, asks: again, or without it. The entry is not touched
/// either way.
Future<void> showSendPhotoDialog(
  BuildContext context, {
  required String fileName,
  required Future<String?> Function() send,
}) =>
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _SendPhotoDialog(fileName: fileName, send: send),
    );

class _SendPhotoDialog extends StatefulWidget {
  const _SendPhotoDialog({required this.fileName, required this.send});

  final String fileName;
  final Future<String?> Function() send;

  @override
  State<_SendPhotoDialog> createState() => _SendPhotoDialogState();
}

class _SendPhotoDialogState extends State<_SendPhotoDialog> {
  bool _sending = true;
  String _why = '';

  @override
  void initState() {
    super.initState();
    _send();
  }

  Future<void> _send() async {
    if (!_sending) setState(() => _sending = true);
    final why = await widget.send();
    if (!mounted) return;
    if (why == null) {
      Navigator.of(context).pop();
    } else {
      setState(() {
        _sending = false;
        _why = why;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(_sending ? 'Entry saved' : 'Entry saved, photo not uploaded'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(_sending
                ? 'Uploading ${widget.fileName}…'
                : '${widget.fileName} did not get through. The gate entry is '
                    'saved: do not enter it again.'),
            if (!_sending && _why.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(_why,
                  style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
            if (_sending) ...[
              const SizedBox(height: 16),
              const LinearProgressIndicator(),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Continue without it'),
        ),
        if (!_sending)
          FilledButton(onPressed: _send, child: const Text('Try again')),
      ],
    );
  }
}
