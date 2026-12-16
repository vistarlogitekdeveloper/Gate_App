import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/dio_provider.dart';
import '../../../core/network/api_client.dart';

/// One login of the organisation, as the admin's Users screen shows it.
/// There is never a password here: Gate keeps only a hash.
class GateUserRow {
  final String id;
  final String name;
  final String email;
  final String? employeeCode;
  final String role;
  final String roleLabel;
  final bool active;
  final DateTime? lastLoginAt;
  final DateTime? createdAt;
  final DateTime? passwordResetAt;
  final String? passwordResetBy;

  const GateUserRow({
    required this.id,
    required this.name,
    required this.email,
    required this.role,
    required this.roleLabel,
    required this.active,
    this.employeeCode,
    this.lastLoginAt,
    this.createdAt,
    this.passwordResetAt,
    this.passwordResetBy,
  });

  static DateTime? _date(Object? v) => v is String && v.isNotEmpty ? DateTime.tryParse(v)?.toLocal() : null;
  static String? _text(Object? v) {
    final s = v?.toString().trim() ?? '';
    return s.isEmpty ? null : s;
  }

  factory GateUserRow.fromJson(Map<String, dynamic> j) => GateUserRow(
        id: j['id'].toString(),
        name: _text(j['name']) ?? '-',
        email: _text(j['email']) ?? '',
        employeeCode: _text(j['employeeCode']),
        role: _text(j['role']) ?? '',
        roleLabel: _text(j['roleLabel']) ?? _text(j['role']) ?? '',
        active: j['active'] == true,
        lastLoginAt: _date(j['lastLoginAt']),
        createdAt: _date(j['createdAt']),
        passwordResetAt: _date(j['passwordResetAt']),
        passwordResetBy: _text(j['passwordResetBy']),
      );

  /// Matches the search box: name, email, employee code or role.
  bool matches(String q) {
    final s = q.trim().toLowerCase();
    if (s.isEmpty) return true;
    return [name, email, employeeCode ?? '', roleLabel].any((v) => v.toLowerCase().contains(s));
  }
}

/// Password rule of Gate's own Change password (the server checks it too).
String? weakPasswordReason(String p) {
  if (p.length < 10) return 'At least 10 characters.';
  if (!RegExp('[a-z]').hasMatch(p)) return 'Add a small letter (a-z).';
  if (!RegExp('[A-Z]').hasMatch(p)) return 'Add a capital letter (A-Z).';
  if (!RegExp(r'\d').hasMatch(p)) return 'Add a number (0-9).';
  if (!RegExp('[^A-Za-z0-9]').hasMatch(p)) return 'Add a special character, e.g. @ # \$ %.';
  return null;
}

/// The text the admin sends to a user after setting their password.
String loginMessage({
  required GateUserRow user,
  required String orgCode,
  required String password,
}) =>
    [
      'Vistar Gate app login',
      'Name: ${user.name}',
      'Login: ${user.email}',
      if (user.employeeCode != null) 'or employee code: ${user.employeeCode}',
      if (orgCode.isNotEmpty) 'Organisation: $orgCode',
      'Password: $password',
      'Please change it after signing in (Change Password).',
    ].join('\n');

/// A role the admin can give (key as stored, label as shown).
class GateRole {
  final String key;
  final String label;
  const GateRole(this.key, this.label);
}

/// Gate's roles, used until the server's list arrives (it sends the same).
const kGateRoles = <GateRole>[
  GateRole('admin', 'Admin'),
  GateRole('warehouse_manager', 'Warehouse Manager'),
  GateRole('wh_manager', 'Warehouse Manager (reports only)'),
  GateRole('warehouse_executive', 'Warehouse Executive'),
  GateRole('gate_security', 'Gate Security'),
  GateRole('supervisor', 'Supervisor'),
  GateRole('put_away', 'Put Away'),
];

/// Delete was refused because the login has records in Gate (gate entries,
/// approvals, history): deleting would blank their name on them. Switch the
/// login off instead. [message] is the server's explanation.
class UserHasRecords implements Exception {
  final String message;
  const UserHasRecords(this.message);
  @override
  String toString() => message;
}

