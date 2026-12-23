// ignore_for_file: uri_does_not_exist, creation_with_non_type

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/auth/presentation/login_page.dart';
import '../../features/dashboard/presentation/dashboard_page.dart';
import '../../features/dashboard/presentation/controllers/dashboard_controller.dart';
import '../../features/warehouse/presentation/controllers/warehouse_providers.dart';
import '../../features/gate_entry/presentation/count_sheets_page.dart';
import '../../features/gate_entry/presentation/deleted_gate_entries_page.dart';
import '../../features/gate_entry/presentation/gate_entry_page.dart';
import '../../features/reconciliation/presentation/reco_page.dart';
import '../../features/reports/presentation/reports_page.dart';
import '../../features/vendor/presentation/vendor_master_page.dart';
import '../../features/admin_users/presentation/users_page.dart';
import '../../features/approvals/presentation/approvals_page.dart';
import '../../features/approvals/presentation/blocked_materials_page.dart';
import '../../features/admin_roles/presentation/roles_page.dart';
import '../ui/widgets/no_access_page.dart';
import '../auth/session_controller.dart';
import '../auth/permissions.dart';
import '../auth/session_state.dart';
import '../telemetry/telemetry.dart';
import '../ui/widgets/app_scaffold.dart';
import '../../features/vehicle_reports/presentation/vehicles_at_gate_page.dart';
import '../../features/vehicle_tracking/presentation/vehicle_tracking_page.dart';
import '../../features/stock/presentation/stock_page.dart';
import '../../features/supervisor/presentation/supervisor_page.dart';
import '../../features/put_away/presentation/put_away_page.dart';

/// Reports each screen the router shows to usage analytics (by route
/// pattern; see Telemetry.screen).
GoRouter _withScreenViews(Ref ref, GoRouter router) {
  if (!Telemetry.enabled) return router;
  // The delegate, not the route-information provider: it also hears the
  // location changes a redirect makes (sign-in landing on the dashboard).
  void report() {
    try {
      Telemetry.screen(router.routerDelegate.currentConfiguration.uri.toString());
    } catch (_) {
      // No configuration yet; the next change reports.
    }
  }

  router.routerDelegate.addListener(report);
  ref.onDispose(() => router.routerDelegate.removeListener(report));
  // The listener only hears changes: report the starting screen too.
  WidgetsBinding.instance.addPostFrameCallback((_) => report());
  return router;
}

