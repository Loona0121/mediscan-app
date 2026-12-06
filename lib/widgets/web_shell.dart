import 'package:flutter/material.dart';
import '../screens/dashboard.dart';
import '../screens/inventory.dart';
import '../screens/notifications.dart';
import '../screens/reports.dart';
import '../screens/settings.dart';
import '../screens/login.dart';
import '../screens/staff_management.dart';
import '../services/session_service.dart';
import '../services/supabase_service.dart';
import '../services/account_service.dart';
import 'package:flutter_svg/flutter_svg.dart';
import '../services/theme_service.dart';
import '../utils/app_palette.dart';

const webPrimaryBlue = Color(0xFF3C83F6);
const double _kDrawerBreakpoint = 1024;

class WebShell extends StatefulWidget {
  final String activeRoute;
  final String? activeSubRoute;
  final Widget child;
  final Widget? headerBar;
  final String? photoUrl;
  final String? displayName;

  const WebShell({
    super.key,
    required this.activeRoute,
    this.activeSubRoute,
    required this.child,
    this.headerBar,
    this.photoUrl,
    this.displayName,
  });

  static bool? cachedIsAdmin;

  @override
  State<WebShell> createState() => _WebShellState();
}

class _WebShellState extends State<WebShell> {
  bool _isCollapsed = false;
  bool _isDrawerOpen = false;
  bool _hasUnreadNotifications = false;
  bool? _isAdmin;

  late bool _settingsExpanded;

  @override
  void initState() {
    super.initState();
    _settingsExpanded = widget.activeRoute == 'settings';

    _isAdmin = WebShell.cachedIsAdmin;
    _checkUnreadNotifications();
    if (_isAdmin == null) {
      _loadRole();
    }
  }

  Future<void> _checkUnreadNotifications() async {
    final hasUnread = await SupabaseService.hasUnreadNotifications();
    if (mounted) {
      setState(() => _hasUnreadNotifications = hasUnread);
    }
  }

  Future<void> _loadRole() async {
    try {
      final email = await SessionService.email;
      if (email == null) {
        WebShell.cachedIsAdmin = false;
        if (mounted) setState(() => _isAdmin = false);
        return;
      }
      final isAdmin = await AccountService.isAdmin(email);
      WebShell.cachedIsAdmin = isAdmin;
      if (mounted) setState(() => _isAdmin = isAdmin);
    } catch (e) {
      debugPrint('WebShell role check failed: $e');
      WebShell.cachedIsAdmin = false;
      if (mounted) setState(() => _isAdmin = false);
    }
  }

