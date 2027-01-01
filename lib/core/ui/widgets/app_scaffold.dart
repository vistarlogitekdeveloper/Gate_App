import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/session_controller.dart';
import '../../auth/session_state.dart';
import '../../auth/permissions.dart';
import '../../../features/vehicle_tracking/data/vtt_repository.dart';
import '../../../features/stock/data/stock_repository.dart';
import '../../../features/approvals/data/approvals_repository.dart';
import '../../../features/approvals/presentation/approval_notice.dart';
import '../../../features/gate_entry/presentation/waiting_entries_page.dart';
import '../responsive.dart';
import '../theme.dart';
import 'logout_action.dart';
import 'theme_toggle_button.dart';
import 'vistar_assets.dart';
import 'vistar_background.dart';

/// Shell that wraps every authenticated screen. Renders a premium dark/light
/// sidebar + topbar on desktop & tablet, and a bottom-nav layout on mobile.
class AppScaffold extends ConsumerWidget {
  final Widget child;
  final int selectedIndex;
  final void Function(int index) onSelect;

  const AppScaffold({
    super.key,
    required this.child,
    required this.selectedIndex,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionControllerProvider);
    // The menu follows Roles & access (permissions.dart); the defaults are
    // the menus each role had before.
    final perms = ref.watch(permissionsProvider);
    final showReconciliation = perms.can('screens.reconciliation');
    final showReports = perms.can('screens.reports');
    final showVendorMaster = perms.can('vendor_master.view');
    final showDeletedEntries = perms.can('gate_entry.deleted_view');
    final showUsers = perms.can('admin.users');
    final showRoles = perms.can('admin.roles');
    // Vehicle tracking (8): once the organisation's admin has switched it on.
    // On the desktop sidebar whoever sets it up always sees it.
    final trackingOn = (ref.watch(vttSettingsProvider).valueOrNull?.enabled ?? false) &&
        perms.can('vehicle_tracking.view');
    // Stock (9): likewise, once switched on.
    final stockOn = (ref.watch(stockSettingsProvider).valueOrNull?.enabled ?? false) &&
        perms.can('stock.view');
    // Approvals (14) and Blocked Materials (15): where the organisation has
    // blocked materials on. Approvals is for those who decide, and for those
    // whose entries wait there.
    final approvals = ref.watch(approvalStatusProvider);
    final showApprovals = approvals.enabled &&
        perms.canAny(const ['gate_entry.create', 'gate_entry.release_blocked']);
    final showBlockedList = approvals.enabled && perms.can('gate_entry.blocked_list');
    final badges = {if (approvals.badge > 0) 14: approvals.badge};
    final child = ApprovalNotice(
      onOpen: () => onSelect(14),
      child: WaitingEntriesBar(child: this.child),
    );
    // Without the main screens (Supervisor and Put Away by default) a person
    // sees only their own: Dock & Check (10), Put Away (11), and Vehicle
    // Tracking when it is on.
    final limited = perms.can('screens.gate')
        ? null
        : <int>[
            if (perms.can('screens.supervisor')) 10,
            if (perms.can('screens.put_away')) 11,
            if (trackingOn) 8,
            if (approvals.enabled && perms.can('gate_entry.release_blocked')) 14,
          ];
    // At Gate (7) sits next to Gate Entry: vehicles waiting outside.
    final visibleIndexes = limited ??
        <int>[
          0,
          1,
          7,
          if (showApprovals) 14,
          if (trackingOn) 8,
          if (stockOn) 9,
          if (showReconciliation) 2,
          if (showReports) 3,
          if (showVendorMaster) 4,
          if (showBlockedList) 15,
          if (showDeletedEntries) 5,
        ];
    // Count Sheets (6) is a sidebar item only; on the bottom bar it belongs
    // to Gate Entry, where its button lives.
    // (No screens at all: an admin took them all away -- the page says so.)
    final navigationIndex = visibleIndexes.isEmpty
        ? 0
        : visibleIndexes
            .indexOf(selectedIndex == 6 ? 1 : selectedIndex)
            .clamp(0, visibleIndexes.length - 1);

    final device = deviceClass(context);
    final desktop = device == DeviceClass.desktop || device == DeviceClass.wide;

    if (desktop) {
      return Scaffold(
        body: VistarBackground(
          child: SafeArea(
            child: Row(
              children: [
                _DesktopSidebar(
                  selectedIndex: selectedIndex,
                  onSelect: onSelect,
                  showReconciliation: showReconciliation,
                  showReports: showReports,
                  showVendorMaster: showVendorMaster,
                  showDeletedEntries: showDeletedEntries,
                  showTracking: trackingOn || perms.can('vehicle_tracking.setup'),
                  showStock: stockOn || perms.can('stock.settings'),
                  showSupervisor: perms.can('screens.supervisor'),
                  showPutAway: perms.can('screens.put_away'),
                  showUsers: showUsers,
                  showRoles: showRoles,
                  showApprovals: showApprovals,
                  showBlockedList: showBlockedList,
                  badges: badges,
                  only: limited,
                  authed: session is Authenticated ? session : null,
                ),
                // Wrap the routed child in a fresh transparent Material so
                // the nested dashboard Scaffold + AppBar gets a clean
                // Material/hit-test context inside Expanded. Without this
                // wrap, Flutter web on desktop occasionally fails to route
                // pointer events through the nested-transparent-Scaffold
                // chain (Stack → Row → Expanded → transparent Scaffold).
                Expanded(
                  child: Material(
                    type: MaterialType.transparency,
                    child: child,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    // One screen only (put away): no bottom bar; the page has its own sign out.
    if (limited != null && limited.length < 2) {
      return Scaffold(
        body: VistarBackground(child: SafeArea(child: child)),
      );
    }
    if (limited != null) {
      return Scaffold(
        extendBody: true,
        body: VistarBackground(child: SafeArea(bottom: false, child: child)),
        bottomNavigationBar: NavigationBar(
          selectedIndex: navigationIndex,
          onDestinationSelected: (i) => onSelect(visibleIndexes[i]),
          indicatorColor: VistarTokens.pink.withValues(alpha: 0.16),
          destinations: [
            for (final i in limited)
              NavigationDestination(
                icon: _badged(badges[i], Icon(navItems[i]!.$1)),
                selectedIcon: _badged(badges[i], Icon(navItems[i]!.$2)),
                label: navItems[i]!.$4,
              ),
          ],
        ),
      );
    }

    // Tablet & mobile — bottom nav + page child.
    return Scaffold(
      extendBody: true,
      body: VistarBackground(child: SafeArea(bottom: false, child: child)),
      bottomNavigationBar: _MobileNavBar(
        // Count Sheets belongs to Gate Entry on a phone (its button lives there).
        items: [
          ...visibleIndexes,
          if (perms.can('screens.supervisor')) 10,
          if (perms.can('screens.put_away')) 11,
          if (showUsers) 12,
          if (showRoles) 13,
        ],
        badges: badges,
        current: selectedIndex == 6 ? 1 : selectedIndex,
        onSelect: onSelect,
      ),
    );
  }
}

/// Menu items by index: (icon, selected icon, sidebar label, bottom-bar label).
/// Every screen of the shell: icon, selected icon, sidebar label, short
/// label (phone).
const navItems = <int, (IconData, IconData, String, String)>{
  0: (Icons.dashboard_outlined, Icons.dashboard, 'Dashboard', 'Dashboard'),
  1: (Icons.local_shipping_outlined, Icons.local_shipping, 'Gate Entry', 'Gate Entry'),
  2: (Icons.rule_folder_outlined, Icons.rule_folder, 'Reconciliation', 'Reco'),
  3: (Icons.bar_chart_outlined, Icons.bar_chart, 'Reports', 'Reports'),
  4: (Icons.store_outlined, Icons.store, 'Vendor Master', 'Vendors'),
  5: (Icons.delete_sweep_outlined, Icons.delete_sweep, 'Deleted Entries', 'Deleted'),
  6: (Icons.list_alt_outlined, Icons.list_alt, 'Count Sheets', 'Count Sheets'),
  7: (Icons.departure_board_outlined, Icons.departure_board, 'Vehicles at Gate', 'At Gate'),
  8: (Icons.route_outlined, Icons.route, 'Vehicle Tracking', 'Trips'),
  9: (Icons.inventory_2_outlined, Icons.inventory_2, 'Stock', 'Stock'),
  10: (Icons.warehouse_outlined, Icons.warehouse, 'Dock & Check', 'Dock & Check'),
  11: (Icons.shelves, Icons.shelves, 'Put Away', 'Put Away'),
  12: (Icons.manage_accounts_outlined, Icons.manage_accounts, 'Users', 'Users'),
  13: (Icons.admin_panel_settings_outlined, Icons.admin_panel_settings, 'Roles & access', 'Roles'),
  14: (Icons.approval_outlined, Icons.approval, 'Approvals', 'Approvals'),
  15: (Icons.block_outlined, Icons.block, 'Blocked Materials', 'Blocked'),
};

/// [icon] with a count on it; just the icon when there is nothing to count.
Widget _badged(int? count, Widget icon) =>
    count == null ? icon : Badge.count(count: count, child: icon);

/// Phone bottom bar: at most 5 items, every one labelled. With more screens
/// than that, the first 4 stay and the rest go under "More" (a list with
/// their full names).
class _MobileNavBar extends StatelessWidget {
  final List<int> items;
  final Map<int, int> badges;
  final int current;
  final void Function(int index) onSelect;

  const _MobileNavBar({required this.items, this.badges = const {}, required this.current, required this.onSelect});

  static const _max = 5;

  Future<void> _more(BuildContext context, List<int> rest) async {
    final theme = Theme.of(context);
    final picked = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.only(bottom: 8),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
              child: Text('More', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
            ),
            for (final i in rest)
              ListTile(
                leading: _badged(badges[i], Icon(i == current ? navItems[i]!.$2 : navItems[i]!.$1)),
                title: Text(navItems[i]!.$3),
                selected: i == current,
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(ctx).pop(i),
              ),
          ],
        ),
      ),
    );
    if (picked != null) onSelect(picked);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final overflow = items.length > _max;
    final primary = overflow ? items.take(_max - 1).toList() : items;
    final rest = overflow ? items.skip(_max - 1).toList() : const <int>[];
    // A count on a screen under More shows on More.
    final inRest = rest.fold<int>(0, (n, i) => n + (badges[i] ?? 0));
    final restCount = inRest == 0 ? null : inRest;
    var selected = primary.indexOf(current);
    if (selected < 0) selected = rest.contains(current) ? primary.length : 0;

    return Container(
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border(top: BorderSide(color: theme.colorScheme.outlineVariant)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.45 : 0.06),
            blurRadius: 24,
            offset: const Offset(0, -8),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: NavigationBar(
          selectedIndex: selected,
          onDestinationSelected: (i) => i < primary.length ? onSelect(primary[i]) : _more(context, rest),
          labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
          height: 68,
          backgroundColor: Colors.transparent,
          surfaceTintColor: Colors.transparent,
          indicatorColor: VistarTokens.pink.withValues(alpha: 0.16),
          destinations: [
            for (final i in primary)
              NavigationDestination(
                icon: _badged(badges[i], Icon(navItems[i]!.$1)),
                selectedIcon: _badged(badges[i], Icon(navItems[i]!.$2)),
                label: navItems[i]!.$4,
              ),
            if (overflow)
              NavigationDestination(
                icon: _badged(restCount, const Icon(Icons.menu_outlined)),
                selectedIcon: _badged(restCount, const Icon(Icons.menu_open_outlined)),
                label: 'More',
              ),
          ],
        ),
      ),
    );
  }
}

class _DesktopSidebar extends StatelessWidget {
  final int selectedIndex;
  final void Function(int index) onSelect;
  final bool showReconciliation;
  final bool showReports;
  final bool showVendorMaster;
  final bool showDeletedEntries;
  final bool showTracking;
  final bool showStock;
  final bool showSupervisor;
  final bool showPutAway;
  final bool showUsers;
  final bool showRoles;
  final bool showApprovals;
  final bool showBlockedList;
  final Map<int, int> badges;
  final List<int>? only;
  final Authenticated? authed;

  const _DesktopSidebar({
    required this.selectedIndex,
    required this.onSelect,
    required this.showReconciliation,
    required this.showReports,
    required this.showVendorMaster,
    required this.showDeletedEntries,
    required this.showTracking,
    required this.showStock,
    required this.showSupervisor,
    required this.showPutAway,
    required this.showUsers,
    required this.showRoles,
    required this.showApprovals,
    required this.showBlockedList,
    required this.badges,
    required this.only,
    required this.authed,
  });

  Widget _item(int i) => _SidebarItem(
        icon: navItems[i]!.$1,
        activeIcon: navItems[i]!.$2,
        label: navItems[i]!.$3,
        count: badges[i],
        isSelected: selectedIndex == i,
        onTap: () => onSelect(i),
      );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final width = MediaQuery.sizeOf(context).width >= Breakpoints.wide
        ? 268.0
        : 248.0;

    return Container(
      width: width,
      decoration: BoxDecoration(
        color: isDark
            ? VistarTokens.darkBg2.withValues(alpha: 0.85)
            : theme.colorScheme.surface,
        border: Border(
          right: BorderSide(color: theme.colorScheme.outlineVariant),
        ),
      ),
      child: Column(
        children: [
          // Brand
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: VistarTokens.pink.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Image.asset(
                    VistarAssets.sMark,
                    fit: BoxFit.contain,
                    cacheWidth: 132,
                    cacheHeight: 132,
                    errorBuilder: (_, __, ___) => const Icon(
                      Icons.flash_on,
                      color: VistarTokens.pink,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Vistar',
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.4,
                        ),
                      ),
                      Text(
                        'Gate Reco',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                          letterSpacing: 0.4,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Divider(color: theme.colorScheme.outlineVariant, height: 1),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
              children: only != null
                  ? [const _SectionLabel(label: 'OPERATIONS'), for (final i in only!) _item(i)]
                  : [
                const _SectionLabel(label: 'OPERATIONS'),
                _SidebarItem(
                  icon: Icons.dashboard_outlined,
                  activeIcon: Icons.dashboard,
                  label: 'Dashboard',
                  isSelected: selectedIndex == 0,
                  onTap: () => onSelect(0),
                ),
                _SidebarItem(
                  icon: Icons.local_shipping_outlined,
                  activeIcon: Icons.local_shipping,
                  label: 'Gate Entry',
                  isSelected: selectedIndex == 1,
                  onTap: () => onSelect(1),
                ),
                _SidebarItem(
                  icon: Icons.departure_board_outlined,
                  activeIcon: Icons.departure_board,
                  label: 'Vehicles at Gate',
                  isSelected: selectedIndex == 7,
                  onTap: () => onSelect(7),
                ),
                if (showApprovals) _item(14),
                if (showTracking)
                  _SidebarItem(
                    icon: Icons.route_outlined,
                    activeIcon: Icons.route,
                    label: 'Vehicle Tracking',
                    isSelected: selectedIndex == 8,
                    onTap: () => onSelect(8),
                  ),
                if (showStock)
                  _SidebarItem(
                    icon: Icons.inventory_2_outlined,
                    activeIcon: Icons.inventory_2,
                    label: 'Stock',
                    isSelected: selectedIndex == 9,
                    onTap: () => onSelect(9),
                  ),
                _SidebarItem(
                  icon: Icons.list_alt_outlined,
                  activeIcon: Icons.list_alt,
                  label: 'Count Sheets',
                  isSelected: selectedIndex == 6,
                  onTap: () => onSelect(6),
                ),
                if (showSupervisor) _item(10),
                if (showPutAway) _item(11),
                if (showReconciliation) ...[
                  const SizedBox(height: 24),
                  const _SectionLabel(label: 'SAP GRN'),
                  _SidebarItem(
                    icon: Icons.rule_folder_outlined,
                    activeIcon: Icons.rule_folder,
                    label: 'Reconciliation',
                    isSelected: selectedIndex == 2,
                    onTap: () => onSelect(2),
                  ),
                ],
                if (showReports) ...[
                  const SizedBox(height: 24),
                  const _SectionLabel(label: 'ANALYTICS'),
                  _SidebarItem(
                    icon: Icons.bar_chart_outlined,
                    activeIcon: Icons.bar_chart,
                    label: 'Reports',
                    isSelected: selectedIndex == 3,
                    onTap: () => onSelect(3),
                  ),
                ],
                if (showVendorMaster || showBlockedList || showDeletedEntries || showUsers || showRoles) ...[
                  const SizedBox(height: 24),
                  const _SectionLabel(label: 'ADMIN'),
                ],
                if (showVendorMaster) ...[
                  _SidebarItem(
                    icon: Icons.store_outlined,
                    activeIcon: Icons.store,
                    label: 'Vendor Master',
                    isSelected: selectedIndex == 4,
                    onTap: () => onSelect(4),
                  ),
                ],
                if (showBlockedList) _item(15),
                if (showDeletedEntries)
                  _SidebarItem(
                    icon: Icons.delete_sweep_outlined,
                    activeIcon: Icons.delete_sweep,
                    label: 'Deleted Entries',
                    isSelected: selectedIndex == 5,
                    onTap: () => onSelect(5),
                  ),
                if (showUsers)
                  _SidebarItem(
                    icon: Icons.manage_accounts_outlined,
                    activeIcon: Icons.manage_accounts,
                    label: 'Users',
                    isSelected: selectedIndex == 12,
                    onTap: () => onSelect(12),
                  ),
                // Roles & access (13): what each role may do.
                if (showRoles)
                  _SidebarItem(
                    icon: Icons.admin_panel_settings_outlined,
                    activeIcon: Icons.admin_panel_settings,
                    label: 'Roles & access',
                    isSelected: selectedIndex == 13,
                    onTap: () => onSelect(13),
                  ),
              ],
            ),
          ),
          Divider(color: theme.colorScheme.outlineVariant, height: 1),
          _UserFooter(authed: authed),
        ],
      ),
    );
  }
}

class _UserFooter extends StatelessWidget {
  final Authenticated? authed;
  const _UserFooter({required this.authed});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fullName = authed?.fullName ?? 'Signed out';
    final roleLabel = authed?.role.label ?? '';
    final orgName = authed?.organization.name ?? '';
    final initials = _initials(fullName);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  gradient: VistarTokens.ribbon,
                  borderRadius: BorderRadius.circular(10),
                ),
                alignment: Alignment.center,
                child: Text(
                  initials,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: 14,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      fullName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    if (roleLabel.isNotEmpty)
                      Text(
                        roleLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          if (orgName.isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: theme.colorScheme.onSurface.withValues(alpha: 0.06),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                orgName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
          const SizedBox(height: 8),
          const Row(
            children: [
              ThemeToggleButton(),
              Spacer(),
              LogoutAction(),
            ],
          ),
        ],
      ),
    );
  }

  static String _initials(String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return '·';
    final parts = trimmed.split(RegExp(r'\s+'));
    if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
    return (parts.first.substring(0, 1) + parts.last.substring(0, 1))
        .toUpperCase();
  }
}

