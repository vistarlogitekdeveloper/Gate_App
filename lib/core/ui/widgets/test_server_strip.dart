import 'package:flutter/material.dart';

/// Says on every page, over every dialog, that this build does not talk to the
/// production server. Nothing when it does ([server] null).
class TestServerStrip extends StatelessWidget {
  const TestServerStrip({super.key, required this.server, required this.child});

  final String? server;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (server == null) return child;
    return Column(
      children: [
        Material(
          color: const Color(0xFFB45309),
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: SizedBox(
                width: double.infinity,
                child: Text(
                  'Test server: $server. Nothing here is real.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600),
                ),
              ),
            ),
          ),
        ),
        Expanded(
          // Its own semantics container: a page's route hides everything painted
          // before it from screen readers otherwise.
          child: Semantics(
            container: true,
            child: MediaQuery.removePadding(context: context, removeTop: true, child: child),
          ),
        ),
      ],
    );
  }
}
