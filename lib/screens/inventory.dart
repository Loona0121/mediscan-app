import 'package:flutter/material.dart';

import '../services/account_service.dart';
import '../services/batch_service.dart';
import '../services/push_notification_service.dart';
import '../services/session_service.dart';
import '../services/supabase_service.dart';

import '../widgets/app_bottom_nav.dart';
import '../widgets/branded_loader.dart';
import '../widgets/web_shell.dart';

import 'notifications.dart';
import 'reports.dart';
import 'manual_add_item.dart';
import 'product_detail_screen.dart';
import '../widgets/top_banner.dart';
import '../utils/image_utils.dart';
import '../utils/app_palette.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter/foundation.dart' show kIsWeb;

const String _svgExport =
    '''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 256 256"><rect width="256" height="256" fill="none"/><path d="M208,216H48a8,8,0,0,1-8-8V72L56,40H200l16,32V208A8,8,0,0,1,208,216Z" fill="none" stroke="currentColor" stroke-linecap="round" stroke-linejoin="round" stroke-width="16"/><line x1="40" y1="72" x2="216" y2="72" fill="none" stroke="currentColor" stroke-linecap="round" stroke-linejoin="round" stroke-width="16"/><line x1="128" y1="104" x2="128" y2="184" fill="none" stroke="currentColor" stroke-linecap="round" stroke-linejoin="round" stroke-width="16"/><polyline points="96 152 128 184 160 152" fill="none" stroke="currentColor" stroke-linecap="round" stroke-linejoin="round" stroke-width="16"/></svg>''';

const Color invPrimary = kPrimaryBlue;

class MedicineItem {
  final int id;
  final String? batchId; // uuid of the lot this row represents
  final String? barcode;
  final String productName;
  final String expiryDate;
  final String category;
  final bool isRead;
  final String? imageUrl;
  final DateTime? createdAt;
  final int? quantity;
  final String? lotNumber;

  const MedicineItem({
    required this.id,
    this.batchId,
    this.barcode,
    required this.productName,
    required this.expiryDate,
    required this.category,
    required this.isRead,
    this.imageUrl,
    this.createdAt,
    this.quantity,
    this.lotNumber,
  });

  factory MedicineItem.fromMap(Map<String, dynamic> map) {
    return MedicineItem(
      id: map['id'] is int
          ? map['id']
          : int.tryParse(map['id']?.toString() ?? '') ?? 0,
      batchId: (map['batch_id'] ?? map['id'])?.toString(),
      barcode: map['barcode']?.toString(),
      productName: map['product_name']?.toString() ?? '',
      expiryDate: map['expiry_date']?.toString() ?? '',
      category: map['category']?.toString() ?? '',
      isRead: map['is_read'] == true,
      imageUrl: map['image_url']?.toString(),
      createdAt: map['created_at'] != null
          ? DateTime.tryParse(map['created_at'].toString())
          : null,
      quantity: map['quantity'] is int
          ? map['quantity']
          : int.tryParse(map['quantity']?.toString() ?? ''),
      lotNumber: map['lot_number']?.toString(),
    );
  }

  /// Unique key for this lot (batch uuid), falls back to the int id.
  String get key => batchId ?? id.toString();

  String get normalizedName =>
      productName.toLowerCase().trim().replaceAll(RegExp(r'\s+'), ' ');

  DateTime? get expiry {
    if (expiryDate.trim().isEmpty) return null;

    final parsed = DateTime.tryParse(expiryDate);
    if (parsed != null) {
      return DateTime(parsed.year, parsed.month, parsed.day);
    }

    final parts = expiryDate.split('-');

    if (parts.length >= 2) {
      final year = int.tryParse(parts[0]);
      final month = int.tryParse(parts[1]);
      final day = parts.length >= 3 ? int.tryParse(parts[2]) ?? 1 : 1;

      if (year != null && month != null) {
        return DateTime(year, month, day);
      }
    }

    return null;
  }

  DateTime get _today {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }

  ExpiryStatus get status {
    final expiryDateValue = expiry;
    if (expiryDateValue == null) return ExpiryStatus.safe;

    final difference = expiryDateValue.difference(_today).inDays;

    if (difference < 0) return ExpiryStatus.expired;
    if (difference <= 90) return ExpiryStatus.warning;
    return ExpiryStatus.safe;
  }

  int get daysRemaining {
    final expiryDateValue = expiry;
    if (expiryDateValue == null) return 0;
    return expiryDateValue.difference(_today).inDays;
  }

  String get formattedExpiry {
    final expiryDateValue = expiry;
    if (expiryDateValue == null) return expiryDate;

    return '${expiryDateValue.year.toString().padLeft(4, '0')}-'
        '${expiryDateValue.month.toString().padLeft(2, '0')}';
  }

  String get fullExpiryLabel => formattedExpiry;

  String get formattedQuantity => quantity?.toString() ?? '—';

  String get daysRemainingLabel {
    if (expiry == null) return '—';
    if (daysRemaining < 0) return 'Expired';
    if (daysRemaining == 0) return 'Today';
    if (daysRemaining == 1) return '1 Day';
    return '$daysRemaining Days';
  }
}

enum ExpiryStatus { safe, warning, expired }

class BatchItem {
  final String id;
  final String lotNumber;
  final String expiryRaw;
  final DateTime? expiry;
  final int quantity;

  const BatchItem({
    required this.id,
    required this.lotNumber,
    required this.expiryRaw,
    required this.expiry,
    required this.quantity,
  });

  factory BatchItem.fromMap(Map<String, dynamic> map) {
    final raw = map['expiry_date']?.toString() ?? '';
    final parsed = DateTime.tryParse(raw);
    return BatchItem(
      id: map['id'].toString(),
      lotNumber: map['lot_number']?.toString() ?? '',
      expiryRaw: raw,
      expiry: parsed == null
          ? null
          : DateTime(parsed.year, parsed.month, parsed.day),
      quantity: (map['quantity'] as num?)?.toInt() ?? 0,
    );
  }

  bool get isPlaceholderLot => lotNumber.startsWith('NO-LOT-');

  String get lotLabel =>
      (isPlaceholderLot || lotNumber.isEmpty) ? 'No lot no.' : lotNumber;

  DateTime get _today {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }

  int get daysRemaining =>
      expiry == null ? 0 : expiry!.difference(_today).inDays;

