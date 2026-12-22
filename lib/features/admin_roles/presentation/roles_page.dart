import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/auth/permissions.dart';
import '../../../core/auth/session_controller.dart';
import '../../../core/auth/session_state.dart';
import '../../../core/ui/widgets/ribbon.dart';
import '../../../core/ui/widgets/theme_toggle_button.dart';
import '../data/roles_access_repository.dart';

/// Admin: what each role may do.
///
/// Roles on the left (a dropdown on a phone), the selected role's access on
/// the right: one collapsible section per area with its state (Full access,
/// 4 of 11, No access) and a switch per permission. Changes collect in a
/// draft; a bar at the bottom saves or discards them. "Grant all access" and
/// "Reset to default" act on the selected role. The server enforces every
/// switch from each person's next action and records who changed what. The
/// Admin role always keeps Users and Roles & access.
class RolesPage extends ConsumerStatefulWidget {
  const RolesPage({super.key});

  @override
  ConsumerState<RolesPage> createState() => _RolesPageState();
}

const _areaIcons = <String, IconData>{
  'screens': Icons.view_quilt_outlined,
  'gate_entry': Icons.local_shipping_outlined,
  'reconciliation': Icons.rule_folder_outlined,
  'reports': Icons.bar_chart_outlined,
  'vendor_master': Icons.store_outlined,
  'vehicle_reports': Icons.departure_board_outlined,
  'vehicle_tracking': Icons.route_outlined,
  'stock': Icons.inventory_2_outlined,
  'supervisor': Icons.fact_check_outlined,
  'putaway': Icons.shelves,
  'admin': Icons.admin_panel_settings_outlined,
};

class _RolesPageState extends ConsumerState<RolesPage> {
  List<PermissionArea> _areas = const [];
  List<RoleAccess> _roles = const [];
  String? _selected;
  final Set<String> _open = {};

