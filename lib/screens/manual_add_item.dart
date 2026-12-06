import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/batch_service.dart';
import '../services/supabase_service.dart';
import 'inventory.dart';
import '../widgets/top_banner.dart';
import '../utils/app_palette.dart';
import '../services/background_tasks.dart';

class ManualAddItemScreen extends StatefulWidget {
  final MedicineItem? existingItem;

  const ManualAddItemScreen({super.key, this.existingItem});

  bool get isEditing => existingItem != null;

  /// Shows the form as a modal over the current screen with a blurred
  /// backdrop. Returns `true` if saved, `null`/`false` otherwise.
  static Future<bool?> show(
    BuildContext context, {
    MedicineItem? existingItem,
  }) {
    return showGeneralDialog<bool>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Dismiss',
      barrierColor: Colors.black.withValues(alpha: 0.10),
      transitionDuration: const Duration(milliseconds: 180),
      pageBuilder: (_, __, ___) =>
          ManualAddItemScreen(existingItem: existingItem),
    );
  }

  @override
  State<ManualAddItemScreen> createState() => _ManualAddItemScreenState();
}

class _ManualAddItemScreenState extends State<ManualAddItemScreen> {
  final _formKey = GlobalKey<FormState>();
  final TextEditingController productController = TextEditingController();
  final TextEditingController expiryController = TextEditingController();
  final TextEditingController quantityController =
      TextEditingController(text: '1');
  final TextEditingController lotController = TextEditingController();
  final TextEditingController barcodeController = TextEditingController();

  /// Set when the typed barcode already exists in the products table.
  Map<String, dynamic>? _knownProduct;
  String? _lastLookedUp;

  String _selectedCategory = 'Pharmacy Convenience';
  bool _isSaving = false;

  List<String> _categories = ['Branded', 'Generics', 'Pharmacy Convenience'];

  /// One text size for every field so they all match.
  static const double _fieldFontSize = 16;

  static const Color _primaryBlue = Color(0xFF4D7CFE);
  static const Color _datePickerPurple = Color(0xFF6A1BFF);

  @override
  void initState() {
    super.initState();
    final item = widget.existingItem;
    if (item != null) {
      productController.text = item.productName;
      final parsedExpiry = _tryParseExistingExpiry(item.expiryDate);
      expiryController.text =
          parsedExpiry != null ? _formatMonth(parsedExpiry) : item.expiryDate;
      quantityController.text = item.quantity?.toString() ?? '1';
      lotController.text = item.lotNumber ?? '';

      if (item.category.isNotEmpty && !_categories.contains(item.category)) {
        _categories = [item.category, ..._categories];
      }
      if (item.category.isNotEmpty) {
        _selectedCategory = item.category;
      }
    }
  }

  @override
  void dispose() {
    productController.dispose();
    expiryController.dispose();
    quantityController.dispose();
    lotController.dispose();
    barcodeController.dispose();
    super.dispose();
  }

  void _onBarcodeChanged(String value) {
    final code = BatchService.normalizeBarcode(value);

    if (code == null || code.length < 8) {
      if (_knownProduct != null || _lastLookedUp != null) {
        setState(() {
          _knownProduct = null;
          _lastLookedUp = null;
        });
      }
      return;
    }

    _lookupBarcode(code);
  }

  /// Known barcode -> fill in name and category from the products table.
  Future<void> _lookupBarcode(String code) async {
    if (code == _lastLookedUp) return;
    _lastLookedUp = code;

    try {
      final product = await BatchService.findProductByBarcode(code);
      if (!mounted || _lastLookedUp != code) return;

      setState(() {
        _knownProduct = product;
        if (product != null) {
          productController.text = product['name']?.toString() ?? '';
          final cat = product['category']?.toString() ?? '';
          if (cat.isNotEmpty) {
            if (!_categories.contains(cat)) {
              _categories = [cat, ..._categories];
            }
            _selectedCategory = cat;
          }
        }
      });
    } catch (e) {
      debugPrint('Barcode lookup error: $e');
    }
  }