  ExpiryStatus get status {
    if (expiry == null) return ExpiryStatus.safe;
    final difference = daysRemaining;
    if (difference < 0) return ExpiryStatus.expired;
    if (difference <= 90) return ExpiryStatus.warning;
    return ExpiryStatus.safe;
  }

  String get formattedExpiry {
    final e = expiry;
    if (e == null) return expiryRaw;
    return '${e.year.toString().padLeft(4, '0')}-'
        '${e.month.toString().padLeft(2, '0')}';
  }

  String get daysRemainingLabel {
    if (expiry == null) return '—';
    final d = daysRemaining;
    if (d < 0) return 'Expired';
    if (d == 0) return 'Today';
    if (d == 1) return '1 Day';
    return '$d Days';
  }
}

class ProductItem {
  final String id;
  final String name;
  final String? barcode;
  final String category;
  final String? imageUrl;
  final List<BatchItem> batches;

  const ProductItem({
    required this.id,
    required this.name,
    required this.barcode,
    required this.category,
    required this.imageUrl,
    required this.batches,
  });

  factory ProductItem.fromMap(Map<String, dynamic> map) {
    final batches = ((map['batches'] as List?) ?? const [])
        .map((b) => BatchItem.fromMap(Map<String, dynamic>.from(b as Map)))
        .toList();

    batches.sort((a, b) {
      final ae = a.expiry;
      final be = b.expiry;
      if (ae == null && be == null) return 0;
      if (ae == null) return 1;
      if (be == null) return -1;
      return ae.compareTo(be);
    });

    return ProductItem(
      id: map['id'].toString(),
      name: map['name']?.toString() ?? '',
      barcode: map['barcode']?.toString(),
      category: map['category']?.toString() ?? '',
      imageUrl: map['image_url']?.toString(),
      batches: batches,
    );
  }

  int get totalQty => batches.fold(0, (sum, b) => sum + b.quantity);

  int get goodQty => batches
      .where((b) => b.status != ExpiryStatus.expired)
      .fold(0, (sum, b) => sum + b.quantity);

  BatchItem? get nearest => batches.isEmpty ? null : batches.first;

  BatchItem? get nearestActive {
    for (final b in batches) {
      if (b.status != ExpiryStatus.expired) return b;
    }
    return null;
  }

  int countWith(ExpiryStatus s) => batches.where((b) => b.status == s).length;
  int get expiredCount => countWith(ExpiryStatus.expired);
  int get warningCount => countWith(ExpiryStatus.warning);
  int get safeCount => countWith(ExpiryStatus.safe);

  bool get allExpired => batches.isNotEmpty && expiredCount == batches.length;

  ExpiryStatus get status {
    if (batches.isEmpty) return ExpiryStatus.safe;
    if (allExpired) return ExpiryStatus.expired;
    if (expiredCount > 0 || warningCount > 0) return ExpiryStatus.warning;
    return ExpiryStatus.safe;
  }

  String get daysRemainingLabel => nearest?.daysRemainingLabel ?? '—';

  String get barcodeLabel =>
      (barcode == null || barcode!.trim().isEmpty) ? '—' : barcode!;

  bool hasLotWithStatus(ExpiryStatus s) => batches.any((b) => b.status == s);
}

Color colorForStatus(ExpiryStatus s) => switch (s) {
      ExpiryStatus.expired => kDangerRed,
      ExpiryStatus.warning => kWarningOrange,
      ExpiryStatus.safe => kSafeGreen,
    };

Color daysColorFor(ExpiryStatus s, AppPalette p) =>
    s == ExpiryStatus.safe ? p.textPrimary : colorForStatus(s);

String errorText(Object e) => e.toString().replaceFirst('Exception: ', '');

/// Messages slide in from the TOP of the screen (see widgets/top_banner.dart).
/// They never throw: a message problem must not stop the refresh that
/// follows it (reloading the list after save / archive / add lot).
void showSuccessBanner(BuildContext context, String message) {
  try {
    TopBanner.show(
      context,
      message: message,
      width: 240,
      alignment: Alignment.topCenter,
    );
  } catch (e) {
    debugPrint('Banner error: $e');
  }
}

void showErrorBanner(BuildContext context, String message) {
  try {
    TopBanner.show(
      context,
      message: message,
      width: 300,
      alignment: Alignment.topCenter,
      backgroundColor: Colors.red.shade600,
      icon: Icons.error_outline,
      duration: const Duration(seconds: 4),
    );
  } catch (e) {
    debugPrint('Banner error: $e');
  }
}

class StatusChips extends StatelessWidget {
  final ProductItem item;

  /// Stack the chips one under another (used in the inventory table).
  final bool vertical;

  const StatusChips({super.key, required this.item, this.vertical = false});

  Widget _chip(String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withOpacity(0.15),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        maxLines: 1,
        softWrap: false, // keep "1 expiring" on one line
        style: TextStyle(
          color: color,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final chips = <Widget>[];

    if (item.batches.isEmpty) {
      chips.add(_chip('No lots', kWarningOrange));
    } else if (item.allExpired) {
      chips.add(_chip('Expired', kDangerRed));
    } else {
      if (item.expiredCount > 0) {
        chips.add(_chip('${item.expiredCount} expired', kDangerRed));
      }
      if (item.warningCount > 0) {
        chips.add(_chip('${item.warningCount} expiring', kWarningOrange));
      }
      if (item.safeCount > 0) {
        chips.add(_chip('${item.safeCount} good', kSafeGreen));
      }
    }

    if (vertical) {
      // First two chips share a line; any further chip goes on the next line.
      Widget line(List<Widget> c) => Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < c.length; i++) ...[
                if (i > 0) const SizedBox(width: 4),
                c[i],
              ],
            ],
          );
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          line(chips.take(2).toList()),
          if (chips.length > 2) ...[
            const SizedBox(height: 4),
            line(chips.skip(2).toList()),
          ],
        ],
      );
    }

    return Wrap(spacing: 6, runSpacing: 6, children: chips);
  }
}

class InventoryScreen extends StatefulWidget {
  static String? initialStatusFilter;
  final bool isArchivedView; // 👈 Added to differentiate Active vs Archived

  const InventoryScreen({
    super.key,
    this.isArchivedView = false,
  });

  @override
  State<InventoryScreen> createState() => _InventoryScreenState();
}