  /// The switches being edited for [_selected] (null = nothing changed yet).
  Set<String>? _draft;
  String? _error;
  bool _loading = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  String _plain(Object e) => e.toString().replaceAll('Exception: ', '');

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final r = await ref.read(rolesAccessRepositoryProvider).load();
      if (!mounted) return;
      setState(() {
        _areas = r.areas;
        _roles = r.roles;
        if (_selected == null || !_roles.any((x) => x.key == _selected)) {
          _selected = _roles.isEmpty ? null : _roles.first.key;
        }
        _draft = null;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = _plain(e);
        _loading = false;
      });
    }
  }

  RoleAccess? get _role {
    for (final r in _roles) {
      if (r.key == _selected) return r;
    }
    return null;
  }

  Set<String> get _on => _draft ?? _role?.permissions ?? const <String>{};

  int get _total => _areas.fold<int>(0, (n, a) => n + a.items.length);

  bool get _dirty {
    final d = _draft;
    final r = _role;
    if (d == null || r == null) return false;
    return d.length != r.permissions.length || !d.containsAll(r.permissions);
  }

  bool _locked(PermissionItem p) => p.locked && _selected == 'admin';

  void _toast(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<bool> _confirm(String title, String body, String yes) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(title),
        content: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 420), child: Text(body)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(yes)),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _pick(String role) async {
    if (role == _selected) return;
    if (_dirty && !await _confirm('Discard changes?', 'Your changes to ${_role?.label} are not saved.', 'Discard')) {
      return;
    }
    setState(() {
      _selected = role;
      _draft = null;
    });
  }

  void _set(String key, bool on) {
    setState(() {
      final next = {..._on};
      on ? next.add(key) : next.remove(key);
      _draft = next;
    });
  }

  void _setArea(PermissionArea area, bool on) {
    setState(() {
      final next = {..._on};
      for (final p in area.items) {
        if (_locked(p)) continue;
        on ? next.add(p.key) : next.remove(p.key);
      }
      _draft = next;
    });
  }

  Future<void> _grantAll() async {
    final role = _role;
    if (role == null) return;
    if (!await _confirm(
      'Grant all access to ${role.label}?',
      'Every permission is switched on, including Users and Roles & access. '
          'Nothing is saved until you press Save changes.',
      'Grant all',
    )) {
      return;
    }
    setState(() => _draft = {for (final a in _areas) for (final p in a.items) p.key});
  }

  /// My own role changed: the menus follow at once (the server already does).
  void _refreshMine(String role) {
    final s = ref.read(sessionControllerProvider);
    if (s is Authenticated && s.user.role == role) ref.invalidate(serverPermissionsProvider);
  }

  Future<void> _save() async {
    final role = _role;
    final draft = _draft;
    if (role == null || draft == null) return;
    setState(() => _saving = true);
    try {
      await ref.read(rolesAccessRepositoryProvider).save(role.key, draft);
      _refreshMine(role.key);
      _toast('${role.label}: changes saved. They apply from each person\'s next action.');
      await _load();
    } catch (e) {
      _toast(_plain(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _reset() async {
    final role = _role;
    if (role == null) return;
    if (!role.changed) {
      setState(() => _draft = null);
      return;
    }
    if (!await _confirm(
      'Reset ${role.label} to default?',
      '${role.label} goes back to its standard access. This is saved straight away.',
      'Reset',
    )) {
      return;
    }
    setState(() => _saving = true);
    try {
      await ref.read(rolesAccessRepositoryProvider).reset(role.key);
      _refreshMine(role.key);
      _toast('${role.label} is back to its default access.');
      await _load();
    } catch (e) {
      _toast(_plain(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final wide = MediaQuery.sizeOf(context).width >= 900;

    Widget body;
    if (_loading && _roles.isEmpty) {
      body = const Center(child: CircularProgressIndicator());
    } else if (_error != null) {
      body = Center(
        child: _Panel(
          padding: const EdgeInsets.all(20),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.error_outline, color: theme.colorScheme.error),
            const SizedBox(width: 10),
            Flexible(child: Text(_error!)),
            const SizedBox(width: 10),
            TextButton(onPressed: _load, child: const Text('Try again')),
          ]),
        ),
      );
    } else if (wide) {
      body = Padding(
        padding: const EdgeInsets.fromLTRB(24, 4, 24, 16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(width: 280, child: _RoleList(roles: _roles, selected: _selected, onPick: _pick)),
            const SizedBox(width: 20),
            Expanded(child: _detail(context, scroll: true)),
          ],
        ),
      );
    } else {
      body = _detail(context, scroll: true, picker: true);
    }

    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: const Row(children: [RibbonAccentBar(height: 22), SizedBox(width: 10), Text('Roles & access')]),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh_outlined),
            onPressed: _loading || _saving
                ? null
                : () async {
                    if (_dirty && !await _confirm('Discard changes?', 'Your changes are not saved.', 'Discard')) return;
                    _load();
                  },
          ),
          const ThemeToggleButton(),
          const SizedBox(width: 8),
        ],
      ),
      bottomNavigationBar: _dirty ? _SaveBar(role: _role?.label ?? '', saving: _saving, onDiscard: () => setState(() => _draft = null), onSave: _save) : null,
      body: body,
    );
  }

  Widget _detail(BuildContext context, {required bool scroll, bool picker = false}) {
    final theme = Theme.of(context);
    final role = _role;
    if (role == null) return const SizedBox.shrink();
    final muted = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final status = _dirty
        ? ('Unsaved changes', theme.colorScheme.tertiary)
        : role.changed
            ? ('Custom access', theme.colorScheme.primary)
            : ('Default access', theme.colorScheme.onSurfaceVariant);

    final header = _Panel(
      padding: const EdgeInsets.fromLTRB(20, 16, 16, 16),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        runSpacing: 12,
        spacing: 12,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(mainAxisSize: MainAxisSize.min, children: [
                Text(role.label, style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w600)),
                const SizedBox(width: 10),
                _Tag(text: status.$1, color: status.$2),
              ]),
              const SizedBox(height: 4),
              Text(
                '${role.activeUsers} active user${role.activeUsers == 1 ? '' : 's'}'
                ' · ${_on.length} of $_total permissions',
                style: muted,
              ),
            ],
          ),
          Row(mainAxisSize: MainAxisSize.min, children: [
            OutlinedButton(
              onPressed: _saving ? null : _grantAll,
              child: const Text('Grant all access'),
            ),
            const SizedBox(width: 8),
            TextButton(
              onPressed: _saving || (!role.changed && !_dirty) ? null : _reset,
              child: const Text('Reset to default'),
            ),
          ]),
        ],
      ),
    );

    final children = <Widget>[
      if (picker) ...[
        _RolePicker(roles: _roles, selected: _selected, onPick: _pick),
        const SizedBox(height: 12),
      ],
      header,
      if (role.key == 'admin')
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
          child: Row(children: [
            Icon(Icons.lock_outline, size: 16, color: theme.colorScheme.onSurfaceVariant),
            const SizedBox(width: 6),
            Expanded(child: Text('Users and Roles & access always stay on for Admin.', style: muted)),
          ]),
        ),
      const SizedBox(height: 14),
      _Panel(
        padding: EdgeInsets.zero,
        child: Column(
          children: [
            for (final (i, area) in _areas.indexed) ...[
              if (i > 0) Divider(height: 1, color: theme.colorScheme.outlineVariant.withValues(alpha: 0.6)),
              _AreaSection(
                area: area,
                icon: _areaIcons[area.key] ?? Icons.tune,
                on: _on,
                defaults: role.defaults,
                open: _open.contains(area.key),
                locked: _locked,
                enabled: !_saving,
                onToggleOpen: () => setState(() => _open.contains(area.key) ? _open.remove(area.key) : _open.add(area.key)),
                onChanged: _set,
                onArea: (v) => _setArea(area, v),
              ),
            ],
          ],
        ),
      ),
      const SizedBox(height: 8),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Text(
          'Changes apply from each person\'s next action. The server refuses anything that is switched off, '
          'and every change is recorded in the audit log.',
          style: muted,
        ),
      ),
      const SizedBox(height: 24),
    ];

    return ListView(
      padding: EdgeInsets.fromLTRB(picker ? 14 : 0, picker ? 4 : 0, picker ? 14 : 0, 16),
      children: children,
    );
  }
}