  void _go(BuildContext context, String route, {bool isArchived = false}) {
    if (_isDrawerOpen) {
      setState(() => _isDrawerOpen = false);
    }

    if (route == widget.activeRoute && !isArchived) return;
    if (route == 'staff' && _isAdmin != true) return;

    Widget destination;
    switch (route) {
      case 'dashboard':
        destination = const Dashboard();
        break;
      case 'inventory':
        destination = const InventoryScreen();
        break;
      case 'archived':
        destination = const InventoryScreen(isArchivedView: true);
        break;
      case 'notifications':
        destination = const NotificationsScreen();
        break;
      case 'reports':
        destination = const ReportsScreen();
        break;
      case 'staff':
        destination = const StaffManagementScreen();
        break;
      case 'settings':
        destination = const SettingsScreen();
        break;
      default:
        return;
    }
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(builder: (_) => destination),
    );
  }

  void _goSettingsTab(BuildContext context, int tabIndex) {
    if (_isDrawerOpen) {
      setState(() => _isDrawerOpen = false);
    }
    SettingsScreen.initialTab = tabIndex;
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(builder: (_) => const SettingsScreen()),
    );
  }

  static const double _navIconSize = 24;
  static const double _navFontSize = 14;

  Widget _navItem(
    BuildContext context,
    String route,
    String label,
    IconData icon, {
    bool collapsed = false,
    VoidCallback? onTap,
    Widget? trailing,
  }) {
    final selected = route == widget.activeRoute;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    final selectedColor = const Color(0xFF3C83F6);
    final unselectedColor = isDark
        ? const Color(0xFF94A3B8)
        : const Color(0xFF64748B);

    final content = InkWell(
      onTap: onTap ?? () => _go(context, route),
      borderRadius: BorderRadius.circular(12),
      child: Container(
        margin: EdgeInsets.symmetric(
          horizontal: collapsed ? 8 : 16,
          vertical: 4,
        ),
        padding: EdgeInsets.symmetric(
          horizontal: collapsed ? 0 : 16,
          vertical: 12,
        ),
        decoration: BoxDecoration(
          color: selected
              ? const Color(0xFF3C83F6).withValues(alpha: .10)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
        ),
        child: collapsed
            ? Stack(
                alignment: Alignment.center,
                children: [
                  Icon(
                    icon,
                    size: _navIconSize,
                    color: selected ? selectedColor : unselectedColor,
                  ),
                  if (trailing != null)
                    Positioned(right: 0, top: 0, child: trailing),
                ],
              )
            : Row(
                children: [
                  Icon(
                    icon,
                    size: _navIconSize,
                    color: selected ? selectedColor : unselectedColor,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text(
                      label,
                      style: TextStyle(
                        color: selected ? selectedColor : unselectedColor,
                        fontWeight: selected
                            ? FontWeight.w600
                            : FontWeight.w500,
                        fontSize: _navFontSize,
                      ),
                    ),
                  ),
                  if (trailing != null) trailing,
                ],
              ),
      ),
    );

    return collapsed ? Tooltip(message: label, child: content) : content;
  }

  Widget _settingsSubItem(
    BuildContext context,
    String label,
    String subRoute,
    IconData icon,
    int tabIndex,
  ) {
    final selected =
        widget.activeRoute == 'settings' && widget.activeSubRoute == subRoute;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final selectedColor = const Color(0xFF3C83F6);
    final unselectedColor = isDark
        ? const Color(0xFF94A3B8)
        : const Color(0xFF64748B);

    return InkWell(
      onTap: () => _goSettingsTab(context, tabIndex),
      borderRadius: BorderRadius.circular(10),
      child: Container(
        margin: const EdgeInsets.only(left: 44, right: 16, bottom: 2),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
          color: selected
              ? const Color(0xFF3C83F6).withValues(alpha: .10)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          children: [
            Icon(
              icon,
              size: 18, // Slightly smaller icon for sub-item
              color: selected ? selectedColor : unselectedColor,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  color: selected ? selectedColor : unselectedColor,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  fontSize: _navFontSize,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _logout(BuildContext context) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Log out'),
        content: const Text('Are you sure you want to log out?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: const Text('Log out'),
          ),
        ],
      ),
    );
    if (confirm == true) {
      WebShell.cachedIsAdmin = null;
      await SessionService.clear();
      if (!context.mounted) return;
      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(builder: (_) => const Login()),
        (route) => false,
      );
    }
  }

  String _initialsFor(String? name) {
    if (name == null || name.trim().isEmpty) return 'AC';
    final parts = name.trim().split(RegExp(r'\s+'));
    if (parts.length == 1) {
      return parts.first.substring(0, 1).toUpperCase();
    }
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }

  Widget _sidebarContent(BuildContext context, {required bool collapsed}) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final sidebarBg = isDark ? const Color(0xFF1E293B) : Colors.white;
    final borderColor = isDark
        ? const Color(0xFF334155)
        : const Color(0xFFE2E8F0);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 24, 12, 20),
          child: Row(
            mainAxisAlignment: collapsed
                ? MainAxisAlignment.center
                : MainAxisAlignment.spaceBetween,
            children: [
              if (!collapsed)
                Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Image.asset(
                        'assets/icon/icon.png',
                        width: 32,
                        height: 32,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => Container(
                          width: 32,
                          height: 32,
                          decoration: BoxDecoration(
                            color: const Color(0xFF3C83F6),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Icon(
                            Icons.monitor_heart_outlined,
                            color: Colors.white,
                            size: 18,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    const Text(
                      'MediScan',
                      style: TextStyle(
                        fontFamily: 'Gugi',
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        color: webPrimaryBlue,
                      ),
                    ),
                  ],
                )
              else
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Image.asset(
                    'assets/icon/icon.png',
                    width: 36,
                    height: 36,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: const Color(0xFF3C83F6),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Icon(
                        Icons.monitor_heart_outlined,
                        color: Colors.white,
                        size: 20,
                      ),
                    ),
                  ),
                ),
              if (!collapsed && _showCollapseToggle)
                IconButton(
                  icon: const Icon(
                    Icons.menu_open,
                    color: Color(0xFF94A3B8),
                    size: 22,
                  ),
                  tooltip: 'Collapse sidebar',
                  onPressed: () => setState(() => _isCollapsed = true),
                ),
            ],
          ),
        ),

        if (collapsed)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Center(
              child: IconButton(
                icon: const Icon(
                  Icons.menu,
                  color: Color(0xFF94A3B8),
                  size: 22,
                ),
                tooltip: 'Expand sidebar',
                onPressed: () => setState(() => _isCollapsed = false),
              ),
            ),
          ),

        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _navItem(
                  context,
                  'dashboard',
                  'Dashboard',
                  Icons.dashboard_outlined,
                  collapsed: collapsed,
                ),

                _navItem(
                  context,
                  'inventory',
                  'Inventory',
                  Icons.inventory_2_outlined,
                  collapsed: collapsed,
                ),

                _navItem(
                  context,
                  'notifications',
                  'Notifications',
                  Icons.notifications_none,
                  collapsed: collapsed,
                  trailing: _hasUnreadNotifications
                      ? Container(
                          width: 8,
                          height: 8,
                          decoration: const BoxDecoration(
                            color: Colors.red,
                            shape: BoxShape.circle,
                          ),
                        )
                      : null,
                ),
                _navItem(
                  context,
                  'reports',
                  'Reports',
                  Icons.bar_chart_outlined,
                  collapsed: collapsed,
                ),
                if (_isAdmin == true)
                  _navItem(
                    context,
                    'staff',
                    'Staff Management',
                    Icons.groups_outlined,
                    collapsed: collapsed,
                  ),
                _navItem(
                  context,
                  'archived',
                  'Archived',
                  Icons.archive_outlined,
                  collapsed: collapsed,
                ),

                // Settings
                if (collapsed)
                  _navItem(
                    context,
                    'settings',
                    'Settings',
                    Icons.settings_outlined,
                    collapsed: true,
                  )
                else ...[
                  _navItem(
                    context,
                    'settings',
                    'Settings',
                    Icons.settings_outlined,
                    collapsed: false,
                    onTap: () {
                      if (widget.activeRoute == 'settings') {
                        setState(() => _settingsExpanded = !_settingsExpanded);
                      } else {
                        setState(() => _settingsExpanded = true);
                        _go(context, 'settings');
                      }
                    },
                    trailing: Icon(
                      _settingsExpanded
                          ? Icons.expand_less
                          : Icons.expand_more,
                      size: 18,
                      color: isDark
                          ? const Color(0xFF94A3B8)
                          : const Color(0xFF64748B),
                    ),
                  ),
                  if (_settingsExpanded) ...[
                    _settingsSubItem(
                      context,
                      'Profile',
                      'profile',
                      Icons.person_outline,
                      0,
                    ),
                    if (_isAdmin == true)
                      _settingsSubItem(
                        context,
                        'Pharmacy',
                        'pharmacy',
                        Icons.storefront_outlined,
                        1,
                      ),
                    _settingsSubItem(
                      context,
                      'Security',
                      'security',
                      Icons.shield_outlined,
                      2,
                    ),
                    const SizedBox(height: 4),
                  ],
                ],
              ],
            ),
          ),
        ),

        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Column(
            children: [
              Divider(height: 1, color: borderColor),
              const SizedBox(height: 12),
              InkWell(
                onTap: () => _logout(context),
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: collapsed ? 0 : 16,
                    vertical: 12,
                  ),
                  child: collapsed
                      ? const Center(
                          child: Tooltip(
                            message: 'Logout',
                            child: Icon(
                              Icons.logout,
                              size: 24,
                              color: Color(0xFFEF4444),
                            ),
                          ),
                        )
                      : Row(
                          children: [
                            const Icon(
                              Icons.logout,
                              size: 24,
                              color: Color(0xFFEF4444),
                            ),
                            const SizedBox(width: 14),
                            const Text(
                              'Logout',
                              style: TextStyle(
                                fontSize: 14,
                                color: Color(0xFFEF4444),
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const Spacer(),
                          ],
                        ),
                ),
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ],
    );
  }

  bool _showCollapseToggle = true;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final sidebarBg = isDark ? const Color(0xFF1E293B) : Colors.white;
    final mainBg = theme.scaffoldBackgroundColor;

    final width = MediaQuery.of(context).size.width;
    final isNarrow = width < _kDrawerBreakpoint;

    final iconColor = isDark
        ? const Color(0xFF94A3B8)
        : const Color(0xFF64748B);

    final mainColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (isNarrow)
          Container(
            decoration: BoxDecoration(
              color: sidebarBg,
              border: Border(
                bottom: BorderSide(
                  color: isDark
                      ? const Color(0xFF334155)
                      : const Color(0xFFE2E8F0),
                ),
              ),
            ),
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 12, 8),
                child: SizedBox(
                  height: 48,
                  child: Row(
                    children: [
                      IconButton(
                        icon: const Icon(Icons.menu, size: 22),
                        tooltip: 'Open menu',
                        onPressed: () =>
                            setState(() => _isDrawerOpen = true),
                      ),
                      const SizedBox(width: 2),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: Image.asset(
                          'assets/icon/icon.png',
                          width: 26,
                          height: 26,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => Container(
                            width: 26,
                            height: 26,
                            decoration: BoxDecoration(
                              color: const Color(0xFF3C83F6),
                              borderRadius: BorderRadius.circular(6),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      const Text(
                        'MediScan',
                        style: TextStyle(
                          fontFamily: 'Gugi',
                          fontSize: 19,
                          fontWeight: FontWeight.w800,
                          color: webPrimaryBlue,
                        ),
                      ),
                      const Spacer(),
                      ValueListenableBuilder<ThemeMode>(
                        valueListenable: themeModeNotifier,
                        builder: (context, _, __) {
                          final dark = ThemeService.isDark(context);
                          return IconButton(
                            tooltip: dark
                                ? 'Switch to light mode'
                                : 'Switch to dark mode',
                            onPressed: () => ThemeService.toggle(context),
                            icon: SvgPicture.string(
                              dark ? _svgSun : _svgMoon,
                              width: 22,
                              height: 22,
                              color: dark
                                  ? const Color(0xFFE2E8F0)
                                  : const Color(0xFF64748B),
                            ),
                          );
                        },
                      ),
                      Stack(
                        children: [
                          IconButton(
                            icon: Icon(
                              Icons.notifications_none,
                              size: 24,
                              color: iconColor,
                            ),
                            onPressed: () async {
                              await Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) =>
                                      const NotificationsScreen(),
                                ),
                              );
                              _checkUnreadNotifications();
                            },
                          ),
                          if (_hasUnreadNotifications)
                            Positioned(
                              right: 8,
                              top: 8,
                              child: Container(
                                width: 10,
                                height: 10,
                                decoration: const BoxDecoration(
                                  color: Colors.red,
                                  shape: BoxShape.circle,
                                ),
                              ),
                            ),
                        ],
                      ),
                      PopupMenuButton<String>(
                        tooltip: 'Account',
                        offset: const Offset(0, 56),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        onSelected: (value) async {
                          if (value == 'profile') {
                            await Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => const SettingsScreen(),
                              ),
                            );
                          } else if (value == 'logout') {
                            await _logout(context);
                          }
                        },
                        itemBuilder: (context) => const [
                          PopupMenuItem(
                            value: 'profile',
                            child: Row(
                              children: [
                                Icon(
                                  Icons.person_outline,
                                  size: 20,
                                  color: Color(0xFF64748B),
                                ),
                                SizedBox(width: 12),
                                Text('Profile'),
                              ],
                            ),
                          ),
                          PopupMenuItem(
                            value: 'logout',
                            child: Row(
                              children: [
                                Icon(
                                  Icons.logout,
                                  size: 20,
                                  color: Colors.red,
                                ),
                                SizedBox(width: 12),
                                Text(
                                  'Logout',
                                  style: TextStyle(color: Colors.red),
                                ),
                              ],
                            ),
                          ),
                        ],
                        child: CircleAvatar(
                          radius: 18,
                          backgroundColor: const Color(0xFF3C83F6),
                          backgroundImage:
                              widget.photoUrl != null &&
                                      widget.photoUrl!.isNotEmpty
                                  ? NetworkImage(widget.photoUrl!)
                                  : null,
                          child: widget.photoUrl == null ||
                                  widget.photoUrl!.isEmpty
                              ? Text(
                                  _initialsFor(widget.displayName),
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 12,
                                  ),
                                )
                              : null,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          )
        else if (widget.headerBar != null)
          SizedBox(
            height: 96,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(32, 0, 32, 8),
              child: widget.headerBar!,
            ),
          ),

        Expanded(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              isNarrow ? 16 : 32,
              0,
              isNarrow ? 16 : 32,
              32,
            ),
            child: widget.child,
          ),
        ),
      ],
    );

    if (!isNarrow) {
      _showCollapseToggle = true;
      return Scaffold(
        backgroundColor: mainBg,
        body: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              width: _isCollapsed ? 76 : 260,
              color: sidebarBg,
              child: _sidebarContent(context, collapsed: _isCollapsed),
            ),
            Expanded(child: mainColumn),
          ],
        ),
      );
    }

    _showCollapseToggle = false;
    return Scaffold(
      backgroundColor: mainBg,
      body: Stack(
        children: [
          mainColumn,
          if (_isDrawerOpen) ...[
            Positioned.fill(
              child: GestureDetector(
                onTap: () => setState(() => _isDrawerOpen = false),
                child: Container(color: Colors.black.withValues(alpha: 0.45)),
              ),
            ),
            Positioned(
              top: 0,
              bottom: 0,
              left: 0,
              width: 260,
              child: Material(
                color: sidebarBg,
                child: SafeArea(
                  child: _sidebarContent(context, collapsed: false),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class WebTopBar extends StatefulWidget {
  final String searchHint;
  final ValueChanged<String>? onSearchChanged;
  final VoidCallback? onBellTap;
  final String initials;
  final bool hasUnread;
  final String? photoUrl;
  final String? displayName;
  final String? roleLabel;
  final bool showSearch;
  final TextEditingController? searchController;
  final String? pageTitle;
  final String? pageSubtitle;

  const WebTopBar({
    super.key,
    this.searchHint = 'Search...',
    this.onSearchChanged,
    this.onBellTap,
    this.hasUnread = false,
    this.initials = 'AC',
    this.photoUrl,
    this.displayName,
    this.roleLabel,
    this.showSearch = false,
    this.searchController,
    this.pageTitle,
    this.pageSubtitle,
  });

  @override
  State<WebTopBar> createState() => _WebTopBarState();
}

class _WebTopBarState extends State<WebTopBar> {
  late bool _hasUnread;

  @override
  void initState() {
    super.initState();
    _hasUnread = widget.hasUnread;
    _loadUnread();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadUnread());
  }

  Future<void> _loadUnread() async {
    final unread = await SupabaseService.hasUnreadNotifications();
    if (!mounted) return;
    setState(() => _hasUnread = unread);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final textColor = isDark
        ? const Color(0xFFF1F5F9)
        : const Color(0xFF0F172A);
    final subTextColor = isDark
        ? const Color(0xFF94A3B8)
        : const Color(0xFF64748B);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        if (!widget.showSearch || widget.pageTitle != null)
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (widget.pageTitle != null)
                  Text(
                    widget.pageTitle!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      color: textColor,
                      height: 1.15,
                    ),
                  ),
                if (widget.pageSubtitle != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    widget.pageSubtitle!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                      color: subTextColor,
                      height: 1.2,
                    ),
                  ),
                ],
              ],
            ),
          ),

        if (widget.showSearch)
          Flexible(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 450),
                child: Container(
                  height: 44,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  decoration: BoxDecoration(
                    color: AppPalette(isDark).searchBg,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppPalette(isDark).cardBorder),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.search,
                        size: 20,
                        color: AppPalette(isDark).textSecondary,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: widget.searchController,
                          onChanged: widget.onSearchChanged,
                          style: TextStyle(
                            color: AppPalette(isDark).textPrimary,
                          ),
                          decoration: InputDecoration(
                            hintText: widget.searchHint,
                            hintStyle: TextStyle(
                              fontSize: 14,
                              color: AppPalette(isDark).textSecondary,
                            ),
                            border: InputBorder.none,
                            isDense: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          )
        else
          const Spacer(),

        if (widget.showSearch) const SizedBox(width: 24),

        _wrapRight(
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ValueListenableBuilder<ThemeMode>(
                  valueListenable: themeModeNotifier,
                  builder: (context, _, __) {
                    final dark = ThemeService.isDark(context);
                    return IconButton(
                      tooltip: dark
                          ? 'Switch to light mode'
                          : 'Switch to dark mode',
                      onPressed: () => ThemeService.toggle(context),
                      icon: SvgPicture.string(
                        dark ? _svgSun : _svgMoon,
                        width: 22,
                        height: 22,
                        color: dark
                            ? const Color(0xFFE2E8F0)
                            : const Color(0xFF64748B),
                      ),
                    );
                  },
                ),
                const SizedBox(width: 4),
                Stack(
                  children: [
                    IconButton(
                      icon: Icon(
                        Icons.notifications_none,
                        size: 24,
                        color: subTextColor,
                      ),
                      onPressed: () async {
                        if (widget.onBellTap != null) {
                          widget.onBellTap!();
                        } else {
                          await Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => const NotificationsScreen(),
                            ),
                          );
                          _loadUnread();
                        }
                      },
                    ),
                    if (_hasUnread)
                      Positioned(
                        right: 8,
                        top: 8,
                        child: Container(
                          width: 10,
                          height: 10,
                          decoration: const BoxDecoration(
                            color: Colors.red,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(width: 4),
                PopupMenuButton<String>(
                  tooltip: 'Account',
                  offset: const Offset(0, 56),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  onSelected: (value) =>
                      _handleProfileSelection(context, value),
                  itemBuilder: (context) => const [
                    PopupMenuItem(
                      value: 'profile',
                      child: Row(
                        children: [
                          Icon(
                            Icons.person_outline,
                            size: 20,
                            color: Color(0xFF64748B),
                          ),
                          SizedBox(width: 12),
                          Text('Profile'),
                        ],
                      ),
                    ),
                    PopupMenuItem(
                      value: 'logout',
                      child: Row(
                        children: [
                          Icon(
                            Icons.logout,
                            size: 20,
                            color: Colors.red,
                          ),
                          SizedBox(width: 12),
                          Text(
                            'Logout',
                            style: TextStyle(color: Colors.red),
                          ),
                        ],
                      ),
                    ),
                  ],
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircleAvatar(
                        radius: 20,
                        backgroundColor: const Color(0xFF3C83F6),
                        backgroundImage:
                            widget.photoUrl != null &&
                                    widget.photoUrl!.isNotEmpty
                                ? NetworkImage(widget.photoUrl!)
                                : null,
                        child: widget.photoUrl == null ||
                                widget.photoUrl!.isEmpty
                            ? Text(
                                widget.initials,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 14,
                                ),
                              )
                            : null,
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              widget.displayName ?? 'Account',
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                                color: textColor,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            if (widget.roleLabel != null &&
                                widget.roleLabel!.isNotEmpty) ...[
                              const SizedBox(height: 2),
                              Text(
                                widget.roleLabel!,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: subTextColor,
                                  fontWeight: FontWeight.w500,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
        ),
      ],
    );
  }

  Widget _wrapRight(Widget child) => widget.showSearch
      ? ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: child,
        )
      : Expanded(child: Align(alignment: Alignment.centerRight, child: child));

  Future<void> _handleProfileSelection(
    BuildContext context,
    String value,
  ) async {
    switch (value) {
      case 'profile':
        Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const SettingsScreen()),
        );
        break;
      case 'logout':
        final confirm = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Log out'),
            content: const Text('Are you sure you want to log out?'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, true),
                style: TextButton.styleFrom(foregroundColor: Colors.red),
                child: const Text('Log out'),
              ),
            ],
          ),
        );
        if (confirm == true) {
          WebShell.cachedIsAdmin = null;
          await SessionService.clear();
          if (!context.mounted) return;
          Navigator.pushAndRemoveUntil(
            context,
            MaterialPageRoute(builder: (_) => const Login()),
            (route) => false,
          );
        }
        break;
    }
  }
}

