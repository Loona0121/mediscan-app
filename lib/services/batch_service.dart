import 'package:supabase_flutter/supabase_flutter.dart';
import 'session_service.dart';
import 'supabase_service.dart';

/// What happened when a scanned item was saved.
class SaveBatchResult {
  final String productId;
  final String batchId;

  /// True if this barcode/name was not in the products table yet.
  final bool newProduct;

  /// True if the same lot already existed, so only the quantity was increased.
  final bool mergedIntoExistingLot;

  /// True if the lot already existed but with a different expiry date
  /// (probably an OCR misread, so the UI may want to warn the user).
  final bool expiryMismatch;

  const SaveBatchResult({
    required this.productId,
    required this.batchId,
    required this.newProduct,
    required this.mergedIntoExistingLot,
    this.expiryMismatch = false,
  });
}

class _ProductLookup {
  final Map<String, dynamic> product;
  final bool created;
  const _ProductLookup(this.product, this.created);
}

/// Products (one row per barcode) and batches (one row per lot).
/// Uses the same Supabase client and pharmacy session as SupabaseService.
class BatchService {
  static SupabaseClient get _db => SupabaseService.client;

  static const List<String> archiveReasons = [
    'Expired - disposed',
    'Returned to supplier',
    'Damaged',
    'Sold out',
    'Entered by mistake',
  ];

  // ---------------------------------------------------------------------------
  // Helpers
  // ---------------------------------------------------------------------------

  /// Makes barcodes comparable: trims, and turns 12-digit UPC-A into EAN-13
  /// (leading 0) so the same product never ends up with two spellings.
  static String? normalizeBarcode(String? raw) {
    if (raw == null) return null;
    final s = raw.trim();
    if (s.isEmpty) return null;
    if (RegExp(r'^\d{12}$').hasMatch(s)) return '0$s';
    return s;
  }

  /// '2027-07' -> '2027-07-31', '2027-07-15' stays as is.
  static String toDbDate(String raw) {
    final s = raw.trim();
    if (RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(s)) return s;
    final ym = RegExp(r'^(\d{4})-(\d{2})$').firstMatch(s);
    if (ym != null) {
      final y = int.parse(ym.group(1)!);
      final m = int.parse(ym.group(2)!);
      final lastDay = DateTime(y, m + 1, 0).day;
      return '${ym.group(1)}-${ym.group(2)}-${lastDay.toString().padLeft(2, '0')}';
    }
    throw FormatException('Unrecognized expiry date: $raw');
  }