  /// Expiry dates are stored as YYYY-MM (same as scanned items).
  String _formatMonth(DateTime date) {
    final y = date.year.toString().padLeft(4, '0');
    final m = date.month.toString().padLeft(2, '0');
    return '$y-$m';
  }

  /// The DB column is a full date, so the picked YYYY-MM is saved as the
  /// LAST day of that month (medicines are good through the end of the
  /// month). The day is only a placeholder: it is never shown or asked for.
  String _expiryForDb(String ym) {
    final parts = ym.split('-');
    final y = int.tryParse(parts[0]);
    final m = int.tryParse(parts.length > 1 ? parts[1] : '');
    if (y == null || m == null) return ym;
    final last = DateTime(y, m + 1, 0);
    return '${last.year.toString().padLeft(4, '0')}-'
        '${last.month.toString().padLeft(2, '0')}-'
        '${last.day.toString().padLeft(2, '0')}';
  }

  DateTime? _tryParseExistingExpiry(String raw) {
    if (raw.trim().isEmpty) return null;
    final parsed = DateTime.tryParse(raw);
    if (parsed != null) return parsed;
    final parts = raw.split('-');
    if (parts.length >= 2) {
      final y = int.tryParse(parts[0]);
      final m = int.tryParse(parts[1]);
      if (y != null && m != null) return DateTime(y, m, 1);
    }
    return null;
  }

  Future<void> _pickExpiryDate() async {
    final now = DateTime.now();
    final existing = _tryParseExistingExpiry(expiryController.text);

    final picked = await showDialog<DateTime>(
      context: context,
      builder: (_) => MonthYearPickerDialog(
        initial: existing ?? DateTime(now.year, now.month),
        firstYear: now.year - 1,
        lastYear: now.year + 15,
        accent: _datePickerPurple,
      ),
    );

    if (picked != null) {
      expiryController.text = _formatMonth(picked);
    }
  }

