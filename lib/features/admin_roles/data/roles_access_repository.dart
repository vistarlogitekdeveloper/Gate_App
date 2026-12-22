import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/dio_provider.dart';

/// One tick of the Roles & access screen.
class PermissionItem {
  final String key;
  final String label;

  /// The Admin role always has it (Users, Roles & access).
  final bool locked;

  /// Only decides whether a screen is in the menu.
  final bool menu;

  const PermissionItem({required this.key, required this.label, this.locked = false, this.menu = false});
}

/// A group of ticks (Gate Entry, Stock, ...).
class PermissionArea {
  final String key;
  final String label;
  final List<PermissionItem> items;
  const PermissionArea({required this.key, required this.label, required this.items});
}

/// A role and what it may do now, and by default.
class RoleAccess {
  final String key;
  final String label;
  final int users;
  final int activeUsers;
  final Set<String> permissions;
  final Set<String> defaults;

  const RoleAccess({
    required this.key,
    required this.label,
    required this.users,
    required this.activeUsers,
    required this.permissions,
    required this.defaults,
  });

  bool get changed => !_same(permissions, defaults);

  static bool _same(Set<String> a, Set<String> b) => a.length == b.length && a.containsAll(b);
}

Set<String> _keys(Object? v) => v is List ? v.map((e) => e.toString()).toSet() : <String>{};
int _int(Object? v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;

class RolesAccessRepository {
  final ApiClient _api;
  RolesAccessRepository(this._api);

  static Never _fail(Map<String, dynamic> res, String fallback) =>
      throw Exception(res['message']?.toString() ?? fallback);

  Future<({List<PermissionArea> areas, List<RoleAccess> roles})> load() async {
    final res = await _api.getRaw('/admin/roles');
    final data = res['data'];
    if (res['success'] != true || data is! Map) _fail(res, 'Could not load roles.');
    final areas = (data['areas'] is List ? data['areas'] as List : const [])
        .whereType<Map>()
        .map((a) => PermissionArea(
              key: a['key'].toString(),
              label: (a['label'] ?? a['key']).toString(),
              items: (a['permissions'] is List ? a['permissions'] as List : const [])
                  .whereType<Map>()
                  .map((p) => PermissionItem(
                        key: p['key'].toString(),
                        label: (p['label'] ?? p['key']).toString(),
                        locked: p['locked'] == true,
                        menu: p['menu'] == true,
                      ))
                  .toList(),
            ))
        .where((a) => a.items.isNotEmpty)
        .toList();
    final roles = (data['roles'] is List ? data['roles'] as List : const [])
        .whereType<Map>()
        .map((r) => RoleAccess(
              key: r['key'].toString(),
              label: (r['label'] ?? r['key']).toString(),
              users: _int(r['users']),
              activeUsers: _int(r['activeUsers']),
              permissions: _keys(r['permissions']),
              defaults: _keys(r['defaults']),
            ))
        .toList();
    return (areas: areas, roles: roles);
  }

  /// Save everything [role] may do. Returns what the server stored.
  Future<Set<String>> save(String role, Set<String> permissions) async {
    final res = await _api.putRaw('/admin/roles/${Uri.encodeComponent(role)}/permissions',
        data: {'permissions': permissions.toList()..sort()});
    final data = res['data'];
    if (res['success'] != true || data is! Map) _fail(res, 'Could not save.');
    return _keys(data['permissions']);
  }

  /// Back to the default for [role]. Returns what it may do now.
  Future<Set<String>> reset(String role) async {
    final res = await _api.postRaw('/admin/roles/${Uri.encodeComponent(role)}/reset');
    final data = res['data'];
    if (res['success'] != true || data is! Map) _fail(res, 'Could not reset.');
    return _keys(data['permissions']);
  }
}

final rolesAccessRepositoryProvider =
    Provider<RolesAccessRepository>((ref) => RolesAccessRepository(ref.read(apiClientProvider)));