class _InventoryScreenState extends State<InventoryScreen> with SingleTickerProviderStateMixin {
  final TextEditingController _searchController = TextEditingController();

  String _searchQuery = '';
  String _selectedCategoryFilter = 'All Categories';
  String _selectedStatusFilter = 'All Status';

  List<ProductItem> _items = [];
  List<Map<String, dynamic>> _archivedRows = []; // 👈 For archived data

  bool _isLoading = true;
  bool _hasUnread = false;

  Set<String> _selectedProducts = {};
  String? _hoverRowId; // row under the mouse (web table)

  String? _userPhotoUrl;
  String? _userDisplayName;
  String? _userRoleLabel;

  bool? _isAdmin;

  late TabController _tabController;

  bool get _canManageInventory => _isAdmin == true;
  bool get _canEditInventory => _isAdmin != null;

  List<String> get _categoryOptions {
    final categories = _items
        .map((item) => item.category)
        .where((category) => category.trim().isNotEmpty)
        .toSet()
        .toList();

    categories.sort();
    return ['All Categories', ...categories];
  }

  static const Map<String, String> _statusChipLabels = {
    'All Status': 'All Items',
    'Safe': 'Safe',
    'Expired': 'Expired',
    'Expiring': 'Expiring',
  };

  static const List<String> _statusOptions = [
    'All Status',
    'Safe',
    'Expired',
    'Expiring',
  ];

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: 2, 
      vsync: this, 
      initialIndex: widget.isArchivedView ? 1 : 0,
    );
    // Rebuild on tab change so the + button only shows on the Active tab.
    _tabController.addListener(() {
      if (mounted) setState(() {});
    });

    final pendingFilter = InventoryScreen.initialStatusFilter;
    if (pendingFilter != null) {
      _selectedStatusFilter = pendingFilter;
      InventoryScreen.initialStatusFilter = null;
    }

    _loadInventory();
    _loadUserProfile();
  }

  Future<void> _loadUserProfile() async {
    try {
      final email = await SessionService.email;

      if (email == null || email.isEmpty) {
        if (mounted) setState(() => _isAdmin = false);
        return;
      }

      final results = await Future.wait([
        AccountService.getPhotoUrl(email),
        AccountService.getFullName(email),
        AccountService.isAdmin(email),
      ]);

      final sessionRole = await SessionService.roleLabel ?? '';
      final roleOnly = sessionRole.contains('•')
          ? sessionRole.split('•').first.trim()
          : sessionRole.trim();

      if (!mounted) return;

      setState(() {
        _userPhotoUrl = bustCache(results[0] as String?);
        _userDisplayName = results[1] as String?;
        _isAdmin = results[2] as bool;
        _userRoleLabel = roleOnly.isNotEmpty
            ? roleOnly
            : (_isAdmin == true ? 'Manager' : 'Staff');
      });
    } catch (e) {
      debugPrint('Error loading profile: $e');
      if (mounted) setState(() => _isAdmin = false);
    }
  }

  Future<void> _loadInventory() async {
    if (mounted) {
      setState(() => _isLoading = true);
    }

    try {
      final data = await BatchService.fetchProductsWithBatches();
      final archivedData = await BatchService.fetchArchivedBatches(); // 👈 Load archived

      if (!mounted) return;

      // Update the lists first, so a failing unread-check can never leave
      // the screen showing stale data.
      setState(() {
        _items = data.map(ProductItem.fromMap).toList();
        _archivedRows = archivedData;
        _selectedProducts.clear();
      });

      try {
        final unread = await SupabaseService.hasUnreadNotifications();
        if (mounted) setState(() => _hasUnread = unread);
      } catch (e) {
        debugPrint('Unread check error: $e');
      }

      try {
        final legacy = await SupabaseService.fetchInventory();
        await PushNotificationService.checkAndSendExpiryAlerts(legacy);
      } catch (e) {
        debugPrint('Push notification check error: $e');
      }
    } catch (e) {
      debugPrint('Fetch inventory error: $e');
      if (mounted) {
        showErrorBanner(context, 'Failed to load inventory: $e');
      }
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _restoreLot(String id) async {
    try {
      await BatchService.restoreBatch(id);
      if (!mounted) return;
      showSuccessBanner(context, 'Lot restored.');
      await _loadInventory();
    } catch (e) {
      if (!mounted) return;
      showErrorBanner(context, errorText(e));
    }
  }

  Future<void> _openManualAddItem() async {
    await ManualAddItemScreen.show(context);
    if (!mounted) return;
    await _loadInventory();
  }

  Future<void> _openReports() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const ReportsScreen()),
    );
    if (!mounted) return;
    await _loadInventory();
  }

  Future<void> _openNotifications() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const NotificationsScreen()),
    );
    if (!mounted) return;
    await _loadInventory();
  }

  Future<void> _openProduct(ProductItem product) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ProductDetailScreen(
          product: product,
          canEdit: _canEditInventory,
          canManage: _canManageInventory,
          photoUrl: _userPhotoUrl,
          displayName: _userDisplayName,
          roleLabel: _userRoleLabel,
          hasUnread: _hasUnread,
        ),
      ),
    );
    if (!mounted) return;
    await _loadInventory();
  }

  Future<void> _editProduct(ProductItem product) async {
    if (!_canEditInventory) return;
    final saved = await showEditProductDialog(context, product);
    if (saved == true && mounted) {
      showSuccessBanner(context, 'Product updated.');
      await _loadInventory();
    }
  }

  /// Archives every active lot of the given products (one reason for all).
  /// Archived lots can be restored from the Archived view.
  Future<void> _archiveProducts(List<ProductItem> products) async {
    if (!_canManageInventory || products.isEmpty) return;

    final lots = products.fold<int>(0, (n, p) => n + p.batches.length);
    if (lots == 0) {
      showErrorBanner(context, 'No active lots to archive.');
      return;
    }
    final pcs = products.fold<int>(0, (n, p) => n + p.totalQty);
    final hasLive = products
        .any((p) => p.batches.any((b) => b.status != ExpiryStatus.expired));
    final single = products.length == 1;

    final reason = await showArchiveReasonDialog(
      context,
      title: single ? 'Archive Product' : 'Archive ${products.length} Products',
      name: single ? products.first.name : '${products.length} selected products',
      details: '$lots lot${lots == 1 ? '' : 's'}  •  $pcs pcs will be archived',
      warning: hasLive
          ? 'This includes lots that have NOT expired yet. Archiving removes '
              'them from inventory and expiry alerts.'
          : null,
    );
    if (reason == null || !mounted) return;

    var done = 0;
    try {
      for (final p in products) {
        for (final b in p.batches) {
          await BatchService.archiveBatch(id: b.id, reason: reason);
          done++;
        }
      }
      if (!mounted) return;
      // Remove the archived products right away (don't wait for the reload).
      final archivedIds = products.map((p) => p.id).toSet();
      setState(() {
        _items.removeWhere((i) => archivedIds.contains(i.id));
        _selectedProducts.clear();
      });
      showSuccessBanner(
          context, done == 1 ? 'Lot archived.' : '$done lots archived.');
    } catch (e) {
      debugPrint('Archive error: $e');
      if (!mounted) return;
      showErrorBanner(context, errorText(e));
    }

    if (!mounted) return;
    await _loadInventory();
  }

  List<ProductItem> get _filtered {
    final search = _searchQuery.trim().toLowerCase();

    final list = _items.where((item) {
      final matchesSearch = search.isEmpty ||
          item.name.toLowerCase().contains(search) ||
          item.category.toLowerCase().contains(search) ||
          (item.barcode ?? '').toLowerCase().contains(search) ||
          item.batches.any((b) => b.lotNumber.toLowerCase().contains(search));

      final matchesCategory = _selectedCategoryFilter == 'All Categories'
          ? true
          : item.category == _selectedCategoryFilter;

      final matchesStatus = switch (_selectedStatusFilter) {
        'Safe' => item.batches.every((b) => b.status == ExpiryStatus.safe),
        'Expired' => item.hasLotWithStatus(ExpiryStatus.expired),
        'Expiring' => item.hasLotWithStatus(ExpiryStatus.warning),
        _ => true,
      };

      return matchesSearch && matchesCategory && matchesStatus;
    }).toList();

    list.sort((a, b) {
      final ae = a.nearest?.expiry;
      final be = b.nearest?.expiry;
      if (ae == null && be == null) {
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      }
      if (ae == null) return 1;
      if (be == null) return -1;
      final c = ae.compareTo(be);
      return c != 0 ? c : a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });

    return list;
  }

  @override
  void dispose() {
    _tabController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  Widget _buildStatusFilterChips(AppPalette p) {
    final entries = _statusChipLabels.entries.toList();

    return SizedBox(
      height: 36,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: entries.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (_, index) {
          final value = entries[index].key;
          final label = entries[index].value;
          final selected = _selectedStatusFilter == value;

          return GestureDetector(
            onTap: () => setState(() => _selectedStatusFilter = value),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              curve: Curves.easeOut,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              decoration: BoxDecoration(
                color: selected ? kPrimaryBlue : p.searchBg,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: selected ? kPrimaryBlue : p.cardBorder,
                ),
              ),
              child: Center(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: selected ? Colors.white : p.textSecondary,
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isWeb = kIsWeb;

    if (isWeb) {
      return _buildWebLayout(context);
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final p = AppPalette(isDark);
    final filtered = _filtered;

    return Scaffold(
      backgroundColor: p.scaffoldBg,
      appBar: AppBar(
        backgroundColor: p.appBarBg,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back, color: p.textPrimary),
          onPressed: () => Navigator.maybePop(context),
        ),
        title: Text(
          'Inventory',
          style: TextStyle(
            color: p.textPrimary,
            fontWeight: FontWeight.bold,
            fontSize: 18,
          ),
        ),
        // TabBar for mobile
        bottom: TabBar(
          controller: _tabController,
          labelColor: kPrimaryBlue,
          unselectedLabelColor: p.textSecondary,
          indicatorColor: kPrimaryBlue,
          tabs: const [
            Tab(text: 'Active'),
            Tab(text: 'Archived'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          // Tab 1: Active Inventory
          Column(
            children: [
              Container(
                color: p.appBarBg,
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                child: Row(
                  children: [
                    Expanded(
                      child: Container(
                        height: 44,
                        decoration: BoxDecoration(
                          color: p.searchBg,
                          borderRadius: BorderRadius.circular(22),
                          border: Border.all(color: p.cardBorder),
                        ),
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            Positioned(
                              left: 14,
                              child: Icon(Icons.search,
                                  color: p.textSecondary, size: 20),
                            ),
                            TextField(
                              controller: _searchController,
                              textAlign: TextAlign.center,
                              textAlignVertical: TextAlignVertical.center,
                              style: TextStyle(color: p.textPrimary),
                              onChanged: (value) {
                                setState(() => _searchQuery = value);
                              },
                              decoration: InputDecoration(
                                isCollapsed: true,
                                hintText: 'Search name, barcode or lot',
                                hintStyle: TextStyle(
                                    color: p.textSecondary, fontSize: 14),
                                border: InputBorder.none,
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 40,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: p.searchBg,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: p.cardBorder),
                      ),
                      child: IconButton(
                        tooltip: 'Export Report',
                        icon: SvgPicture.string(
                          _svgExport,
                          width: 20,
                          height: 20,
                          colorFilter: ColorFilter.mode(
                            p.textSecondary,
                            BlendMode.srcIn,
                          ),
                        ),
                        onPressed: _openReports,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                color: p.appBarBg,
                padding: const EdgeInsets.only(bottom: 12),
                child: _buildStatusFilterChips(p),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'TOTAL PRODUCTS (${filtered.length})',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: p.textSecondary,
                      letterSpacing: 0.8,
                    ),
                  ),
                ),
              ),
              if (_canManageInventory && _selectedProducts.isNotEmpty)
                Container(
                  margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  padding: const EdgeInsets.fromLTRB(14, 8, 4, 8),
                  decoration: BoxDecoration(
                    color: kDangerRed.withOpacity(0.08),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: kDangerRed.withOpacity(0.35)),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${_selectedProducts.length} '
                          'product${_selectedProducts.length == 1 ? '' : 's'} '
                          'selected',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: p.textPrimary,
                          ),
                        ),
                      ),
                      FilledButton.icon(
                        onPressed: () => _archiveProducts(
                          _items
                              .where((i) => _selectedProducts.contains(i.id))
                              .toList(),
                        ),
                        style: FilledButton.styleFrom(
                          backgroundColor: kDangerRed,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        icon: const Icon(Icons.inventory_2_outlined, size: 18),
                        label: const Text('Archive selected'),
                      ),
                      IconButton(
                        tooltip: 'Clear selection',
                        icon: Icon(Icons.close, size: 20, color: p.textSecondary),
                        onPressed: () =>
                            setState(() => _selectedProducts.clear()),
                      ),
                    ],
                  ),
                ),
              Expanded(
                child: _isLoading
                    ? const BrandedLoading(label: 'Loading inventory...')
                    : filtered.isEmpty
                        ? RefreshIndicator(
                            onRefresh: _loadInventory,
                            child: ListView(
                              children: [
                                const SizedBox(height: 80),
                                Center(
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.inbox_outlined,
                                        size: 120,
                                        color: p.textSecondary.withOpacity(0.4),
                                      ),
                                      const SizedBox(height: 16),
                                      Text(
                                        'No items found.',
                                        style: TextStyle(color: p.textSecondary),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          )
                        : RefreshIndicator(
                            onRefresh: _loadInventory,
                            child: ListView.separated(
                              padding: const EdgeInsets.fromLTRB(16, 0, 16, 100),
                              itemCount: filtered.length,
                              separatorBuilder: (_, __) =>
                                  const SizedBox(height: 10),
                              itemBuilder: (_, index) {
                                final product = filtered[index];
                                final isSelected = _selectedProducts.contains(product.id);

                                return Row(
                                  children: [
                                    if (_canManageInventory) ...[
                                      Checkbox(
                                        value: isSelected,
                                        onChanged: (checked) {
                                          setState(() {
                                            if (checked == true) {
                                              _selectedProducts.add(product.id);
                                            } else {
                                              _selectedProducts.remove(product.id);
                                            }
                                          });
                                        },
                                      ),
                                    ],
                                    Expanded(
                                      child: _ProductCard(
                                        item: product,
                                        onTap: () => _openProduct(product),
                                      ),
                                    ),
                                  ],
                                );
                              },
                            ),
                          ),
              ),
            ],
          ),

          // Tab 2: Archived
          _ArchivedTabView(
             canRestore: _canManageInventory,
             rows: _archivedRows,
             onRestore: _restoreLot,
          ),
        ],
      ),
      floatingActionButton: _tabController.index == 0 && !_tabController.indexIsChanging
          ? FloatingActionButton(
              heroTag: 'addItemFab',
              onPressed: _openManualAddItem,
              backgroundColor: kPrimaryBlue,
              foregroundColor: Colors.white,
              shape: const CircleBorder(),
              tooltip: 'Add item manually',
              child: const Icon(Icons.add),
            )
          : null,
      bottomNavigationBar: const AppBottomNav(currentIndex: 2),
    );
  }

  Widget _buildDropdown<T>(
    String defaultLabel,
    T value,
    List<T> items,
    ValueChanged<T?> onChanged, {
    required double width,
    required AppPalette p,
  }) {
    final isSelected = value.toString() != defaultLabel;

    return Container(
      width: width,
      height: 40,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: p.cardBg,
        border: Border.all(
          color: isSelected ? kPrimaryBlue : p.cardBorder,
          width: isSelected ? 1.5 : 1,
        ),
        borderRadius: BorderRadius.circular(6),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T>(
          value: value,
          dropdownColor: p.cardBg,
          isExpanded: true,
          items: items.map((item) {
            final isItemSelected = item == value;
            return DropdownMenuItem<T>(
              value: item,
              child: Text(
                item.toString(),
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  color: isItemSelected ? kPrimaryBlue : p.textPrimary,
                  fontWeight:
                      isItemSelected ? FontWeight.w600 : FontWeight.normal,
                ),
              ),
            );
          }).toList(),
          onChanged: onChanged,
          icon: Icon(
            Icons.arrow_drop_down,
            size: 20,
            color: isSelected ? kPrimaryBlue : p.textSecondary,
          ),
        ),
      ),
    );
  }

  Widget _buildWebLayout(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final p = AppPalette(isDark);
    final filtered = _filtered;
    
    final allSelected = filtered.isNotEmpty && filtered.every((item) => _selectedProducts.contains(item.id));
    final isArchived = widget.isArchivedView;

    return WebShell(
      activeRoute: isArchived ? 'archived' : 'inventory',
      photoUrl: _userPhotoUrl,
      displayName: _userDisplayName,
      headerBar: WebTopBar(
        pageTitle: isArchived ? 'Archived Inventory' : 'Inventory Report',
        pageSubtitle: isArchived ? '${_archivedRows.length} archived lots' : '${_items.length} products registered',
        hasUnread: _hasUnread,
        photoUrl: _userPhotoUrl,
        displayName: _userDisplayName,
        roleLabel: _userRoleLabel,
        initials: _getInitials(_userDisplayName),
        onBellTap: _openNotifications,
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final wideContent = constraints.maxWidth >= 900;
          final isNarrowShell = MediaQuery.of(context).size.width < 1024;

          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (isNarrowShell) const SizedBox(height: 16),

              // SEARCH + ADD ITEM (Only show if not archived)
              if (!isArchived)
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 536),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: Container(
                          height: 44,
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          decoration: BoxDecoration(
                            color: p.searchBg,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: p.cardBorder),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.search,
                                size: 20,
                                color: p.textSecondary,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: TextField(
                                  controller: _searchController,
                                  style: TextStyle(color: p.textPrimary),
                                  onChanged: (value) {
                                    setState(() {
                                      _searchQuery = value;
                                    });
                                  },
                                  decoration: InputDecoration(
                                    hintText: 'Search name, barcode or lot...',
                                    hintStyle: TextStyle(
                                      fontSize: 14,
                                      color: p.textSecondary,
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
                      const SizedBox(width: 16),
                      ElevatedButton(
                        onPressed: _openManualAddItem,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: kPrimaryBlue,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 11,
                          ),
                        ),
                        child: const Text(
                          'Add Item',
                          style: TextStyle(fontSize: 13),
                        ),
                      ),
                    ],
                  ),
                ),
              
              if (!isArchived) const SizedBox(height: 16),

              // FILTERS (Only show if not archived)
              if (!isArchived)
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _buildDropdown<String>(
                      'All Categories',
                      _selectedCategoryFilter,
                      _categoryOptions,
                      (value) {
                        if (value == null) return;
                        setState(() {
                          _selectedCategoryFilter = value;
                        });
                      },
                      width: 160,
                      p: p,
                    ),
                    _buildDropdown<String>(
                      'All Status',
                      _selectedStatusFilter,
                      _statusOptions,
                      (value) {
                        if (value == null) return;
                        setState(() {
                          _selectedStatusFilter = value;
                        });
                      },
                      width: 140,
                      p: p,
                    ),
                  ],
                ),

              if (!isArchived) const SizedBox(height: 20),

              // TABLE
              Container(
                decoration: BoxDecoration(
                  color: p.cardBg,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: p.cardBorder),
                ),
                clipBehavior: Clip.antiAlias,
                child: _isLoading
                    ? const Padding(
                        padding: EdgeInsets.all(40),
                        child: Center(child: BrandedLoader()),
                      )
                    : isArchived
                        ? _buildArchivedTable(p)
                        : (filtered.isEmpty
                            ? Padding(
                                padding: const EdgeInsets.all(40),
                                child: Center(
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.inbox_outlined,
                                        size: 96,
                                        color: p.textSecondary.withOpacity(0.4),
                                      ),
                                      const SizedBox(height: 16),
                                      Text(
                                        'No inventory items found.',
                                        style: TextStyle(color: p.textSecondary),
                                      ),
                                    ],
                                  ),
                                ),
                              )
                            : wideContent
                                ? Column(
                                    children: [
                                      if (_selectedProducts.isNotEmpty)
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                                          color: kPrimaryBlue.withOpacity(0.1),
                                          child: Row(
                                            children: [
                                              Text(
                                                '${_selectedProducts.length} selected',
                                                style: TextStyle(
                                                  fontWeight: FontWeight.bold,
                                                  color: kPrimaryBlue,
                                                ),
                                              ),
                                              const Spacer(),
                                              TextButton.icon(
                                                onPressed: () => _archiveProducts(
                                                  _items
                                                      .where((i) => _selectedProducts.contains(i.id))
                                                      .toList(),
                                                ),
                                                icon: const Icon(Icons.archive_outlined, size: 18),
                                                label: const Text('Archive'),
                                              ),
                                              const SizedBox(width: 8),
                                              IconButton(
                                                onPressed: () => setState(() => _selectedProducts.clear()),
                                                icon: const Icon(Icons.close, size: 20),
                                                tooltip: 'Clear selection',
                                              )
                                            ],
                                          ),
                                        ),
                                        
                                      _buildProductTable(filtered, p, allSelected),
                                    ],
                                  )
                                : Padding(
                                    padding: const EdgeInsets.all(12),
                                    child: Column(
                                      children: [
                                        for (final product in filtered) ...[
                                          Row(
                                            children: [
                                              if (_canManageInventory)
                                                Checkbox(
                                                  value: _selectedProducts.contains(product.id),
                                                  onChanged: (checked) {
                                                    setState(() {
                                                      if (checked == true) {
                                                        _selectedProducts.add(product.id);
                                                      } else {
                                                        _selectedProducts.remove(product.id);
                                                      }
                                                    });
                                                  },
                                                ),
                                              Expanded(
                                                child: _ProductCard(
                                                  item: product,
                                                  onTap: () => _openProduct(product),
                                                ),
                                              ),
                                            ],
                                          ),
                                          const SizedBox(height: 10),
                                        ],
                                      ],
                                    ),
                                  )),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildArchivedTable(AppPalette p) {
    if (_archivedRows.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(40),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.archive_outlined,
                size: 96,
                color: p.textSecondary.withOpacity(0.4),
              ),
              const SizedBox(height: 16),
              Text(
                'No archived lots found.',
                style: TextStyle(color: p.textSecondary),
              ),
            ],
          ),
        ),
      );
    }

    return Column(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: p.cardBorder)),
          ),
          child: Row(
            children: [
              Expanded(flex: 4, child: Text('Product Name', style: _headerStyle(p))),
              Expanded(flex: 2, child: Text('Lot Number', style: _headerStyle(p))),
              Expanded(flex: 2, child: Text('Expiry Date', style: _headerStyle(p))),
              Expanded(flex: 2, child: Text('Qty', style: _headerStyle(p))),
              Expanded(flex: 3, child: Text('Reason / Removed', style: _headerStyle(p))),
              SizedBox(
                width: 100, 
                child: Text('Actions', style: _headerStyle(p), textAlign: TextAlign.center),
              ),
            ],
          ),
        ),
        for (final r in _archivedRows) ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: p.rowDivider)),
            ),
            child: Row(
              children: [
                Expanded(
                  flex: 4,
                  child: Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: SizedBox(
                          width: 48,
                          height: 48,
                          child: (r['products']?['image_url']
                                          ?.toString()
                                          .isNotEmpty ??
                                      false)
                              ? Image.network(
                                  r['products']['image_url'].toString(),
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, __, ___) =>
                                      _fallbackIcon(p),
                                )
                              : _fallbackIcon(p),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          r['products']?['name']?.toString() ?? 'Product',
                          style: _cellStyle(p),
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: Text(
                    r['lot_number']?.toString().startsWith('NO-LOT-') == true 
                        ? 'No lot no.' 
                        : r['lot_number']?.toString() ?? '—',
                    style: TextStyle(color: p.textPrimary),
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: Text(
                    r['expiry_date']?.toString().substring(0, 10) ?? '—',
                    style: TextStyle(color: p.textPrimary),
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: Text(
                    r['quantity']?.toString() ?? '0',
                    style: TextStyle(color: p.textPrimary),
                  ),
                ),
                Expanded(
                  flex: 3,
                  child: Text(
                    '${r['removal_reason'] ?? '—'} • ${r['removed_at']?.toString().substring(0, 10) ?? ''}',
                    style: TextStyle(fontSize: 12, color: p.textSecondary),
                  ),
                ),
                SizedBox(
                  width: 100,
                  child: Center(
                    child: _canManageInventory
                        ? TextButton(
                            onPressed: () => _restoreLot(r['id'].toString()),
                            style: TextButton.styleFrom(
                              foregroundColor: kPrimaryBlue,
                            ),
                            child: const Text(
                              'Restore',
                              style: TextStyle(fontWeight: FontWeight.w600),
                            ),
                          )
                        : null,
                  ),
                ),
              ],
            ),
          )
        ]
      ],
    );
  }

  void _setHover(String id) {
    if (_hoverRowId != id && mounted) setState(() => _hoverRowId = id);
  }

  void _clearHover(String id) {
    if (_hoverRowId == id && mounted) setState(() => _hoverRowId = null);
  }

  /// One table cell. Every cell fills the row height so the whole row is
  /// clickable; `fill: false` cells decide the row height.
  Widget _tCell(
    Widget child, {
    VoidCallback? onTap,
    Alignment alignment = Alignment.centerLeft,
    bool fill = true,
    String? rowId,
    EdgeInsets padding =
        const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
  }) {
    return TableCell(
      verticalAlignment:
          fill ? TableCellVerticalAlignment.fill : TableCellVerticalAlignment.middle,
      child: MouseRegion(
        cursor: onTap != null ? SystemMouseCursors.click : MouseCursor.defer,
        onEnter: rowId == null ? null : (_) => _setHover(rowId),
        onExit: rowId == null ? null : (_) => _clearHover(rowId),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Padding(
            padding: padding,
            child: Align(alignment: alignment, child: child),
          ),
        ),
      ),
    );
  }

  /// Wide inventory table. Barcode / category / status / qty columns size
  /// themselves to their content; the product name column takes the rest.
  Widget _buildProductTable(
    List<ProductItem> filtered,
    AppPalette p,
    bool allSelected,
  ) {
    final manage = _canManageInventory;
    final off = manage ? 1 : 0;

    final widths = <int, TableColumnWidth>{
      if (manage) 0: const FixedColumnWidth(52),
      // Auto-fit columns: each column is at least as wide as its longest
      // word (so no letter is ever cut off) and as wide as its content when
      // there is room. Spare width is shared by the flex values.
      off + 0: const IntrinsicColumnWidth(flex: 1), // barcode
      off + 1: const IntrinsicColumnWidth(flex: 2), // product name
      off + 2: const IntrinsicColumnWidth(flex: 0.5), // category
      off + 3: const IntrinsicColumnWidth(flex: 1.5), // status
      off + 4: const IntrinsicColumnWidth(flex: 1), // total qty
      off + 5: const FixedColumnWidth(96), // actions
    };

    final header = TableRow(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: p.cardBorder)),
      ),
      children: [
        if (manage)
          _tCell(
            Checkbox(
              value: allSelected,
              onChanged: (checked) {
                setState(() {
                  if (checked == true) {
                    _selectedProducts.addAll(filtered.map((e) => e.id));
                  } else {
                    _selectedProducts.clear();
                  }
                });
              },
            ),
            alignment: Alignment.center,
            padding: EdgeInsets.zero,
            fill: false,
          ),
        _tCell(Text('Barcode', style: _headerStyle(p)), fill: false),
        _tCell(
          Padding(
            padding: const EdgeInsets.only(left: 50),
            child: Text('Product Name', style: _headerStyle(p)),
          ),
          fill: false,
        ),
        _tCell(Text('Category', style: _headerStyle(p)), fill: false),
        _tCell(Text('Status', style: _headerStyle(p)), fill: false),
        _tCell(
          Text('Total Qty',
              maxLines: 1, softWrap: false, style: _headerStyle(p)),
          fill: false,
        ),
        _tCell(
          Text('Actions', style: _headerStyle(p), textAlign: TextAlign.center),
          alignment: Alignment.center,
          fill: false,
        ),
      ],
    );

    TableRow row(ProductItem product) {
      final statusColor = colorForStatus(product.status);
      final isSelected = _selectedProducts.contains(product.id);
      void open() => _openProduct(product);
      final lots = product.batches.length;

      return TableRow(
        decoration: BoxDecoration(
          color: _hoverRowId == product.id
              ? kPrimaryBlue.withOpacity(0.10)
              : isSelected
                  ? kPrimaryBlue.withOpacity(0.04)
                  : Colors.transparent,
          border: Border(
            bottom: BorderSide(color: p.rowDivider),
            left: BorderSide(
              color: product.status == ExpiryStatus.safe
                  ? Colors.transparent
                  : statusColor,
              width: 3,
            ),
          ),
        ),
        children: [
          if (manage)
            _tCell(
              Checkbox(
                value: isSelected,
                onChanged: (checked) {
                  setState(() {
                    if (checked == true) {
                      _selectedProducts.add(product.id);
                    } else {
                      _selectedProducts.remove(product.id);
                    }
                  });
                },
              ),
              alignment: Alignment.center,
              padding: EdgeInsets.zero,
              rowId: product.id,
            ),
          _tCell(
            Text(product.barcodeLabel, style: _cellStyle(p)),
            onTap: open,
            rowId: product.id,
          ),
          _tCell(
            Row(
              children: [
                SizedBox(
                  width: 38,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: product.imageUrl != null &&
                            product.imageUrl!.isNotEmpty
                        ? Image.network(
                            product.imageUrl!,
                            width: 36,
                            height: 36,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => _fallbackIcon(p),
                          )
                        : _fallbackIcon(p),
                  ),
                ),
                const SizedBox(width: 12),
                Flexible(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 320),
                    child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        product.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: _cellStyle(p),
                      ),
                      Text(
                        '$lots lot${lots == 1 ? '' : 's'}',
                        style: _cellStyle(p).copyWith(color: p.textSecondary),
                      ),
                    ],
                  ),
                  ),
                ),
              ],
            ),
            onTap: open,
            rowId: product.id,
            fill: false,
          ),
          _tCell(
            Text(
              _wrapCategory(product.category),
              style: _cellStyle(p),
            ),
            onTap: open,
            rowId: product.id,
          ),
          _tCell(
            StatusChips(item: product, vertical: true),
            onTap: open,
            rowId: product.id,
            fill: false,
          ),
          _tCell(
            Text(product.totalQty.toString(), style: _cellStyle(p)),
            onTap: open,
            rowId: product.id,
          ),
          // Actions: taps in this cell must NOT open the details page.
          TableCell(
            verticalAlignment: TableCellVerticalAlignment.fill,
            child: MouseRegion(
              onEnter: (_) => _setHover(product.id),
              onExit: (_) => _clearHover(product.id),
              child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {},
              child: Center(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'Edit product',
                      visualDensity: VisualDensity.compact,
                      icon: Icon(Icons.edit_outlined,
                          size: 18, color: p.textSecondary),
                      onPressed: () => _editProduct(product),
                    ),
                    if (manage)
                      IconButton(
                        tooltip: 'Archive product',
                        visualDensity: VisualDensity.compact,
                        icon: Icon(Icons.archive_outlined,
                            size: 18, color: p.textSecondary),
                        onPressed: () => _archiveProducts([product]),
                      ),
                  ],
                ),
              ),
              ),
            ),
          ),
        ],
      );
    }

    return Table(
      columnWidths: widths,
      children: [
        header,
        for (final product in filtered) row(product),
      ],
    );
  }

  String _getInitials(String? name) {
    if (name == null || name.trim().isEmpty) return 'AC';
    final parts = name.trim().split(RegExp(r'\s+'));
    if (parts.length == 1) {
      return parts.first.substring(0, 1).toUpperCase();
    }
    return '${parts.first.substring(0, 1)}${parts.last.substring(0, 1)}'.toUpperCase();
  }

  Widget _fallbackIcon(AppPalette p) {
    return Container(
      width: 36,
      height: 36,
      color: p.fallbackThumbBg,
      child: const Icon(
        Icons.medication_outlined,
        color: kPrimaryBlue,
        size: 20,
      ),
    );
  }
}