final routerProvider = Provider<GoRouter>((ref) {
  return _withScreenViews(ref, GoRouter(
    initialLocation: '/login',
    refreshListenable: _RouterRefresh(ref),
    redirect: (context, state) {
      final session = ref.read(sessionControllerProvider);

      // While the stored token is being verified on startup/refresh, do not
      // bounce the user to /login. Once restore resolves to Authenticated or
      // Unauthenticated the router refresh listener will re-evaluate.
      if (session is SessionLoading) return null;

      final goingToLogin = state.matchedLocation == '/login';
      final authed = session is Authenticated;
      // Screens follow Roles & access (permissions.dart). The server
      // refuses what a role may not do anyway; this keeps people out of
      // screens that would only show errors.
      final perms = ref.read(permissionsProvider);
      final loc = state.matchedLocation;

      if (!authed && !goingToLogin) return '/login';
      final home = homeFor(perms);
      if (authed && goingToLogin) return home;
      if (!authed) return null;
      if (loc == '/app/no-access') return home == loc ? null : home;
      // Without the main screens (Supervisor and Put Away by default): only
      // their own; everything else sends them home.
      if (!perms.can('screens.gate')) {
        final own = (loc.startsWith('/app/supervisor') && perms.can('screens.supervisor')) ||
            (loc.startsWith('/app/put-away') && perms.can('screens.put_away')) ||
            (loc.startsWith('/app/trips') && perms.can('vehicle_tracking.view')) ||
            (loc == '/app/approvals' && perms.can('gate_entry.release_blocked'));
        return own ? null : home;
      }
      final allowed = switch (loc) {
        _ when loc.startsWith('/app/supervisor') => perms.can('screens.supervisor'),
        _ when loc.startsWith('/app/put-away') => perms.can('screens.put_away'),
        '/app/reconciliation' => perms.can('screens.reconciliation'),
        '/app/reports' => perms.can('screens.reports'),
        '/app/vendor-master' => perms.can('vendor_master.view'),
        '/app/deleted-gate-entries' => perms.can('gate_entry.deleted_view'),
        '/app/users' => perms.can('admin.users'),
        '/app/roles' => perms.can('admin.roles'),
        '/app/approvals' => perms.canAny(const ['gate_entry.create', 'gate_entry.release_blocked']),
        '/app/blocked-materials' => perms.can('gate_entry.blocked_list'),
        _ => true,
      };
      if (!allowed) return '/app/dashboard';

      return null;
    },
    routes: [
      GoRoute(path: '/login', builder: (context, state) => const LoginPage()),
      ShellRoute(
        builder: (context, state, child) {
          return AppScaffold(
            selectedIndex: _indexFromLocation(state.matchedLocation),
            onSelect: (i) {
              switch (i) {
                case 0:
                  ref.invalidate(dashboardControllerProvider);
                  ref.invalidate(warehouseDashboardProvider);
                  ref.invalidate(warehouseReconciliationSummaryProvider);
                  ref.invalidate(warehouseManagerDashboardSummaryProvider);
                  ref.invalidate(warehouseManagerReconciliationsProvider);
                  context.go('/app/dashboard');
                  break;
                case 1:
                  context.go('/app/gate-entry');
                  break;
                case 2:
                  context.go('/app/reconciliation');
                  break;
                case 3:
                  context.go('/app/reports');
                  break;
                case 4:
                  context.go('/app/vendor-master');
                  break;
                case 5:
                  context.go('/app/deleted-gate-entries');
                  break;
                case 6:
                  context.go('/app/count-sheets');
                  break;
                case 7:
                  context.go('/app/at-gate');
                  break;
                case 8:
                  context.go('/app/trips');
                  break;
                case 9:
                  context.go('/app/stock');
                  break;
                case 10:
                  context.go('/app/supervisor');
                  break;
                case 11:
                  context.go('/app/put-away');
                  break;
                case 12:
                  context.go('/app/users');
                  break;
                case 13:
                  context.go('/app/roles');
                  break;
                case 14:
                  context.go('/app/approvals');
                  break;
                case 15:
                  context.go('/app/blocked-materials');
                  break;
              }
            },
            child: child,
          );
        },
        routes: [
          GoRoute(
            path: '/app/dashboard',
            builder: (context, state) => const DashboardPage(),
          ),
          GoRoute(
            path: '/app/gate-entry',
            builder: (context, state) => const GateEntryPage(),
          ),
          GoRoute(
            path: '/app/reconciliation',
            builder: (context, state) => const RecoPage(),
          ),
          GoRoute(
            path: '/app/reports',
            builder: (context, state) => const ReportsPage(),
          ),
          GoRoute(
            path: '/app/vendor-master',
            builder: (context, state) => const VendorMasterPage(),
          ),
          GoRoute(
            path: '/app/count-sheets',
            builder: (context, state) => const CountSheetsPage(),
          ),
          // Vehicles reported outside the gate (driver's QR form).
          GoRoute(
            path: '/app/at-gate',
            builder: (context, state) => const VehiclesAtGatePage(),
          ),
          // Vehicle tracking: checkpoints and trip times (admin switches it on).
          GoRoute(
            path: '/app/trips',
            builder: (context, state) => const VehicleTrackingPage(),
          ),
          // Stock per count sheet and dispatch against it (admin switches it on).
          GoRoute(
            path: '/app/supervisor',
            builder: (context, state) => const SupervisorScreen(),
          ),
          GoRoute(
            path: '/app/put-away',
            builder: (context, state) => const PutAwayScreen(),
          ),
          GoRoute(
            path: '/app/stock',
            builder: (context, state) => const StockScreen(),
          ),
          GoRoute(
            path: '/app/deleted-gate-entries',
            builder: (context, state) => const DeletedGateEntriesPage(),
          ),
          GoRoute(
            path: '/app/users',
            builder: (context, state) => const UsersPage(),
          ),
          GoRoute(
            path: '/app/roles',
            builder: (context, state) => const RolesPage(),
          ),
          // Entries with a blocked material, and the list of those materials.
          GoRoute(
            path: '/app/approvals',
            builder: (context, state) => const ApprovalsPage(),
          ),
          GoRoute(
            path: '/app/blocked-materials',
            builder: (context, state) => const BlockedMaterialsPage(),
          ),
          // Someone whose role has no screen at all.
          GoRoute(
            path: '/app/no-access',
            builder: (context, state) => const NoAccessPage(),
          ),
        ],
      ),
    ],
  ));
});

int _indexFromLocation(String location) {
  if (location.startsWith('/app/gate-entry')) return 1;
  if (location.startsWith('/app/reconciliation')) return 2;
  if (location.startsWith('/app/reports')) return 3;
  if (location.startsWith('/app/vendor-master')) return 4;
  if (location.startsWith('/app/deleted-gate-entries')) return 5;
  if (location.startsWith('/app/count-sheets')) return 6;
  if (location.startsWith('/app/at-gate')) return 7;
  if (location.startsWith('/app/trips')) return 8;
  if (location.startsWith('/app/stock')) return 9;
  if (location.startsWith('/app/supervisor')) return 10;
  if (location.startsWith('/app/put-away')) return 11;
  if (location.startsWith('/app/users')) return 12;
  if (location.startsWith('/app/roles')) return 13;
  if (location.startsWith('/app/approvals')) return 14;
  if (location.startsWith('/app/blocked-materials')) return 15;
  return 0;
}

/// Where a person lands after sign-in: the dashboard, or their own screen
/// when their role has no main screens (Supervisor, Put Away by default).
String homeFor(Permissions perms) {
  if (perms.can('screens.gate')) return '/app/dashboard';
  if (perms.can('screens.supervisor')) return '/app/supervisor';
  if (perms.can('screens.put_away')) return '/app/put-away';
  if (perms.can('vehicle_tracking.view')) return '/app/trips';
  return '/app/no-access';
}

/// Forces router refresh when session changes
class _RouterRefresh extends ChangeNotifier {
  _RouterRefresh(this.ref) {
    ref.listen<SessionState>(
      sessionControllerProvider,
      (_, __) => notifyListeners(),
    );
    // An admin's change to this person's role moves them off a screen
    // they no longer have.
    ref.listen<Permissions>(
      permissionsProvider,
      (before, now) {
        if (before?.keys.length != now.keys.length || !(before?.keys.containsAll(now.keys) ?? false)) {
          notifyListeners();
        }
      },
    );
  }
  final Ref ref;
}


