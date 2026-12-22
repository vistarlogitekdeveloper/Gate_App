import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/auth/permissions.dart';
import '../../../core/auth/session_controller.dart';
import '../../../core/auth/session_state.dart';
import '../../../core/ui/responsive.dart';
import '../../../core/ui/widgets/ribbon.dart';
import '../../../core/ui/widgets/section_header.dart';
import '../../../core/ui/widgets/theme_toggle_button.dart';
import '../../../core/ui/widgets/vistar_card.dart';
import '../data/roles_access_repository.dart';

/// Admin: what each role may do. Pick a role, tick what it may do, Save.
/// "Give all access" ticks everything; "Reset to default" goes back to what
/// the role could do before anyone changed it. The server enforces every
/// tick from each person's next action, and records who changed what.
/// The Admin role always keeps Users and Roles & access.
class RolesPage extends ConsumerStatefulWidget {
  const RolesPage({super.key});

  @override
  ConsumerState<RolesPage> createState() => _RolesPageState();
}

class _RolesPageState extends ConsumerState<RolesPage> {
  List<PermissionArea> _areas = const [];
  List<RoleAccess> _roles = const [];
  String? _selected;

  /// The ticks being edited for [_selected] (null = nothing changed yet).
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

  Set<String> get _ticks => _draft ?? _role?.permissions ?? const <String>{};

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
        content: Text(body),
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
    if (_dirty &&
        !await _confirm('Discard changes?', 'The changes to ${_role?.label} are not saved yet.', 'Discard')) {
      return;
    }
    setState(() {
      _selected = role;
      _draft = null;
    });
  }

  void _set(String key, bool on) {
    setState(() {
      final next = {..._ticks};
      on ? next.add(key) : next.remove(key);
      _draft = next;
    });
  }

  void _setArea(PermissionArea area, bool on) {
    setState(() {
      final next = {..._ticks};
      for (final p in area.items) {
        if (_locked(p)) continue;
        on ? next.add(p.key) : next.remove(p.key);
      }
      _draft = next;
    });
  }

  void _giveAll() {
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
      _toast('Saved. ${role.label}: applies from each person\'s next action.');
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
    if (!await _confirm(
      'Reset ${role.label}?',
      '${role.label} goes back to the default access -- what this role could do before anyone changed it.',
      'Reset',
    )) {
      return;
    }
    setState(() => _saving = true);
    try {
      await ref.read(rolesAccessRepositoryProvider).reset(role.key);
      _refreshMine(role.key);
      _toast('${role.label} is back to the default access.');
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
    final role = _role;
    final mob = isMobile(context);

    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: _dirty
          ? FloatingActionButton.extended(
              onPressed: _saving ? null : _save,
              icon: _saving
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.save_rounded),
              label: Text('Save ${role?.label ?? ''}'),
            )
          : null,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: const Row(children: [RibbonAccentBar(height: 22), SizedBox(width: 10), Text('Roles & access')]),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _loading || _saving ? null : () async {
              if (_dirty && !await _confirm('Discard changes?', 'The changes are not saved yet.', 'Discard')) return;
              _load();
            },
          ),
          const ThemeToggleButton(),
          const SizedBox(width: 8),
        ],
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(mob ? 14 : 24, 8, mob ? 14 : 24, 110),
        children: [
          const SectionHeader(
            title: 'What each role may do',
            subtitle: 'Pick a role and tick what it may do, then Save. It applies from each person\'s '
                'next action, and the server refuses anything not ticked. '
                'The Admin role always keeps Users and Roles & access.',
          ),
          const SizedBox(height: 12),
          if (_loading && _roles.isEmpty)
            const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()))
          else if (_error != null)
            VistarCard(
              child: Row(children: [
                Icon(Icons.error_outline, color: theme.colorScheme.error),
                const SizedBox(width: 10),
                Expanded(child: Text(_error!)),
                TextButton(onPressed: _load, child: const Text('Try again')),
              ]),
            )
          else ...[
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final r in _roles)
                  ChoiceChip(
                    selected: r.key == _selected,
                    onSelected: (_) => _pick(r.key),
                    avatar: r.changed ? Icon(Icons.edit_note_rounded, size: 18, color: theme.colorScheme.primary) : null,
                    label: Text('${r.label} (${r.activeUsers})'),
                    tooltip: '${r.activeUsers} active user${r.activeUsers == 1 ? '' : 's'}'
                        '${r.changed ? ' · changed from the default' : ''}',
                  ),
              ],
            ),
            const SizedBox(height: 14),
            if (role != null) ...[
              VistarCard(
                child: Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  alignment: WrapAlignment.spaceBetween,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(role.label, style: theme.textTheme.titleMedium),
                        const SizedBox(height: 2),
                        Text(
                          '${_ticks.length} of ${_areas.fold<int>(0, (n, a) => n + a.items.length)} ticked'
                          ' · ${role.activeUsers} active user${role.activeUsers == 1 ? '' : 's'}'
                          '${_dirty ? ' · not saved' : role.changed ? ' · changed from the default' : ' · default access'}',
                          style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                    Wrap(spacing: 8, runSpacing: 8, children: [
                      OutlinedButton.icon(
                        onPressed: _saving ? null : _giveAll,
                        icon: const Icon(Icons.done_all_rounded),
                        label: const Text('Give all access'),
                      ),
                      OutlinedButton.icon(
                        onPressed: _saving || (!role.changed && !_dirty)
                            ? null
                            : () {
                                if (role.changed) {
                                  _reset();
                                } else {
                                  setState(() => _draft = null);
                                }
                              },
                        icon: const Icon(Icons.restart_alt_rounded),
                        label: const Text('Reset to default'),
                      ),
                    ]),
                  ],
                ),
              ),
              if (role.key == 'admin')
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(
                    'This is the Admin role -- yours too. Users and Roles & access cannot be taken away from it.',
                    style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
                ),
              const SizedBox(height: 12),
              for (final area in _areas)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _AreaCard(
                    area: area,
                    ticks: _ticks,
                    defaults: role.defaults,
                    locked: _locked,
                    enabled: !_saving,
                    onChanged: _set,
                    onArea: (on) => _setArea(area, on),
                  ),
                ),
            ],
          ],
        ],
      ),
    );
  }
}