/// Plain bordered surface (no gradient, no glow).
class _Panel extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  const _Panel({required this.child, this.padding = const EdgeInsets.all(16)});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: padding,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.colorScheme.outlineVariant.withValues(alpha: 0.7)),
      ),
      child: child,
    );
  }
}

class _Tag extends StatelessWidget {
  final String text;
  final Color color;
  const _Tag({required this.text, required this.color});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(text,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(color: color, fontWeight: FontWeight.w600)),
      );
}

class _RoleList extends StatelessWidget {
  final List<RoleAccess> roles;
  final String? selected;
  final ValueChanged<String> onPick;
  const _RoleList({required this.roles, required this.selected, required this.onPick});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    return _Panel(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
            child: Text('ROLES', style: theme.textTheme.labelSmall?.copyWith(letterSpacing: 1.1, color: theme.colorScheme.onSurfaceVariant)),
          ),
          for (final r in roles)
            Material(
              color: r.key == selected ? theme.colorScheme.primary.withValues(alpha: 0.08) : Colors.transparent,
              child: InkWell(
                onTap: () => onPick(r.key),
                child: Container(
                  decoration: BoxDecoration(
                    border: Border(
                      left: BorderSide(color: r.key == selected ? theme.colorScheme.primary : Colors.transparent, width: 3),
                    ),
                  ),
                  padding: const EdgeInsets.fromLTRB(13, 10, 12, 10),
                  child: Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(r.label,
                            style: theme.textTheme.bodyMedium?.copyWith(
                                fontWeight: r.key == selected ? FontWeight.w600 : FontWeight.w500)),
                        const SizedBox(height: 2),
                        Text('${r.activeUsers} active user${r.activeUsers == 1 ? '' : 's'}', style: muted),
                      ]),
                    ),
                    if (r.changed) _Tag(text: 'Custom', color: theme.colorScheme.primary),
                  ]),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _RolePicker extends StatelessWidget {
  final List<RoleAccess> roles;
  final String? selected;
  final ValueChanged<String> onPick;
  const _RolePicker({required this.roles, required this.selected, required this.onPick});

  @override
  Widget build(BuildContext context) {
    return DropdownButtonFormField<String>(
      // Keyed by the role: a "Discard changes?" answered No puts it back.
      key: ValueKey(selected),
      initialValue: selected,
      isExpanded: true,
      decoration: const InputDecoration(labelText: 'Role', border: OutlineInputBorder()),
      items: [
        for (final r in roles)
          DropdownMenuItem(
            value: r.key,
            child: Text('${r.label}${r.changed ? '  ·  Custom' : ''}', overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: (v) {
        if (v != null) onPick(v);
      },
    );
  }
}

class _AreaSection extends StatelessWidget {
  final PermissionArea area;
  final IconData icon;
  final Set<String> on;
  final Set<String> defaults;
  final bool open;
  final bool Function(PermissionItem) locked;
  final bool enabled;
  final VoidCallback onToggleOpen;
  final void Function(String key, bool on) onChanged;
  final ValueChanged<bool> onArea;

  const _AreaSection({
    required this.area,
    required this.icon,
    required this.on,
    required this.defaults,
    required this.open,
    required this.locked,
    required this.enabled,
    required this.onToggleOpen,
    required this.onChanged,
    required this.onArea,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final count = area.items.where((p) => on.contains(p.key)).length;
    final all = count == area.items.length;
    final (label, color) = all
        ? ('Full access', const Color(0xFF16A34A))
        : count == 0
            ? ('No access', theme.colorScheme.onSurfaceVariant)
            : ('$count of ${area.items.length}', theme.colorScheme.primary);
    final muted = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          onTap: onToggleOpen,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
            child: Row(children: [
              Icon(icon, size: 20, color: theme.colorScheme.onSurfaceVariant),
              const SizedBox(width: 12),
              Expanded(child: Text(area.label, style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600))),
              _Tag(text: label, color: color),
              const SizedBox(width: 6),
              Icon(open ? Icons.expand_less : Icons.expand_more, color: theme.colorScheme.onSurfaceVariant),
            ]),
          ),
        ),
        if (open)
          Container(
            color: theme.colorScheme.onSurface.withValues(alpha: 0.02),
            padding: const EdgeInsets.only(bottom: 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(48, 0, 12, 2),
                  child: Row(children: [
                    Expanded(
                      child: Text(
                        area.items.any((p) => p.menu)
                            ? 'Which screens appear in the menu. What can be done on them is set in the sections below.'
                            : '',
                        style: muted,
                      ),
                    ),
                    TextButton(onPressed: enabled ? () => onArea(!all) : null, child: Text(all ? 'Turn all off' : 'Turn all on')),
                  ]),
                ),
                for (final p in area.items)
                  _PermissionRow(
                    item: p,
                    value: on.contains(p.key),
                    isDefault: on.contains(p.key) == defaults.contains(p.key),
                    locked: locked(p),
                    enabled: enabled,
                    onChanged: (v) => onChanged(p.key, v),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class _PermissionRow extends StatelessWidget {
  final PermissionItem item;
  final bool value;
  final bool isDefault;
  final bool locked;
  final bool enabled;
  final ValueChanged<bool> onChanged;

  const _PermissionRow({
    required this.item,
    required this.value,
    required this.isDefault,
    required this.locked,
    required this.enabled,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      onTap: !enabled || locked ? null : () => onChanged(!value),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(48, 4, 12, 4),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(item.label, style: theme.textTheme.bodyMedium),
              if (!isDefault && !locked)
                Text('Changed · default is ${value ? 'off' : 'on'}',
                    style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.primary)),
            ]),
          ),
          if (locked)
            Tooltip(
              message: 'Always on for Admin',
              child: Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Icon(Icons.lock_outline, size: 16, color: theme.colorScheme.onSurfaceVariant),
              ),
            ),
          Transform.scale(
            scale: 0.85,
            child: Switch(value: value, onChanged: !enabled || locked ? null : onChanged),
          ),
        ]),
      ),
    );
  }
}

class _SaveBar extends StatelessWidget {
  final String role;
  final bool saving;
  final VoidCallback onDiscard;
  final VoidCallback onSave;
  const _SaveBar({required this.role, required this.saving, required this.onDiscard, required this.onSave});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      elevation: 8,
      color: theme.colorScheme.surface,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          child: Row(children: [
            Icon(Icons.info_outline, size: 20, color: theme.colorScheme.onSurfaceVariant),
            const SizedBox(width: 8),
            Expanded(child: Text('Unsaved changes to $role', overflow: TextOverflow.ellipsis)),
            TextButton(onPressed: saving ? null : onDiscard, child: const Text('Discard')),
            const SizedBox(width: 8),
            FilledButton(
              onPressed: saving ? null : onSave,
              child: saving
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Text('Save changes'),
            ),
          ]),
        ),
      ),
    );
  }
}
