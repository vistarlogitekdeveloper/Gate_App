import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/ui/responsive.dart';
import '../../../core/ui/widgets/ribbon.dart';
import '../../../core/ui/widgets/section_header.dart';
import '../../../core/ui/widgets/theme_toggle_button.dart';
import '../../../core/ui/widgets/vistar_card.dart';
import '../data/approvals_repository.dart';

String _plain(Object e) => e.toString().replaceFirst('Exception: ', '');

/// The admin's list of blocked materials: search, add, edit, delete.
class BlockedMaterialsPage extends ConsumerStatefulWidget {
  const BlockedMaterialsPage({super.key});

  @override
  ConsumerState<BlockedMaterialsPage> createState() => _BlockedMaterialsPageState();
}

class _BlockedMaterialsPageState extends ConsumerState<BlockedMaterialsPage> {
  final _searchCtrl = TextEditingController();
  Timer? _typing;
  List<BlockedMaterial>? _items;
  int _total = 0;
  int _page = 1;
  bool _loading = false;
  String? _error;
  int _run = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _typing?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load({bool more = false}) async {
    final run = ++_run;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final page = more ? _page + 1 : 1;
      final r = await ref.read(approvalsRepositoryProvider).materials(q: _searchCtrl.text, page: page);
      if (!mounted || run != _run) return;
      setState(() {
        _items = [if (more) ...?_items, ...r.items];
        _page = page;
        _total = r.total;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || run != _run) return;
      setState(() {
        _error = _plain(e);
        _loading = false;
      });
    }
  }

  void _toast(String text) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _edit([BlockedMaterial? m]) async {
    final code = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) => MaterialDialog(material: m),
    );
    if (code == null || !mounted) return;
    _toast(m == null ? '$code is now blocked' : '$code saved');
    _load();
  }

  Future<void> _delete(BlockedMaterial m) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        final scheme = Theme.of(ctx).colorScheme;
        return AlertDialog(
          title: Text('Delete ${m.materialCode}?'),
          content: const SizedBox(
            width: 420,
            child: Text('Entries with this material are saved without approval from now on. '
                'Entries already waiting stay in Approvals.'),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancel')),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: scheme.error, foregroundColor: scheme.onError),
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Delete'),
            ),
          ],
        );
      },
    );
    if (ok != true) return;
    try {
      await ref.read(approvalsRepositoryProvider).deleteMaterial(m.id);
      _toast('${m.materialCode} is no longer blocked');
    } catch (e) {
      _toast(_plain(e));
    }
    if (mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final items = _items;
    final searching = _searchCtrl.text.trim().isNotEmpty;
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _edit(),
        icon: const Icon(Icons.add),
        label: const Text('Add material'),
      ),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: const Row(children: [RibbonAccentBar(height: 22), SizedBox(width: 10), Text('Blocked Materials')]),
        actions: [
          IconButton(tooltip: 'Refresh', icon: const Icon(Icons.refresh_rounded), onPressed: _loading ? null : _load),
          const ThemeToggleButton(),
          const SizedBox(width: 8),
        ],
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(isMobile(context) ? 14 : 24, 8, isMobile(context) ? 14 : 24, 110),
        children: [
          SectionHeader(
            title: items == null || searching ? 'Blocked materials' : '$_total blocked material${_total == 1 ? '' : 's'}',
            subtitle: 'A gate entry with one of these waits in Approvals until you decide.',
          ),
          TextField(
            controller: _searchCtrl,
            onChanged: (_) {
              _typing?.cancel();
              _typing = Timer(const Duration(milliseconds: 400), _load);
            },
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search_rounded),
              hintText: 'Search material code or description',
            ),
          ),
          const SizedBox(height: 14),
          if (_error != null)
            VistarCard(
              child: Row(children: [
                Icon(Icons.error_outline, color: theme.colorScheme.error),
                const SizedBox(width: 10),
                Expanded(child: Text(_error!)),
                TextButton(onPressed: _load, child: const Text('Try again')),
              ]),
            )
          else if (items == null)
            const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()))
          else if (items.isEmpty)
            Padding(
              padding: const EdgeInsets.all(32),
              child: Center(child: Text(searching ? 'No blocked material matches.' : 'No material is blocked.')),
            )
          else ...[
            VistarCard(
              padding: EdgeInsets.zero,
              // ListTile paints on the nearest Material.
              child: Material(
                type: MaterialType.transparency,
                child: Column(children: [
                  for (final (i, m) in items.indexed) ...[
                    if (i > 0) Divider(height: 1, color: theme.colorScheme.outlineVariant),
                    ListTile(
                      title: Text(m.materialCode, style: const TextStyle(fontWeight: FontWeight.w600)),
                      subtitle: m.description == null ? null : Text(m.description!),
                      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                        IconButton(
                            tooltip: 'Edit ${m.materialCode}', icon: const Icon(Icons.edit_outlined), onPressed: () => _edit(m)),
                        IconButton(
                            tooltip: 'Delete ${m.materialCode}',
                            icon: Icon(Icons.delete_outline, color: theme.colorScheme.error),
                            onPressed: () => _delete(m)),
                      ]),
                    ),
                  ],
                ]),
              ),
            ),
            if (items.length < _total) ...[
              const SizedBox(height: 14),
              Center(
                child: OutlinedButton(
                  onPressed: _loading ? null : () => _load(more: true),
                  child: Text(_loading ? 'Loading...' : 'Show more (${_total - items.length} left)'),
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

/// Add or edit one material. Pops with its code once saved.
class MaterialDialog extends ConsumerStatefulWidget {
  final BlockedMaterial? material;
  const MaterialDialog({super.key, this.material});

  @override
  ConsumerState<MaterialDialog> createState() => _MaterialDialogState();
}

class _MaterialDialogState extends ConsumerState<MaterialDialog> {
  late final _code = TextEditingController(text: widget.material?.materialCode);
  late final _description = TextEditingController(text: widget.material?.description);
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _code.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final code = _code.text.trim();
    if (code.isEmpty) {
      setState(() => _error = 'Enter the material code.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref
          .read(approvalsRepositoryProvider)
          .saveMaterial(id: widget.material?.id, code: code, description: _description.text);
      if (mounted) Navigator.of(context).pop(code);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = _plain(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.material == null ? 'Block a material' : 'Edit blocked material'),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              const SizedBox(height: 6),
              TextField(
                controller: _code,
                enabled: !_saving,
                autofocus: true,
                textCapitalization: TextCapitalization.characters,
                decoration: const InputDecoration(labelText: 'Material code'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _description,
                enabled: !_saving,
                onSubmitted: (_) => _save(),
                decoration: const InputDecoration(labelText: 'Description (optional)'),
              ),
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ],
            ]),
          ),
        ),
        actions: [
          TextButton(onPressed: _saving ? null : () => Navigator.of(context).pop(), child: const Text('Cancel')),
          FilledButton(onPressed: _saving ? null : _save, child: Text(_saving ? 'Saving...' : 'Save')),
        ],
      );
}