/// Client-side check of the user form (the server checks the same).
String? userFormProblem({required String name, required String email, required String? role}) {
  if (name.trim().length < 2) return 'Enter the name (at least 2 characters).';
  if (!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email.trim())) return 'Enter a valid email address.';
  if (role == null || role.isEmpty) return 'Choose a role.';
  return null;
}

class AdminUsersRepository {
  final ApiClient _api;
  AdminUsersRepository(this._api);

  static String _msg(Object e) => e.toString().replaceFirst('Exception: ', '');

  /// Every login of the organisation, and the roles the admin can give.
  Future<({List<GateUserRow> users, List<GateRole> roles})> list() async {
    final res = await _api.getRaw('/admin/users');
    final data = res['data'];
    if (res['success'] != true || data is! List) {
      throw Exception(res['message']?.toString() ?? 'Could not load users.');
    }
    final rawRoles = res['roles'];
    final roles = rawRoles is List
        ? rawRoles
            .whereType<Map>()
            .map((r) => GateRole(r['key'].toString(), (r['label'] ?? r['key']).toString()))
            .toList()
        : kGateRoles;
    return (
      users: data.whereType<Map<String, dynamic>>().map(GateUserRow.fromJson).toList(),
      roles: roles.isEmpty ? kGateRoles : roles,
    );
  }

  /// A new login. No [password] = the server generates one. Returns the
  /// user and the password to hand over.
  Future<({GateUserRow user, String password})> create({
    required String name,
    required String email,
    required String role,
    String? employeeCode,
    String? password,
  }) async {
    final res = await _api.postRaw('/admin/users', data: {
      'name': name.trim(),
      'email': email.trim(),
      'role': role,
      'employeeCode': (employeeCode ?? '').trim(),
      if (password != null) 'password': password,
    });
    final data = res['data'];
    if (res['success'] != true || data is! Map || data['user'] is! Map) {
      throw Exception(res['message']?.toString() ?? 'Could not create the user.');
    }
    final generated = data['password'];
    return (
      user: GateUserRow.fromJson(Map<String, dynamic>.from(data['user'] as Map)),
      password: password ?? (generated is String ? generated : ''),
    );
  }

  /// Change any of name, email, employee code ('' clears it), role, active.
  Future<GateUserRow> update(
    String userId, {
    String? name,
    String? email,
    String? employeeCode,
    String? role,
    bool? active,
  }) async {
    final res = await _api.patchRaw('/admin/users/${Uri.encodeComponent(userId)}', data: {
      if (name != null) 'name': name.trim(),
      if (email != null) 'email': email.trim(),
      if (employeeCode != null) 'employeeCode': employeeCode.trim(),
      if (role != null) 'role': role,
      if (active != null) 'active': active,
    });
    final data = res['data'];
    if (res['success'] != true || data is! Map || data['user'] is! Map) {
      throw Exception(res['message']?.toString() ?? 'Could not save the user.');
    }
    return GateUserRow.fromJson(Map<String, dynamic>.from(data['user'] as Map));
  }

  /// Delete a login. Throws [UserHasRecords] when it has records in Gate.
  Future<void> delete(String userId) async {
    try {
      final res = await _api.deleteRaw('/admin/users/${Uri.encodeComponent(userId)}');
      if (res['success'] != true) {
        throw Exception(res['message']?.toString() ?? 'Could not delete the user.');
      }
    } catch (e) {
      final m = _msg(e);
      if (m.contains('has records in Gate')) throw UserHasRecords(m);
      rethrow;
    }
  }

  /// A new password: typed ([password]) or generated by the server.
  /// Returns the password to hand over.
  Future<String> setPassword(String userId, {String? password}) async {
    final res = await _api.postRaw(
      '/admin/users/${Uri.encodeComponent(userId)}/password',
      data: password == null ? {'generate': true} : {'password': password},
    );
    if (res['success'] != true) {
      throw Exception(res['message']?.toString() ?? 'Could not change the password.');
    }
    final data = res['data'];
    final generated = data is Map ? data['password'] : null;
    return password ?? (generated is String ? generated : '');
  }
}

final adminUsersRepositoryProvider =
    Provider<AdminUsersRepository>((ref) => AdminUsersRepository(ref.read(apiClientProvider)));