/// "Pharmacy Convenience" -> two lines, so the column only needs to be as
/// wide as its longest word.
String _wrapCategory(String c) => c.trim().replaceFirst(' ', '\n');

TextStyle _headerStyle(AppPalette p) => TextStyle(
      fontSize: 14,
      fontWeight: FontWeight.w700,
      color: p.textSecondary,
    );

/// One body-text style for every cell in the tables (no bold / bigger text).
TextStyle _cellStyle(AppPalette p) => TextStyle(
      fontSize: 14,
      fontWeight: FontWeight.w400,
      color: p.textPrimary,
    );

class _ProductCard extends StatelessWidget {
  final ProductItem item;
  final VoidCallback onTap;

  const _ProductCard({required this.item, required this.onTap});

  Widget _thumbnail(AppPalette p) {
    final url = item.imageUrl;

    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: url != null && url.isNotEmpty
          ? Image.network(
              url,
              width: 88,
              height: 88,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => _fallback(p),
            )
          : _fallback(p),
    );
  }

  Widget _fallback(AppPalette p) {
    return Container(
      width: 88,
      height: 88,
      color: p.fallbackThumbBg,
      child: const Icon(
        Icons.medication_outlined,
        color: kPrimaryBlue,
        size: 36,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final p = AppPalette(isDark);
    final color = colorForStatus(item.status);
    final active = item.nearestActive;
    final lots = item.batches.length;
    final blue = isDark ? kPrimaryBlue : Colors.blue.shade400;

    return GestureDetector(
      onTap: onTap,
      child: Container(
        decoration: BoxDecoration(
          color: p.cardBg,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: p.cardBorder),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(isDark ? 0.20 : 0.04),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                width: 4,
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: const BorderRadius.only(
                    topLeft: Radius.circular(12),
                    bottomLeft: Radius.circular(12),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(left: 12),
                child: Center(child: _thumbnail(p)),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.qr_code_2,
                              size: 14, color: p.textSecondary),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              item.barcodeLabel,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11,
                                letterSpacing: 0.3,
                                fontWeight: FontWeight.w600,
                                color: p.textSecondary,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        item.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: p.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        item.category,
                        style: TextStyle(
                          fontSize: 12,
                          color: p.textSecondary,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 8),
                      StatusChips(item: item),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Icon(Icons.calendar_today_outlined,
                              size: 12, color: blue),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              active != null
                                  ? 'Next expiry: ${active.formattedExpiry}'
                                  : 'All lots expired',
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                color: active != null ? blue : kDangerRed,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '$lots lot${lots == 1 ? '' : 's'}  •  '
                        '${item.totalQty} pcs',
                        style: TextStyle(
                          fontSize: 11,
                          color: p.textSecondary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: Center(
                  child: Icon(Icons.chevron_right, color: p.textMuted),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ArchivedTabView extends StatelessWidget {
  final bool canRestore;
  final List<Map<String, dynamic>> rows;
  final Future<void> Function(String id) onRestore;

  const _ArchivedTabView({
    required this.canRestore,
    required this.rows,
    required this.onRestore,
  });

  Widget _fallback(AppPalette p) => Container(
        color: p.fallbackThumbBg,
        child: const Icon(
          Icons.medication_outlined,
          color: kPrimaryBlue,
          size: 24,
        ),
      );

  String _datePart(dynamic value) {
    final text = value?.toString() ?? '';
    return text.length >= 10 ? text.substring(0, 10) : text;
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final p = AppPalette(isDark);

    if (rows.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.archive_outlined, size: 64, color: p.textMuted),
            const SizedBox(height: 16),
            Text('No archived lots.', style: TextStyle(color: p.textSecondary)),
          ],
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: rows.length,
      separatorBuilder: (_, __) => Divider(color: p.rowDivider),
      itemBuilder: (_, i) {
        final r = rows[i];
        final product = r['products'] as Map?;
        final name = product?['name']?.toString() ?? 'Product';
        final lot = r['lot_number']?.toString() ?? '';
        final lotText = lot.startsWith('NO-LOT-') ? 'No lot no.' : lot;
        final exp = _datePart(r['expiry_date']);
        final qty = r['quantity']?.toString() ?? '0';
        final reason = r['removal_reason']?.toString() ?? '';
        final when = _datePart(r['removed_at']);

        final imageUrl = product?['image_url']?.toString();

        return ListTile(
          contentPadding: EdgeInsets.zero,
          leading: ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: SizedBox(
              width: 76,
              height: 76,
              child: imageUrl != null && imageUrl.isNotEmpty
                  ? Image.network(
                      imageUrl,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => _fallback(p),
                    )
                  : _fallback(p),
            ),
          ),
          title: Text(
            name,
            style: TextStyle(fontWeight: FontWeight.w600, color: p.textPrimary),
          ),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 4),
              Text('Lot: $lotText  •  Exp $exp  •  $qty pcs'),
              Text('$reason  •  $when'),
            ],
          ),
          trailing: canRestore
              ? TextButton(
                  onPressed: () => onRestore(r['id'].toString()),
                  style: TextButton.styleFrom(foregroundColor: kPrimaryBlue),
                  child: const Text(
                    'Restore',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                )
              : null,
        );
      },
    );
  }
}