  static String _escapeLike(String s) => s
      .replaceAll(r'\', r'\\')
      .replaceAll('%', r'\%')
      .replaceAll('_', r'\_');

  static DateTime _today() {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }

  // ---------------------------------------------------------------------------
  // Products
  // ---------------------------------------------------------------------------

  /// Used right after a barcode scan: found = skip the front-of-pack capture.
  static Future<Map<String, dynamic>?> findProductByBarcode(
    String barcode,
  ) async {
    final code = normalizeBarcode(barcode);
    if (code == null) return null;
    final row = await _db
        .from('products')
        .select()
        .eq('barcode', code)
        .maybeSingle();
    return row == null ? null : Map<String, dynamic>.from(row);
  }

  static Future<Map<String, dynamic>?> _findProductByName(
    String name, {
    required bool onlyWithoutBarcode,
  }) async {
    final pattern = _escapeLike(SupabaseService.normalizeProductName(name));
    var query = _db.from('products').select().ilike('name', pattern);
    if (onlyWithoutBarcode) {
      query = query.isFilter('barcode', null);
    }
    final rows = await query.limit(1);
    if (rows.isEmpty) return null;
    return Map<String, dynamic>.from(rows.first);
  }

  static Future<_ProductLookup> _getOrCreateProduct({
    required String name,
    required String category,
    String? barcode,
    String? imageUrl,
  }) async {
    final code = normalizeBarcode(barcode);

    // 1. Known barcode: that's the product.
    if (code != null) {
      final byCode = await findProductByBarcode(code);
      if (byCode != null) return _ProductLookup(byCode, false);
    }

    // 2. Old product with the same name and no barcode yet:
    //    attach the barcode instead of creating a duplicate card.
    //    (If no barcode was scanned, any product with that name is reused.)
    final byName = await _findProductByName(
      name,
      onlyWithoutBarcode: code != null,
    );
    if (byName != null) {
      if (code != null) {
        await _db
            .from('products')
            .update({'barcode': code})
            .eq('id', byName['id']);
        byName['barcode'] = code;
      }
      return _ProductLookup(byName, false);
    }

    // 3. Brand new product.
    try {
      final inserted = await _db
          .from('products')
          .insert({
            'barcode': code,
            'name': name.trim(),
            'category': category,
            'image_url': imageUrl,
          })
          .select()
          .single();
      return _ProductLookup(Map<String, dynamic>.from(inserted), true);
    } on PostgrestException catch (e) {
      // Someone else added the same barcode a moment ago.
      if (e.code == '23505' && code != null) {
        final again = await findProductByBarcode(code);
        if (again != null) return _ProductLookup(again, false);
      }
      rethrow;
    }
  }

  // ---------------------------------------------------------------------------
  // Save a scanned item
  // ---------------------------------------------------------------------------

  /// Replacement for SupabaseService.saveToInventory.
  ///  - same product + same lot  -> adds to the quantity
  ///  - same product + new lot   -> new lot line under the same product
  ///  - new product              -> new product + first lot
  static Future<SaveBatchResult> saveBatch({
    required String productName,
    required String expiryDate,
    required String category,
    String? barcode,
    String? imageUrl,
    int quantity = 1,
    String? lotNumber,
  }) async {
    final pharmacyId = await SessionService.pharmacyId;
    if (pharmacyId == null) {
      throw Exception('No active pharmacy session found.');
    }

    final expiry = toDbDate(expiryDate);

    // No lot printed/read: use the expiry date as the batch key so saving
    // is never blocked (same product + same expiry merges, like before).
    var lot = (lotNumber ?? '').trim().toUpperCase();
    if (lot.isEmpty) lot = 'NO-LOT-$expiry';

    final lookup = await _getOrCreateProduct(
      name: productName,
      category: category,
      barcode: barcode,
      imageUrl: imageUrl,
    );
    final productId = lookup.product['id'] as String;

    final existing = await _db
        .from('batches')
        .select('id, quantity, expiry_date')
        .eq('pharmacy_id', pharmacyId)
        .eq('product_id', productId)
        .eq('lot_number', lot)
        .isFilter('removed_at', null)
        .maybeSingle();

    if (existing != null) {
      final current = (existing['quantity'] as num?)?.toInt() ?? 0;
      await _db
          .from('batches')
          .update({'quantity': current + quantity})
          .eq('id', existing['id']);
      return SaveBatchResult(
        productId: productId,
        batchId: existing['id'] as String,
        newProduct: lookup.created,
        mergedIntoExistingLot: true,
        expiryMismatch: existing['expiry_date'] != expiry,
      );
    }

    final inserted = await _db
        .from('batches')
        .insert({
          'product_id': productId,
          'pharmacy_id': pharmacyId,
          'lot_number': lot,
          'expiry_date': expiry,
          'quantity': quantity,
        })
        .select('id')
        .single();

    return SaveBatchResult(
      productId: productId,
      batchId: inserted['id'] as String,
      newProduct: lookup.created,
      mergedIntoExistingLot: false,
    );
  }

  // ---------------------------------------------------------------------------
  // Read for the inventory screen
  // ---------------------------------------------------------------------------

  /// One map per product, each with:
  ///   all product columns (id, barcode, name, category, image_url, ...)
  ///   'batches'        -> list of active lots, nearest expiry first,
  ///                       each with an added 'days_remaining'
  ///   'total_qty'      -> sum of all lot quantities
  ///   'nearest_expiry' -> earliest expiry date (yyyy-MM-dd)
  ///   'days_remaining' -> days until the nearest expiry (negative = expired)
  /// Sorted with the most urgent product first.
  static Future<List<Map<String, dynamic>>> fetchProductsWithBatches() async {
    final pharmacyId = await SessionService.pharmacyId;
    if (pharmacyId == null) return [];

    final rows = await _db
        .from('products')
        .select('*, batches!inner(*)')
        .eq('batches.pharmacy_id', pharmacyId)
        .isFilter('batches.removed_at', null);

    final today = _today();
    final result = <Map<String, dynamic>>[];

    for (final row in rows) {
      final product = Map<String, dynamic>.from(row);
      final batches = (product['batches'] as List)
          .map((b) => Map<String, dynamic>.from(b as Map))
          .toList();

      var total = 0;
      for (final b in batches) {
        total += (b['quantity'] as num?)?.toInt() ?? 0;
        final exp = DateTime.parse(b['expiry_date'] as String);
        b['days_remaining'] = exp.difference(today).inDays;
      }
      batches.sort(
        (a, b) =>
            (a['days_remaining'] as int).compareTo(b['days_remaining'] as int),
      );

      product['batches'] = batches;
      product['total_qty'] = total;
      product['nearest_expiry'] = batches.first['expiry_date'];
      product['days_remaining'] = batches.first['days_remaining'];
      result.add(product);
    }

    result.sort(
      (a, b) =>
          (a['days_remaining'] as int).compareTo(b['days_remaining'] as int),
    );
    return result;
  }

  /// For the Archived view (with a Restore button).
  static Future<List<Map<String, dynamic>>> fetchArchivedBatches() async {
    final pharmacyId = await SessionService.pharmacyId;
    if (pharmacyId == null) return [];
    final rows = await _db
        .from('batches')
        .select('*, products(name, barcode, image_url, category)')
        .eq('pharmacy_id', pharmacyId)
        .not('removed_at', 'is', null)
        .order('removed_at', ascending: false);
    return List<Map<String, dynamic>>.from(rows);
  }

  // ---------------------------------------------------------------------------
  // Edit / archive / restore a lot
  // ---------------------------------------------------------------------------

  static Future<void> updateBatch({
    required String id,
    String? lotNumber,
    String? expiryDate,
    int? quantity,
  }) async {
    final data = <String, dynamic>{};
    if (lotNumber != null && lotNumber.trim().isNotEmpty) {
      data['lot_number'] = lotNumber.trim().toUpperCase();
    }
    if (expiryDate != null) data['expiry_date'] = toDbDate(expiryDate);
    if (quantity != null) data['quantity'] = quantity;
    if (data.isEmpty) return;

    try {
      await _db.from('batches').update(data).eq('id', id);
    } on PostgrestException catch (e) {
      if (e.code == '23505') {
        throw Exception('This product already has an active lot with that number.');
      }
      rethrow;
    }
  }

  /// Replaces delete. Admin only (enforced by the database).
  static Future<void> archiveBatch({
    required String id,
    required String reason,
  }) async {
    if (reason.trim().isEmpty) {
      throw Exception('A reason is required to archive a batch.');
    }
    try {
      final rows = await _db
          .from('batches')
          .update({
            'removed_at': DateTime.now().toUtc().toIso8601String(),
            'removal_reason': reason.trim(),
            'removed_by': _db.auth.currentUser?.id,
          })
          .eq('id', id)
          .select('id');
      if (rows.isEmpty) throw Exception('Could not archive this batch.');
    } on PostgrestException catch (e) {
      if (e.message.contains('Only admins')) {
        throw Exception('Only admins can archive batches.');
      }
      rethrow;
    }
  }

  static Future<void> restoreBatch(String id) async {
    try {
      final rows = await _db
          .from('batches')
          .update({
            'removed_at': null,
            'removal_reason': null,
            'removed_by': null,
          })
          .eq('id', id)
          .select('id');
      if (rows.isEmpty) throw Exception('Could not restore this batch.');
    } on PostgrestException catch (e) {
      if (e.message.contains('Only admins')) {
        throw Exception('Only admins can restore batches.');
      }
      if (e.code == '23505') {
        throw Exception(
          'An active lot with the same number already exists for this product.',
        );
      }
      rethrow;
    }
  }
}