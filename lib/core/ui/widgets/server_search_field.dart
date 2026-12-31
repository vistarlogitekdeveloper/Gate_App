import 'dart:async';

import 'package:flutter/material.dart';

/// A search box whose answer comes from the server: asked once the typing
/// pauses.
class ServerSearchField extends StatefulWidget {
  const ServerSearchField({
    super.key,
    required this.hint,
    required this.isLoading,
    required this.onSearch,
  });

  final String hint;
  final bool isLoading;
  final ValueChanged<String> onSearch;

  @override
  State<ServerSearchField> createState() => _ServerSearchFieldState();
}

class _ServerSearchFieldState extends State<ServerSearchField> {
  final _text = TextEditingController();
  Timer? _pause;

  @override
  void dispose() {
    _pause?.cancel();
    _text.dispose();
    super.dispose();
  }

  void _changed(String value) {
    setState(() {}); // Clear comes and goes with the text.
    _pause?.cancel();
    _pause = Timer(const Duration(milliseconds: 400),
        () => widget.onSearch(value.trim()));
  }

  @override
  Widget build(BuildContext context) => TextField(
        controller: _text,
        onChanged: _changed,
        decoration: InputDecoration(
          hintText: widget.hint,
          prefixIcon: const Icon(Icons.search, size: 20),
          suffixIcon: _text.text.isEmpty
              ? null
              : widget.isLoading
                  ? const Padding(
                      padding: EdgeInsets.all(12),
                      child: SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  : IconButton(
                      icon: const Icon(Icons.close, size: 20),
                      tooltip: 'Clear search',
                      onPressed: () {
                        _text.clear();
                        _changed('');
                      },
                    ),
          isDense: true,
          contentPadding:
              const EdgeInsets.symmetric(vertical: 12, horizontal: 12),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        ),
      );
}