class _AreaCard extends StatelessWidget {
  final PermissionArea area;
  final Set<String> ticks;
  final Set<String> defaults;
  final bool Function(PermissionItem) locked;
  final bool enabled;
  final void Function(String key, bool on) onChanged;
  final ValueChanged<bool> onArea;

  const _AreaCard({
    required this.area,
    required this.ticks,
    required this.defaults,
    required this.locked,
    required this.enabled,
    required this.onChanged,
    required this.onArea,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final on = area.items.where((p) => ticks.contains(p.key)).length;
    final all = on == area.items.length;
    final muted = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    return VistarCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Checkbox(
              tristate: true,
              value: all ? true : (on == 0 ? false : null),
              onChanged: enabled ? (_) => onArea(!all) : null,
            ),
            Expanded(child: Text(area.label, style: theme.textTheme.titleSmall)),
            Text('$on / ${area.items.length}', style: muted),
          ]),
          if (area.items.any((p) => p.menu))
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
              child: Text(
                'Which screens appear in the menu. What can be done on a screen follows the ticks below.',
                style: muted,
              ),
            ),
          const Divider(height: 8),
          for (final p in area.items)
            CheckboxListTile(
              dense: true,
              contentPadding: const EdgeInsets.only(left: 12, right: 4),
              controlAffinity: ListTileControlAffinity.leading,
              value: ticks.contains(p.key),
              onChanged: !enabled || locked(p) ? null : (v) => onChanged(p.key, v == true),
              title: Text(p.label),
              secondary: locked(p)
                  ? Tooltip(message: 'The Admin role always keeps this', child: Icon(Icons.lock_outline, size: 18, color: theme.colorScheme.onSurfaceVariant))
                  : ticks.contains(p.key) != defaults.contains(p.key)
                      ? Text(defaults.contains(p.key) ? 'default: on' : 'default: off',
                          style: muted?.copyWith(color: theme.colorScheme.primary))
                      : null,
            ),
        ],
      ),
    );
  }
}
