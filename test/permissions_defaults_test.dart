import 'package:flutter_test/flutter_test.dart';
import 'package:gate_reco_app/core/auth/permissions.dart';
import 'package:gate_reco_app/core/auth/user_role.dart';

/// Roles & access: with nothing changed by an admin, every role sees the same
/// menus and buttons as before. Each `old` below is the role rule the app
/// used before (copied from the code it replaced); `now` is the permission
/// that replaced it. Where they differ, the old rule showed a button the
/// server refused for that role -- listed in [refusedByServer].
void main() {
  bool m(UserRole r) => r == UserRole.warehouseManager || r == UserRole.whMgr;
  bool am(UserRole r) => r == UserRole.admin || m(r);

  final rules = <String, (bool Function(UserRole) old, String now)>{
    'menu: main screens': ((r) => r != UserRole.supervisor && r != UserRole.putAway, 'screens.gate'),
    'menu: reconciliation': ((r) => r != UserRole.gateSecurity && r != UserRole.supervisor && r != UserRole.putAway, 'screens.reconciliation'),
    'menu: reports': ((r) => r != UserRole.gateSecurity && r != UserRole.supervisor && r != UserRole.putAway, 'screens.reports'),
    'menu: vendor master': (am, 'vendor_master.view'),
    'menu: deleted entries': ((r) => r == UserRole.admin, 'gate_entry.deleted_view'),
    'menu: users': ((r) => r == UserRole.admin, 'admin.users'),
    'menu: dock & check': ((r) => r == UserRole.admin || r == UserRole.supervisor, 'screens.supervisor'),
    'menu: put away': ((r) => r == UserRole.admin || r == UserRole.putAway, 'screens.put_away'),
    'menu: vehicle tracking (when on)': ((r) => r != UserRole.putAway, 'vehicle_tracking.view'),
    'menu: stock (when on)': ((r) => r != UserRole.supervisor && r != UserRole.putAway, 'stock.view'),
    'sidebar: tracking set-up': ((r) => r == UserRole.admin, 'vehicle_tracking.setup'),
    'sidebar: stock settings': ((r) => r == UserRole.admin, 'stock.settings'),
    'gate entry: new (list)': ((r) => r == UserRole.gateSecurity || r == UserRole.admin, 'gate_entry.create'),
    'gate entry: edit': (am, 'gate_entry.edit'),
    'gate entry: delete': ((r) => r == UserRole.admin, 'gate_entry.delete'),
    'gate entry: verify': ((r) => r == UserRole.warehouseExecutive || am(r), 'gate_entry.verify'),
    'gate entry: approve': (am, 'gate_entry.approve'),
    'gate entry: close': (am, 'gate_entry.close'),
    'gate entry: gate out / scan DC': ((r) => r == UserRole.gateSecurity || r == UserRole.warehouseExecutive || am(r), 'gate_entry.gate_out'),
    'gate entry: backdate': ((r) => r == UserRole.admin, 'gate_entry.backdate'),
    'at gate: make entry': ((r) => r == UserRole.gateSecurity || r == UserRole.warehouseExecutive || r == UserRole.admin, 'gate_entry.create'),
    'at gate: remove': ((r) => r == UserRole.gateSecurity || r == UserRole.warehouseExecutive || r == UserRole.admin, 'vehicle_reports.remove'),
    'at gate: QR code': ((r) => r == UserRole.admin, 'vehicle_reports.link'),
    'reco: SAP import': (am, 'reconciliation.sap_upload'),
    'reco: resolve': (am, 'reconciliation.resolve'),
    'stock: reports': (am, 'stock.reports'),
    'supervisor: act': ((r) => r == UserRole.admin || r == UserRole.supervisor, 'supervisor.act'),
    'put away: act': ((r) => r == UserRole.admin || r == UserRole.putAway, 'putaway.act'),
    'trips: close trip': ((r) => r == UserRole.admin, 'vehicle_tracking.close_trip'),
    'trips: dashboard': (am, 'vehicle_tracking.dashboard'),
    'vendors: import': ((r) => r == UserRole.admin, 'vendor_master.import'),
    'vendors: add/edit/delete': (am, 'vendor_master.edit'),
  };

  // Old rule showed it; the server refused it for that role -- the button
  // only ever produced an error. These disappear; nothing new appears.
  final refusedByServer = <String, Set<UserRole>>{
    'gate entry: edit': {UserRole.warehouseManager, UserRole.whMgr},
    'gate entry: verify': {UserRole.warehouseManager, UserRole.whMgr},
    'gate entry: approve': {UserRole.whMgr},
    'gate entry: close': {UserRole.whMgr},
    'gate entry: gate out / scan DC': {UserRole.warehouseManager, UserRole.whMgr},
    'reco: SAP import': {UserRole.whMgr},
    'reco: resolve': {UserRole.whMgr},
  };

  // The button is on a screen this role does not get (Warehouse Executive
  // has its own Gate Entry list, without New), so the tick shows nothing.
  final notOnTheirScreen = <String, Set<UserRole>>{
    'gate entry: new (list)': {UserRole.warehouseExecutive},
  };

  for (final role in UserRole.values) {
    test('${role.label}: same menus and buttons as before', () {
      final p = Permissions(kRoleDefaults[role]!);
      for (final e in rules.entries) {
        final (old, key) = e.value;
        if (notOnTheirScreen[e.key]?.contains(role) ?? false) continue;
        final expected = old(role) && !(refusedByServer[e.key]?.contains(role) ?? false);
        expect(p.can(key), expected, reason: '${e.key} for ${role.label}');
      }
    });
  }

  test('every role has defaults; Admin keeps Users and Roles & access', () {
    for (final r in UserRole.values) {
      expect(kRoleDefaults[r], isNotNull, reason: r.label);
    }
    expect(kRoleDefaults[UserRole.admin], containsAll(['admin.users', 'admin.roles']));
  });
}
