import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../network/dio_provider.dart';
import 'session_controller.dart';
import 'session_state.dart';
import 'user_role.dart';

/// Roles & access (server migration 311): what the signed-in person may do.
///
/// The organisation's admin ticks what each role may do; the server enforces
/// every tick and sends the person's own list on GET /me/permissions. The app
/// shows menus and buttons by it. Until that list arrives -- or from a server
/// that does not have Roles & access yet -- each role's defaults below apply;
/// they are the server's defaults (generated from permissions.js), i.e. what
/// each role could do before Roles & access.
class Permissions {
  final Set<String> keys;

  /// True when the list came from the server (not the defaults below).
  final bool fromServer;

  const Permissions(this.keys, {this.fromServer = false});

  static const none = Permissions(<String>{});

  bool can(String key) => keys.contains(key);
  bool canAny(Iterable<String> any) => any.any(keys.contains);
}

/// Each built-in role's permissions before an admin changes anything.
const Map<UserRole, Set<String>> kRoleDefaults = {
  UserRole.admin: {
    'screens.gate',
    'screens.reconciliation',
    'screens.reports',
    'screens.supervisor',
    'screens.put_away',
    'gate_entry.view',
    'gate_entry.create',
    'gate_entry.edit',
    'gate_entry.backdate',
    'gate_entry.gate_out',
    'gate_entry.verify',
    'gate_entry.approve',
    'gate_entry.close',
    'gate_entry.grn_exempt',
    'gate_entry.delete',
    'gate_entry.deleted_view',
    'gate_entry.release_blocked',
    'gate_entry.blocked_list',
    'reconciliation.view',
    'reconciliation.run',
    'reconciliation.sap_upload',
    'reconciliation.resolve',
    'reports.dashboard_kpis',
    'reports.manager_dashboard',
    'reports.security_dashboard',
    'reports.view',
    'vendor_master.view',
    'vendor_master.edit',
    'vendor_master.import',
    'vehicle_reports.view',
    'vehicle_reports.remove',
    'vehicle_reports.link',
    'vehicle_tracking.view',
    'vehicle_tracking.record',
    'vehicle_tracking.record_any',
    'vehicle_tracking.revise_any',
    'vehicle_tracking.dashboard',
    'vehicle_tracking.close_trip',
    'vehicle_tracking.setup',
    'stock.view',
    'stock.dispatch',
    'stock.reports',
    'stock.settings',
    'supervisor.view',
    'supervisor.act',
    'putaway.view',
    'putaway.act',
    'putaway.settings',
    'admin.users',
    'admin.roles',
  },
  UserRole.warehouseManager: {
    'screens.gate',
    'screens.reconciliation',
    'screens.reports',
    'gate_entry.view',
    'gate_entry.approve',
    'gate_entry.close',
    'gate_entry.grn_exempt',
    'reconciliation.view',
    'reconciliation.run',
    'reconciliation.sap_upload',
    'reconciliation.resolve',
    'reports.dashboard_kpis',
    'reports.manager_dashboard',
    'reports.security_dashboard',
    'reports.view',
    'vendor_master.view',
    'vendor_master.edit',
    'vehicle_reports.view',
    'vehicle_tracking.view',
    'vehicle_tracking.record',
    'vehicle_tracking.dashboard',
    'stock.view',
    'stock.dispatch',
    'stock.reports',
    'supervisor.view',
    'putaway.view',
  },
  UserRole.whMgr: {
    'screens.gate',
    'screens.reconciliation',
    'screens.reports',
    'gate_entry.view',
    'gate_entry.grn_exempt',
    'reconciliation.view',
    'reports.dashboard_kpis',
    'reports.manager_dashboard',
    'reports.security_dashboard',
    'reports.view',
    'vendor_master.view',
    'vendor_master.edit',
    'vehicle_reports.view',
    'vehicle_tracking.view',
    'vehicle_tracking.record',
    'vehicle_tracking.dashboard',
    'stock.view',
    'stock.dispatch',
    'stock.reports',
    'supervisor.view',
    'putaway.view',
  },
  UserRole.warehouseExecutive: {
    'screens.gate',
    'screens.reconciliation',
    'screens.reports',
    'gate_entry.view',
    'gate_entry.create',
    'gate_entry.gate_out',
    'gate_entry.verify',
    'reconciliation.view',
    'reconciliation.run',
    'reports.dashboard_kpis',
    'reports.security_dashboard',
    'vehicle_reports.view',
    'vehicle_reports.remove',
    'vehicle_tracking.view',
    'vehicle_tracking.record',
    'stock.view',
    'stock.dispatch',
  },
  UserRole.gateSecurity: {
    'screens.gate',
    'gate_entry.view',
    'gate_entry.create',
    'gate_entry.gate_out',
    'reconciliation.view',
    'reports.security_dashboard',
    'vehicle_reports.view',
    'vehicle_reports.remove',
    'vehicle_tracking.view',
    'vehicle_tracking.record',
    'stock.view',
  },
  UserRole.supervisor: {
    'screens.supervisor',
    'gate_entry.view',
    'reconciliation.view',
    'vehicle_tracking.view',
    'vehicle_tracking.record',
    'supervisor.view',
    'supervisor.act',
    'putaway.view',
  },
  UserRole.putAway: {
    'screens.put_away',
    'gate_entry.view',
    'reconciliation.view',
    'putaway.view',
    'putaway.act',
  },
};

/// The person's list from the server; null when there is none to be had
/// (signed out, an older server, offline): then the role's defaults apply.
/// Fetched again every 5 minutes and when the app comes back to the front, so
/// an admin's change reaches the menus without signing out (the server
/// applies it on the very next request anyway).
final FutureProvider<Set<String>?> serverPermissionsProvider = FutureProvider<Set<String>?>((ref) async {
  final session = ref.watch(sessionControllerProvider);
  if (session is! Authenticated) return null;
  final timer = Timer(const Duration(minutes: 5), ref.invalidateSelf);
  ref.onDispose(timer.cancel);
  final lifecycle = AppLifecycleListener(onResume: ref.invalidateSelf);
  ref.onDispose(lifecycle.dispose);
  try {
    final res = await ref.read(apiClientProvider).getRaw('/me/permissions');
    final data = res['data'];
    final list = data is Map ? data['permissions'] : null;
    if (res['success'] != true || list is! List) return null;
    return list.map((e) => e.toString()).toSet();
  } catch (_) {
    return null;
  }
});

/// What the signed-in person may do, now.
final permissionsProvider = Provider<Permissions>((ref) {
  final session = ref.watch(sessionControllerProvider);
  if (session is! Authenticated) return Permissions.none;
  // While loading again, keep the last list (no flicker of menus).
  final server = ref.watch(serverPermissionsProvider).valueOrNull;
  if (server != null) return Permissions(server, fromServer: true);
  return Permissions(kRoleDefaults[session.role] ?? const <String>{});
});