class _SectionLabel extends StatelessWidget {
  final String label;

  const _SectionLabel({required this.label});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 12, bottom: 8, top: 2),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
              fontWeight: FontWeight.w800,
              letterSpacing: 1.2,
              fontSize: 10.5,
              color: Theme.of(context)
                  .colorScheme
                  .onSurfaceVariant
                  .withValues(alpha: 0.65),
            ),
      ),
    );
  }
}

class _SidebarItem extends StatefulWidget {
  final IconData icon;
  final IconData activeIcon;
  final String label;
  final int? count;
  final bool isSelected;
  final VoidCallback onTap;

  const _SidebarItem({
    required this.icon,
    required this.activeIcon,
    required this.label,
    this.count,
    required this.isSelected,
    required this.onTap,
  });

  @override
  State<_SidebarItem> createState() => _SidebarItemState();
}

class _SidebarItemState extends State<_SidebarItem> {
  bool _hover = false;

  @override
  void initState() {
    super.initState();
    if (widget.isSelected) _reveal();
  }

  @override
  void didUpdateWidget(covariant _SidebarItem old) {
    super.didUpdateWidget(old);
    if (widget.isSelected && !old.isSelected) _reveal();
  }

  /// On a short window the current screen's item can sit below the fold
  /// (Roles, Users); scroll it into view so you can see where you are.
  void _reveal() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Scrollable.ensureVisible(
        context,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final selected = widget.isSelected;
    final activeBg = isDark
        ? VistarTokens.pink.withValues(alpha: 0.10)
        : VistarTokens.pink.withValues(alpha: 0.08);

    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: MouseRegion(
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        cursor: SystemMouseCursors.click,
        child: InkWell(
          onTap: widget.onTap,
          borderRadius: BorderRadius.circular(12),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
            decoration: BoxDecoration(
              color: selected
                  ? activeBg
                  : (_hover
                      ? theme.colorScheme.onSurface.withValues(alpha: 0.04)
                      : Colors.transparent),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  width: 3,
                  height: 22,
                  decoration: BoxDecoration(
                    gradient: selected ? VistarTokens.ribbon : null,
                    color: selected ? null : Colors.transparent,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
                const SizedBox(width: 12),
                Icon(
                  selected ? widget.activeIcon : widget.icon,
                  color: selected
                      ? VistarTokens.pink
                      : theme.colorScheme.onSurfaceVariant,
                  size: 20,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    widget.label,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight:
                          selected ? FontWeight.w700 : FontWeight.w500,
                      color: selected
                          ? theme.colorScheme.onSurface
                          : theme.colorScheme.onSurface
                              .withValues(alpha: 0.85),
                    ),
                  ),
                ),
                if (widget.count != null) Badge.count(count: widget.count!),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