  Future<void> _saveItem() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isSaving = true);

    try {
      final productName = productController.text.trim();
      final quantity = int.tryParse(quantityController.text.trim()) ?? 1;
      final expiry = _expiryForDb(expiryController.text.trim());

      if (widget.isEditing) {
        await SupabaseService.updateItemCore(
          id: widget.existingItem!.id,
          productName: productName,
          expiryDate: expiry,
          category: _selectedCategory,
          lotNumber: lotController.text,
        );
        await SupabaseService.updateItemDetails(
          id: widget.existingItem!.id,
          quantity: quantity,
        );

        if (!mounted) return;
        TopBanner.show(
          context,
          message: 'Item updated successfully!',
          width: 320,
          alignment: Alignment.topCenter,
        );
      } else {
        // A known product already has its image; only look one up for new ones.
        final imageUrl = _knownProduct != null
            ? null
            : await SupabaseService.resolveProductImageUrl(productName);

        final result = await BatchService.saveBatch(
          productName: productName,
          expiryDate: expiry,
          category: _selectedCategory,
          barcode: barcodeController.text,
          imageUrl: imageUrl,
          quantity: quantity,
          lotNumber: lotController.text,
        );

        if (!mounted) return;

        final message = result.expiryMismatch
            ? 'This lot already exists with a different expiry date. '
                'Quantity was added; please check the expiry.'
            : result.mergedIntoExistingLot
                ? 'Lot already in inventory. Quantity updated.'
                : result.newProduct
                    ? 'New product added to inventory!'
                    : 'New lot added to existing product!';

        TopBanner.show(
          context,
          message: message,
          width: 320,
          alignment: Alignment.topCenter,
        );
      }

      BackgroundTasks.runOnceNow();

      if (!mounted) return;
      Navigator.pop(context, true);
    } catch (e) {
      debugPrint('Save error: $e');
      if (!mounted) return;
      TopBanner.show(
        context,
        message: 'Failed to save: $e',
        backgroundColor: Colors.red.shade600,
        icon: Icons.error_outline,
        width: 320,
        alignment: Alignment.topCenter,
        duration: const Duration(seconds: 4),
      );
      setState(() => _isSaving = false);
    }
  }

  InputDecoration _inputDecoration({
    required AppPalette p,
    String? hint,
    Widget? suffixIcon,
    Widget? prefixIcon,
  }) {
    return InputDecoration(
      hintText: hint,
      hintStyle: TextStyle(color: p.textSecondary, fontSize: _fieldFontSize),
      suffixIcon: suffixIcon,
      prefixIcon: prefixIcon,
      filled: true,
      fillColor: p.searchBg,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: p.cardBorder),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: p.cardBorder),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: _primaryBlue, width: 1.5),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: Colors.red, width: 1.5),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: Colors.red, width: 1.5),
      ),
    );
  }

  Widget _fieldLabel(String label, AppPalette p) {
    return Padding(
      padding: const EdgeInsets.only(left: 2, bottom: 6),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: p.textPrimary,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isEditing = widget.isEditing;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final p = AppPalette(isDark);

    // ONE text style for every field (same source TextFormField uses by
    // default), so Product Name / Expiry / Quantity / Category all match.
    final fieldStyle = (Theme.of(context).textTheme.bodyLarge ??
            const TextStyle(fontSize: 16))
        .copyWith(color: p.textPrimary, fontSize: _fieldFontSize);

    return Scaffold(
      // Fully transparent so the dialog barrier + blur show through to
      // the page underneath (inventory / dashboard / etc.).
      backgroundColor: Colors.transparent,
      body: Stack(
        children: [
          // ── Blur over whatever is behind the dialog ──
          Positioned.fill(
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
              child: Container(
                color: Colors.black.withValues(alpha: 0.08),
              ),
            ),
          ),
          SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding:
                    const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 460),
                  child: Material(
                    color: p.cardBg,
                    borderRadius: BorderRadius.circular(20),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
                      child: Form(
                        key: _formKey,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // ── Header ──
                            Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        isEditing
                                            ? 'Edit Item'
                                            : 'Add Item Manually',
                                        style: TextStyle(
                                          fontSize: 20,
                                          fontWeight: FontWeight.w700,
                                          color: p.textPrimary,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        isEditing
                                            ? 'Update the details of this item.'
                                            : 'Enter product details to add it to inventory.',
                                        style: TextStyle(
                                          fontSize: 13,
                                          color: p.textSecondary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                IconButton(
                                  onPressed: _isSaving
                                      ? null
                                      : () => Navigator.pop(context),
                                  icon: Icon(
                                    Icons.close,
                                    size: 22,
                                    color: p.textSecondary,
                                  ),
                                  tooltip: 'Close',
                                ),
                              ],
                            ),
                            const SizedBox(height: 20),

                            // ── Barcode (new items only) ──
                            if (!isEditing) ...[
                              _fieldLabel('Barcode', p),
                              TextFormField(
                                controller: barcodeController,
                                keyboardType: TextInputType.number,
                                textInputAction: TextInputAction.next,
                                inputFormatters: [
                                  FilteringTextInputFormatter.digitsOnly,
                                ],
                                onChanged: _onBarcodeChanged,
                                style: fieldStyle,
                                decoration: _inputDecoration(
                                  p: p,
                                  hint: 'Type the number under the barcode',
                                ),
                              ),
                              if (_knownProduct != null)
                                Padding(
                                  padding: const EdgeInsets.only(
                                    left: 2,
                                    top: 6,
                                  ),
                                  child: Text(
                                    'Known product: name and category filled in.',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: Colors.green.shade600,
                                    ),
                                  ),
                                ),
                              const SizedBox(height: 16),
                            ],

                            // ── Product Name ──
                            _fieldLabel('Product Name', p),
                            TextFormField(
                              controller: productController,
                              readOnly: _knownProduct != null,
                              textInputAction: TextInputAction.next,
                              style: fieldStyle,
                              decoration: _inputDecoration(
                                p: p,
                                hint: 'e.g. Biogesic 500mg',
                              ),
                              validator: (value) =>
                                  (value == null || value.trim().isEmpty)
                                  ? 'Please enter a product name'
                                  : null,
                            ),
                            const SizedBox(height: 16),

                            // ── Expiry Date ──
                            _fieldLabel('Expiry Date', p),
                            TextFormField(
                              controller: expiryController,
                              readOnly: true,
                              onTap: _pickExpiryDate,
                              style: fieldStyle,
                              decoration: _inputDecoration(
                                p: p,
                                hint: 'Tap to select date',
                                suffixIcon: Icon(
                                  Icons.calendar_today_outlined,
                                  size: 18,
                                  color: p.textSecondary,
                                ),
                              ),
                              validator: (value) =>
                                  (value == null || value.trim().isEmpty)
                                  ? 'Please select an expiry date'
                                  : null,
                            ),
                            const SizedBox(height: 16),

                            // ── Lot Number──
                            _fieldLabel('Lot Number', p),
                            TextFormField(
                              controller: lotController,
                              textInputAction: TextInputAction.next,
                              style: fieldStyle,
                              decoration: _inputDecoration(
                                p: p,
                                hint: 'e.g. A12345',
                              ),
                            ),
                            const SizedBox(height: 16),

                            // ── Quantity ──
                            _fieldLabel('Quantity', p),
                            TextFormField(
                              controller: quantityController,
                              keyboardType: TextInputType.number,
                              inputFormatters: [
                                FilteringTextInputFormatter.digitsOnly,
                              ],
                              textAlign: TextAlign.left,
                              style: fieldStyle,
                              decoration: _inputDecoration(
                                p: p,
                                hint: 'Enter quantity',
                              ),
                              validator: (value) {
                                final text = (value ?? '').trim();
                                if (text.isEmpty) {
                                  return 'Please enter a quantity';
                                }
                                final n = int.tryParse(text);
                                if (n == null || n < 1) {
                                  return 'Must be at least 1';
                                }
                                return null;
                              },
                            ),
                            const SizedBox(height: 16),

                            // ── Category ──
                            _fieldLabel('Category', p),
                            DropdownButtonFormField<String>(
                              initialValue: _selectedCategory,
                              isExpanded: true,
                              decoration: _inputDecoration(p: p),
                              dropdownColor: p.cardBg,
                              borderRadius: BorderRadius.circular(10),
                              menuMaxHeight: 300,
                              icon: Icon(
                                Icons.keyboard_arrow_down,
                                color: p.textSecondary,
                              ),
                              style: fieldStyle,
                              items: _categories
                                  .map(
                                    (c) => DropdownMenuItem(
                                      value: c,
                                      child: Text(c, style: fieldStyle),
                                    ),
                                  )
                                  .toList(),
                              onChanged: (value) {
                                if (value != null) {
                                  setState(() => _selectedCategory = value);
                                }
                              },
                            ),

                            const SizedBox(height: 24),

                            // ── Actions ──
                            // Cancel is now `Expanded` (equal to Save Changes'
                            // column) so "Cancel" no longer wraps to
                            // "Canc\nel". Save Changes keeps flex 2, so the
                            // row is still 1/3 : 2/3 in favor of the primary
                            // action.
                            Row(
                              children: [
                                Expanded(
                                  flex: 2,
                                  child: SizedBox(
                                    height: 48,
                                    child: OutlinedButton(
                                      onPressed: _isSaving
                                          ? null
                                          : () => Navigator.pop(context),
                                      style: OutlinedButton.styleFrom(
                                        side:
                                            BorderSide(color: p.cardBorder),
                                        shape: RoundedRectangleBorder(
                                          borderRadius:
                                              BorderRadius.circular(10),
                                        ),
                                      ),
                                      child: Text(
                                        'Cancel',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w600,
                                          color: p.textPrimary,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  flex: 3,
                                  child: SizedBox(
                                    height: 48,
                                    child: ElevatedButton(
                                      onPressed:
                                          _isSaving ? null : _saveItem,
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: _primaryBlue,
                                        foregroundColor: Colors.white,
                                        disabledBackgroundColor:
                                            _primaryBlue.withValues(
                                          alpha: 0.6,
                                        ),
                                        elevation: 0,
                                        shape: RoundedRectangleBorder(
                                          borderRadius:
                                              BorderRadius.circular(10),
                                        ),
                                      ),
                                      child: _isSaving
                                          ? const SizedBox(
                                              width: 20,
                                              height: 20,
                                              child:
                                                  CircularProgressIndicator(
                                                strokeWidth: 2,
                                                color: Colors.white,
                                              ),
                                            )
                                          : Text(
                                              isEditing
                                                  ? 'Save Changes'
                                                  : 'Add to Inventory',
                                              maxLines: 1,
                                              overflow:
                                                  TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                fontSize: 14,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Month + year picker (no day). Returns the first day of the chosen month.
class MonthYearPickerDialog extends StatefulWidget {
  final DateTime initial;
  final int firstYear;
  final int lastYear;
  final Color accent;

  const MonthYearPickerDialog({
    required this.initial,
    required this.firstYear,
    required this.lastYear,
    required this.accent,
  });

  @override
  State<MonthYearPickerDialog> createState() => _MonthYearPickerDialogState();
}

class _MonthYearPickerDialogState extends State<MonthYearPickerDialog> {
  static const _months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];

  late int _year;
  late int _month;

  @override
  void initState() {
    super.initState();
    _year = widget.initial.year.clamp(widget.firstYear, widget.lastYear);
    _month = widget.initial.month;
  }

  @override
  Widget build(BuildContext context) {
    final accent = widget.accent;
    const ink = Color(0xFF1E293B);
    final now = DateTime.now();

    return Dialog(
      backgroundColor: Colors.white,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 340),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: double.infinity,
              color: accent,
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'SELECT MONTH & YEAR',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 1.2,
                      color: Colors.white70,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '${_months[_month - 1]} $_year',
                    style: const TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  IconButton(
                    icon: const Icon(Icons.chevron_left, color: ink),
                    onPressed: _year > widget.firstYear
                        ? () => setState(() => _year--)
                        : null,
                  ),
                  Text(
                    '$_year',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: ink,
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.chevron_right, color: ink),
                    onPressed: _year < widget.lastYear
                        ? () => setState(() => _year++)
                        : null,
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: GridView.count(
                crossAxisCount: 3,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
                childAspectRatio: 2.0,
                children: List.generate(12, (i) {
                  final m = i + 1;
                  final selected = m == _month;
                  final isThisMonth = _year == now.year && m == now.month;
                  return InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => setState(() => _month = m),
                    child: Container(
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: selected ? accent : Colors.transparent,
                        borderRadius: BorderRadius.circular(10),
                        border: isThisMonth && !selected
                            ? Border.all(color: accent, width: 1.5)
                            : null,
                      ),
                      child: Text(
                        _months[i],
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          color: selected ? Colors.white : ink,
                        ),
                      ),
                    ),
                  );
                }),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 12, 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    style: TextButton.styleFrom(foregroundColor: accent),
                    child: const Text(
                      'CANCEL',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.6,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () =>
                        Navigator.pop(context, DateTime(_year, _month)),
                    style: TextButton.styleFrom(foregroundColor: accent),
                    child: const Text(
                      'OK',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.6,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}