const String _svgMoon =
    '''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 256 256"><rect width="256" height="256" fill="none"/><path d="M235.54,150.21a104.84,104.84,0,0,1-37,52.91A104,104.84,0,0,1,32,120,103.09,103.09,0,0,1,52.88,57.48a104.84,104.84,0,0,1,52.91-37,8,8,0,0,1,10,10,88.08,88.08,0,0,0,109.8,109.8,8,8,0,0,1,10,10Z"/></svg>''';

const String _svgSun =
    '''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 256 256"><rect width="256" height="256" fill="none"/><path d="M120,40V16a8,8,0,0,1,16,0V40a8,8,0,0,1-16,0Zm8,24a64,64,0,1,0,64,64A64.07,64.07,0,0,0,128,64ZM58.34,69.66A8,8,0,0,0,69.66,58.34l-16-16A8,8,0,0,0,42.34,53.66Zm0,116.68-16,16a8,8,0,0,0,11.32,11.32l16-16a8,8,0,0,0-11.32-11.32ZM192,72a8,8,0,0,0,5.66-2.34l16-16a8,8,0,0,0-11.32-11.32l-16,16A8,8,0,0,0,192,72Zm5.66,114.34a8,8,0,0,0-11.32,11.32l16,16a8,8,0,0,0,11.32-11.32ZM48,128a8,8,0,0,0-8-8H16a8,8,0,0,0,0,16H40A8,8,0,0,0,48,128Zm80,80a8,8,0,0,0-8,8v24a8,8,0,0,0,16,0V216A8,8,0,0,0,128,208Zm112-88H216a8,8,0,0,0,0,16h24a8,8,0,0,0,0-16Z"/></svg>''';