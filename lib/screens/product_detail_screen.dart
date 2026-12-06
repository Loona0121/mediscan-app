import 'dart:ui' show ImageFilter;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../services/batch_service.dart';
import '../utils/app_palette.dart';
import '../widgets/top_banner.dart';
import '../widgets/web_shell.dart';
import 'inventory.dart';
import 'manual_add_item.dart';

/// Separate page for ONE product: header, status mix, and its lots
/// (with edit / archive). Opened from the inventory list.
class ProductDetailScreen extends StatefulWidget {
  final ProductItem product;
  final bool canEdit;
  final bool canManage;

  // Only used for the web header bar.
  final String? photoUrl;
  final String? displayName;
  final String? roleLabel;
  final bool hasUnread;

  const ProductDetailScreen({
    super.key,
    required this.product,
    required this.canEdit,
    required this.canManage,
    this.photoUrl,
    this.displayName,
    this.roleLabel,
    this.hasUnread = false,
  });

  @override
  State<ProductDetailScreen> createState() => _ProductDetailScreenState();
}

class _ProductDetailScreenState extends State<ProductDetailScreen> {
  late ProductItem _product = widget.product;

  Future<void> _reload() async {
    try {
      final data = await BatchService.fetchProductsWithBatches();
      final matches = data
          .map(ProductItem.fromMap)
          .where((x) => x.id == _product.id)
          .toList();

      if (!mounted) return;

      if (matches.isEmpty) {
        Navigator.pop(context);
        return;
      }
      setState(() => _product = matches.first);
    } catch (e) {
      if (!mounted) return;
      showErrorBanner(context, 'Failed to refresh: ${errorText(e)}');
    }
  }

  Future<void> _edit(BatchItem batch) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _EditLotDialog(product: _product, batch: batch),
    );
    if (saved == true && mounted) {
      showSuccessBanner(context, 'Lot updated.');
      await _reload();
    }
  }

  Future<void> _addLot() async {
    final message = await showDialog<String>(
      context: context,
      builder: (_) => _AddLotDialog(product: _product),
    );
    if (message != null && mounted) {
      showSuccessBanner(context, message);
      await _reload();
    }
  }

  Future<void> _editProduct() async {
    final saved = await showEditProductDialog(context, _product);
    if (saved == true && mounted) {
      showSuccessBanner(context, 'Product updated.');
      await _reload();
    }
  }

  Future<void> _archive(BatchItem batch) async {
    if (!widget.canManage) return;

    final reason = await showArchiveReasonDialog(
      context,
      title: 'Archive Lot',
      name: _product.name,
      details: 'Lot: ${batch.lotLabel}  •  Exp ${batch.formattedExpiry}  •  '
          '${batch.quantity} pcs',
      warning: batch.status == ExpiryStatus.safe
          ? 'This lot is still SAFE. Archiving removes it from inventory '
              'and expiry alerts.'
          : null,
    );
    if (reason == null) return;

    try {
      await BatchService.archiveBatch(id: batch.id, reason: reason);
      if (!mounted) return;
      showSuccessBanner(context, 'Lot archived.');

      // Update the page right away, then confirm with a reload.
      final remaining =
          _product.batches.where((b) => b.id != batch.id).toList();
      if (remaining.isEmpty) {
        Navigator.pop(context, true); // back to the inventory list
        return;
      }
      setState(() {
        _product = ProductItem(
          id: _product.id,
          name: _product.name,
          barcode: _product.barcode,
          category: _product.category,
          imageUrl: _product.imageUrl,
          batches: remaining,
        );
      });
      await _reload();
    } catch (e) {
      debugPrint('Archive error: $e');
      if (!mounted) return;
      showErrorBanner(context, errorText(e));
      await _reload(); // the archive may have gone through anyway
    }
  }

  String _initials(String? name) {
    if (name == null || name.trim().isEmpty) return 'AC';
    final parts = name.trim().split(RegExp(r'\s+'));
    if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
    return '${parts.first.substring(0, 1)}${parts.last.substring(0, 1)}'
        .toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final p = AppPalette(isDark);

    if (kIsWeb) {
      return WebShell(
        activeRoute: 'inventory',
        photoUrl: widget.photoUrl,
        displayName: widget.displayName,
        headerBar: WebTopBar(
          pageTitle: 'Inventory Report',
          pageSubtitle: 'Product details',
          hasUnread: widget.hasUnread,
          photoUrl: widget.photoUrl,
          displayName: widget.displayName,
          roleLabel: widget.roleLabel,
          initials: _initials(widget.displayName),
          onBellTap: () {},
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => Navigator.maybePop(context),
                icon: Icon(Icons.arrow_back, size: 18, color: p.textSecondary),
                label: Text(
                  'Back to inventory',
                  style: TextStyle(color: p.textSecondary),
                ),
              ),
            ),
            const SizedBox(height: 8),
            _body(p),
          ],
        ),
      );
    }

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
          'Product details',
          style: TextStyle(
            color: p.textPrimary,
            fontWeight: FontWeight.bold,
            fontSize: 18,
          ),
        ),
      ),
      body: RefreshIndicator(
        onRefresh: _reload,
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          child: _body(p),
        ),
      ),
    );
  }

  Widget _body(AppPalette p) {
    final lots = _product.batches;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _headerCard(p),
        const SizedBox(height: 22),
        Row(
          children: [
            Expanded(
              child: Text(
                'LOTS (${lots.length})  •  NEAREST EXPIRY FIRST',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: p.textSecondary,
                  letterSpacing: 0.8,
                ),
              ),
            ),
            if (widget.canEdit)
              FilledButton.icon(
                onPressed: _addLot,
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Add Lot'),
                style: FilledButton.styleFrom(
                  backgroundColor: _formBlue,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 10),
        if (lots.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(28),
            decoration: p.cardDecoration,
            child: Center(
              child: Text(
                'No active lots for this product.',
                style: TextStyle(color: p.textSecondary),
              ),
            ),
          )
        else
          LayoutBuilder(
            builder: (context, c) =>
                c.maxWidth >= 700 ? _lotsTable(p) : _lotsCards(p),
          ),
        const SizedBox(height: 40),
      ],
    );
  }

  // ── Header ──────────────────────────────────────────────────────────

  Widget _headerCard(AppPalette p) {
    final url = _product.imageUrl;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: p.cardDecoration,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Container(
              width: 150,
              height: 150,
              color: Colors.white,
              padding: const EdgeInsets.all(8),
              child: url != null && url.isNotEmpty
                  ? Image.network(
                      url,
                      fit: BoxFit.contain,
                      errorBuilder: (_, __, ___) => const Icon(
                        Icons.medication_outlined,
                        color: invPrimary,
                        size: 56,
                      ),
                    )
                  : const Icon(
                      Icons.medication_outlined,
                      color: invPrimary,
                      size: 56,
                    ),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.qr_code_2, size: 16, color: p.textSecondary),
                    const SizedBox(width: 4),
                    Flexible(
                      child: SelectableText(
                        _product.barcodeLabel,
                        style: TextStyle(
                          fontSize: 12,
                          letterSpacing: 0.4,
                          fontWeight: FontWeight.w600,
                          color: p.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        _product.name,
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                          color: p.textPrimary,
                        ),
                      ),
                    ),
                    if (widget.canEdit)
                      IconButton(
                        tooltip: 'Edit product',
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(),
                        icon: Icon(Icons.edit_outlined,
                            size: 20, color: p.textSecondary),
                        onPressed: _editProduct,
                      ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  _product.category,
                  style: TextStyle(fontSize: 13, color: p.textSecondary),
                ),
                const SizedBox(height: 10),
                StatusChips(item: _product),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 24,
                  runSpacing: 10,
                  children: [
                    _stat('Total qty', _product.totalQty.toString(), p),
                    _stat('Good qty', _product.goodQty.toString(), p),
                    _stat('Lots', _product.batches.length.toString(), p),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _stat(String label, String value, AppPalette p) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label.toUpperCase(),
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.6,
            color: p.textSecondary,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w800,
            color: p.textPrimary,
          ),
        ),
      ],
    );
  }

  // ── Lots ────────────────────────────────────────────────────────────

  Widget _lotPill(BatchItem b) {
    final c = colorForStatus(b.status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(
        color: c.withOpacity(0.15),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        b.daysRemainingLabel,
        style: TextStyle(
          color: c,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  Widget _actions(BatchItem b, AppPalette p) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.canEdit)
          IconButton(
            tooltip: 'Edit lot',
            icon: Icon(Icons.edit_outlined, size: 20, color: p.textSecondary),
            onPressed: () => _edit(b),
          ),
        if (widget.canManage)
          IconButton(
            tooltip: 'Archive lot',
            icon: Icon(Icons.archive_outlined,
                size: 20, color: p.textSecondary),
            onPressed: () => _archive(b),
          ),
      ],
    );
  }

  Widget _lotsTable(AppPalette p) {
    final head = TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w700,
      color: p.textSecondary,
    );

    return Container(
      decoration: p.cardDecoration,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            child: Row(
              children: [
                Expanded(flex: 3, child: Text('Lot No.', style: head)),
                Expanded(flex: 2, child: Text('Expiry Date', style: head)),
                Expanded(flex: 2, child: Text('Status', style: head)),
                Expanded(flex: 1, child: Text('Qty', style: head)),
                SizedBox(
                  width: 96,
                  child: Text('Actions',
                      textAlign: TextAlign.center, style: head),
                ),
              ],
            ),
          ),
          for (final b in _product.batches)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: p.rowDivider)),
              ),
              child: Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: Text(
                      b.lotLabel,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w400,
                        color: b.isPlaceholderLot
                            ? p.textSecondary
                            : p.textPrimary,
                        fontStyle: b.isPlaceholderLot
                            ? FontStyle.italic
                            : FontStyle.normal,
                      ),
                    ),
                  ),
                  Expanded(
                    flex: 2,
                    child: Text(
                      b.formattedExpiry,
                      style: TextStyle(color: p.textPrimary),
                    ),
                  ),
                  Expanded(
                    flex: 2,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: _lotPill(b),
                    ),
                  ),
                  Expanded(
                    flex: 1,
                    child: Text(
                      b.quantity.toString(),
                      style: TextStyle(color: p.textPrimary),
                    ),
                  ),
                  SizedBox(
                    width: 96,
                    child: Center(child: _actions(b, p)),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _lotsCards(AppPalette p) {
    return Column(
      children: [
        for (final b in _product.batches)
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
            decoration: BoxDecoration(
              color: p.cardBg,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: p.cardBorder),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Lot: ${b.lotLabel}',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 14,
                          color: p.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          _lotPill(b),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              'Exp ${b.formattedExpiry}  •  Qty ${b.quantity}',
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                color: p.textSecondary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                _actions(b, p),
              ],
            ),
          ),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────────────
// Shared look for the edit forms (same style as "Add Item Manually":
// white card, gray fields, blue primary button).
// ─────────────────────────────────────────────────────────────────────
const Color _formBlue = Color(0xFF4D7CFE);
const Color _pickerPurple = Color(0xFF6A1BFF);
const double _formFontSize = 16;

// Same source TextFormField uses (theme bodyLarge), so the dropdown menu
// items match the other fields' font.
TextStyle _formTextStyle(BuildContext context, AppPalette p) =>
    (Theme.of(context).textTheme.bodyLarge ?? const TextStyle())
        .copyWith(color: p.textPrimary, fontSize: _formFontSize);

InputDecoration _formDecoration(
  AppPalette p, {
  String? hint,
  Widget? suffixIcon,
}) {
  OutlineInputBorder border(Color c, [double w = 1]) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: c, width: w),
      );

  return InputDecoration(
    hintText: hint,
    hintStyle: TextStyle(color: p.textSecondary, fontSize: _formFontSize),
    suffixIcon: suffixIcon,
    filled: true,
    fillColor: p.searchBg,
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
    border: border(p.cardBorder),
    enabledBorder: border(p.cardBorder),
    focusedBorder: border(_formBlue, 1.5),
    errorBorder: border(Colors.red, 1.5),
    focusedErrorBorder: border(Colors.red, 1.5),
  );
}

Widget _formLabel(String label, AppPalette p) {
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

class _FormDialogShell extends StatelessWidget {
  final String title;
  final String subtitle;
  final List<Widget> fields;
  final String confirmLabel;
  final bool saving;
  final bool confirmEnabled;
  final VoidCallback onConfirm;

  const _FormDialogShell({
    required this.title,
    required this.subtitle,
    required this.fields,
    required this.confirmLabel,
    required this.saving,
    this.confirmEnabled = true,
    required this.onConfirm,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final p = AppPalette(isDark);

    return BackdropFilter(
      filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
      child: Dialog(
        backgroundColor: p.cardBg,
        surfaceTintColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w700,
                              color: p.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            subtitle,
                            style: TextStyle(
                              fontSize: 13,
                              color: p.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed:
                          saving ? null : () => Navigator.pop(context),
                      icon: Icon(Icons.close, size: 22, color: p.textSecondary),
                      tooltip: 'Close',
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                ...fields,
                const SizedBox(height: 24),
                Row(
                  children: [
                    Expanded(
                      flex: 2,
                      child: SizedBox(
                        height: 48,
                        child: OutlinedButton(
                          onPressed: saving
                              ? null
                              : () => Navigator.pop(context),
                          style: OutlinedButton.styleFrom(
                            side: BorderSide(color: p.cardBorder),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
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
                          onPressed: (saving || !confirmEnabled) ? null : onConfirm,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: _formBlue,
                            foregroundColor: Colors.white,
                            disabledBackgroundColor:
                                _formBlue.withValues(alpha: 0.6),
                            elevation: 0,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          child: saving
                              ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : Text(
                                  confirmLabel,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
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
    );
  }
}

// ─────────────────────────────────────────────────────────────────────
// Edit product dialog (name, barcode, category).
// Public so the inventory table can open it too. Returns true if saved.
// ─────────────────────────────────────────────────────────────────────
Future<bool?> showEditProductDialog(BuildContext context, ProductItem product) {
  return showDialog<bool>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.10),
    builder: (_) => _EditProductDialog(product: product),
  );
}

class _EditProductDialog extends StatefulWidget {
  final ProductItem product;

  const _EditProductDialog({required this.product});

  @override
  State<_EditProductDialog> createState() => _EditProductDialogState();
}

class _EditProductDialogState extends State<_EditProductDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name =
      TextEditingController(text: widget.product.name);
  late final TextEditingController _barcode =
      TextEditingController(text: widget.product.barcode ?? '');

  late List<String> _categories;
  late String _category;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _categories = ['Branded', 'Generics', 'Pharmacy Convenience'];
    final current = widget.product.category;
    if (current.isNotEmpty && !_categories.contains(current)) {
      _categories = [current, ..._categories];
    }
    _category = current.isNotEmpty ? current : 'Pharmacy Convenience';
  }

  @override
  void dispose() {
    _name.dispose();
    _barcode.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;

    final typed = _barcode.text.trim();
    final code = typed.isEmpty ? null : BatchService.normalizeBarcode(typed);
    if (typed.isNotEmpty && code == null) {
      showErrorBanner(context, 'Enter a valid barcode, or leave it blank.');
      return;
    }

    setState(() => _saving = true);
    try {
      await Supabase.instance.client.from('products').update({
        'name': _name.text.trim(),
        'barcode': code,
        'category': _category,
      }).eq('id', widget.product.id);

      if (!mounted) return;
      Navigator.pop(context, true);
    } on PostgrestException catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      if (e.code == '23505') {
        showErrorBanner(
            context, 'That barcode is already used by another product.');
      } else {
        showErrorBanner(context, e.message);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      showErrorBanner(context, errorText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final p = AppPalette(isDark);
    final fieldStyle = _formTextStyle(context, p);

    return Form(
      key: _formKey,
      child: _FormDialogShell(
        title: 'Edit Product',
        subtitle: 'Update the details of this product.',
        confirmLabel: 'Save Changes',
        saving: _saving,
        onConfirm: _save,
        fields: [
          _formLabel('Product Name', p),
          TextFormField(
            controller: _name,
            textInputAction: TextInputAction.next,
            style: fieldStyle,
            decoration: _formDecoration(p, hint: 'e.g. Biogesic 500mg'),
            validator: (v) => (v == null || v.trim().isEmpty)
                ? 'Please enter a product name'
                : null,
          ),
          const SizedBox(height: 16),
          _formLabel('Barcode', p),
          TextFormField(
            controller: _barcode,
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.next,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            style: fieldStyle,
            decoration:
                _formDecoration(p, hint: 'Type the number under the barcode'),
          ),
          Padding(
            padding: const EdgeInsets.only(left: 2, top: 6),
          ),
          const SizedBox(height: 16),
          _formLabel('Category', p),
          DropdownButtonFormField<String>(
            initialValue: _category,
            isExpanded: true,
            decoration: _formDecoration(p),
            dropdownColor: p.cardBg,
            borderRadius: BorderRadius.circular(10),
            menuMaxHeight: 300,
            icon: Icon(Icons.keyboard_arrow_down, color: p.textSecondary),
            style: fieldStyle,
            items: _categories
                .map((c) => DropdownMenuItem(
                      value: c,
                      child: Text(c, style: fieldStyle),
                    ))
                .toList(),
            onChanged: (v) {
              if (v != null) setState(() => _category = v);
            },
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────
// Edit lot dialog (lot number, expiry, quantity)
// ─────────────────────────────────────────────────────────────────────
class _EditLotDialog extends StatefulWidget {
  final ProductItem product;
  final BatchItem batch;

  const _EditLotDialog({required this.product, required this.batch});

  @override
  State<_EditLotDialog> createState() => _EditLotDialogState();
}

class _EditLotDialogState extends State<_EditLotDialog> {
  final _formKey = GlobalKey<FormState>();

  late final TextEditingController _lot = TextEditingController(
    text: widget.batch.isPlaceholderLot ? '' : widget.batch.lotNumber,
  );
  // Shown as YYYY-MM, same as everywhere else in the app.
  late final TextEditingController _expiry =
      TextEditingController(text: widget.batch.formattedExpiry);
  late final TextEditingController _qty =
      TextEditingController(text: widget.batch.quantity.toString());

  DateTime? _pickedMonth;
  bool _saving = false;

  @override
  void dispose() {
    _lot.dispose();
    _expiry.dispose();
    _qty.dispose();
    super.dispose();
  }

  Future<void> _pickExpiry() async {
    final now = DateTime.now();
    final picked = await showDialog<DateTime>(
      context: context,
      builder: (_) => MonthYearPickerDialog(
        initial: _pickedMonth ?? widget.batch.expiry ?? DateTime(now.year, now.month),
        firstYear: now.year - 5,
        lastYear: now.year + 15,
        accent: _pickerPurple,
      ),
    );

    if (picked != null) {
      setState(() {
        _pickedMonth = picked;
        _expiry.text = '${picked.year.toString().padLeft(4, '0')}-'
            '${picked.month.toString().padLeft(2, '0')}';
      });
    }
  }

  /// Same rule as the Add Item form: a picked month is saved as the
  /// LAST day of that month.
  String _lastDayOfMonth(DateTime m) {
    final last = DateTime(m.year, m.month + 1, 0);
    return '${last.year.toString().padLeft(4, '0')}-'
        '${last.month.toString().padLeft(2, '0')}-'
        '${last.day.toString().padLeft(2, '0')}';
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;

    final qty = int.parse(_qty.text.trim());

    setState(() => _saving = true);
    try {
      await BatchService.updateBatch(
        id: widget.batch.id,
        lotNumber: _lot.text,
        // Untouched expiry keeps its original stored value.
        expiryDate: _pickedMonth != null
            ? _lastDayOfMonth(_pickedMonth!)
            : widget.batch.expiryRaw,
        quantity: qty,
      );
      if (!mounted) return;
      Navigator.pop(context, true);
    } on FormatException {
      if (!mounted) return;
      setState(() => _saving = false);
      showErrorBanner(context, 'Please pick a valid expiry date.');
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      showErrorBanner(context, errorText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final p = AppPalette(isDark);
    final fieldStyle = _formTextStyle(context, p);

    return Form(
      key: _formKey,
      child: _FormDialogShell(
        title: 'Edit Lot',
        subtitle: widget.product.name,
        confirmLabel: 'Save Changes',
        saving: _saving,
        onConfirm: _save,
        fields: [
          _formLabel('Lot Number', p),
          TextFormField(
            controller: _lot,
            textCapitalization: TextCapitalization.characters,
            textInputAction: TextInputAction.next,
            style: fieldStyle,
            decoration: _formDecoration(p, hint: 'e.g. A12345'),
          ),
          const SizedBox(height: 16),
          _formLabel('Expiry Date', p),
          TextFormField(
            controller: _expiry,
            readOnly: true,
            onTap: _pickExpiry,
            style: fieldStyle,
            decoration: _formDecoration(
              p,
              hint: 'Tap to select date',
              suffixIcon: Icon(
                Icons.calendar_today_outlined,
                size: 18,
                color: p.textSecondary,
              ),
            ),
            validator: (v) => (v == null || v.trim().isEmpty)
                ? 'Please select an expiry date'
                : null,
          ),
          const SizedBox(height: 16),
          _formLabel('Quantity', p),
          TextFormField(
            controller: _qty,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            style: fieldStyle,
            decoration: _formDecoration(p, hint: 'Enter quantity'),
            validator: (v) {
              final text = (v ?? '').trim();
              if (text.isEmpty) return 'Please enter a quantity';
              if (int.tryParse(text) == null) return 'Enter a valid quantity';
              return null;
            },
          ),
        ],
      ),
    );
  }
}


// ─────────────────────────────────────────────────────────────────────
// Add a new lot to a product that already exists (barcode/name/category
// come from the product, so nothing has to be retyped).
// Pops with a success message, or null when cancelled.
// ─────────────────────────────────────────────────────────────────────
class _AddLotDialog extends StatefulWidget {
  final ProductItem product;

  const _AddLotDialog({required this.product});

  @override
  State<_AddLotDialog> createState() => _AddLotDialogState();
}

class _AddLotDialogState extends State<_AddLotDialog> {
  final _formKey = GlobalKey<FormState>();
  final _lot = TextEditingController();
  final _expiry = TextEditingController();
  final _qty = TextEditingController();

  DateTime? _pickedMonth;
  bool _saving = false;

  @override
  void dispose() {
    _lot.dispose();
    _expiry.dispose();
    _qty.dispose();
    super.dispose();
  }

  Future<void> _pickExpiry() async {
    final now = DateTime.now();
    final picked = await showDialog<DateTime>(
      context: context,
      builder: (_) => MonthYearPickerDialog(
        initial: _pickedMonth ?? DateTime(now.year, now.month),
        firstYear: now.year - 5,
        lastYear: now.year + 15,
        accent: _pickerPurple,
      ),
    );

    if (picked != null) {
      setState(() {
        _pickedMonth = picked;
        _expiry.text = '${picked.year.toString().padLeft(4, '0')}-'
            '${picked.month.toString().padLeft(2, '0')}';
      });
    }
  }

  /// A picked month is saved as the LAST day of that month.
  String _lastDayOfMonth(DateTime m) {
    final last = DateTime(m.year, m.month + 1, 0);
    return '${last.year.toString().padLeft(4, '0')}-'
        '${last.month.toString().padLeft(2, '0')}-'
        '${last.day.toString().padLeft(2, '0')}';
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _saving = true);
    try {
      final result = await BatchService.saveBatch(
        productName: widget.product.name,
        expiryDate: _lastDayOfMonth(_pickedMonth!),
        category: widget.product.category,
        barcode: widget.product.barcode ?? '',
        imageUrl: null, // product already has its image
        quantity: int.parse(_qty.text.trim()),
        lotNumber: _lot.text,
      );
      if (!mounted) return;

      final message = result.expiryMismatch
          ? 'This lot already exists with a different expiry date. '
              'Quantity was added; please check the expiry.'
          : result.mergedIntoExistingLot
              ? 'Lot already in inventory. Quantity updated.'
              : 'New lot added.';
      Navigator.pop(context, message);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      showErrorBanner(context, errorText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final p = AppPalette(isDark);
    final fieldStyle = _formTextStyle(context, p);

    return Form(
      key: _formKey,
      child: _FormDialogShell(
        title: 'Add Lot',
        subtitle: widget.product.name,
        confirmLabel: 'Add Lot',
        saving: _saving,
        onConfirm: _save,
        fields: [
          _formLabel('Lot Number', p),
          TextFormField(
            controller: _lot,
            textCapitalization: TextCapitalization.characters,
            textInputAction: TextInputAction.next,
            style: fieldStyle,
            decoration: _formDecoration(p, hint: 'e.g. A12345'),
          ),
          const SizedBox(height: 16),
          _formLabel('Expiry Date', p),
          TextFormField(
            controller: _expiry,
            readOnly: true,
            onTap: _pickExpiry,
            style: fieldStyle,
            decoration: _formDecoration(
              p,
              hint: 'Tap to select date',
              suffixIcon: Icon(
                Icons.calendar_today_outlined,
                size: 18,
                color: p.textSecondary,
              ),
            ),
            validator: (v) => (v == null || v.trim().isEmpty)
                ? 'Please select an expiry date'
                : null,
          ),
          const SizedBox(height: 16),
          _formLabel('Quantity', p),
          TextFormField(
            controller: _qty,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            style: fieldStyle,
            decoration: _formDecoration(p, hint: 'Enter quantity'),
            validator: (v) {
              final text = (v ?? '').trim();
              if (text.isEmpty) return 'Please enter a quantity';
              final n = int.tryParse(text);
              if (n == null || n <= 0) return 'Enter a valid quantity';
              return null;
            },
          ),
        ],
      ),
    );
  }
}


// ─────────────────────────────────────────────────────────────────────
// Archive dialog (replaces delete). A reason is required.
// Used for a single lot (details page) and for whole products (main table).
// Returns the chosen reason, or null if cancelled.
// ─────────────────────────────────────────────────────────────────────
Future<String?> showArchiveReasonDialog(
  BuildContext context, {
  required String title,
  required String name,
  required String details,
  String? warning,
}) {
  return showDialog<String>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.10),
    builder: (_) => _ArchiveReasonDialog(
      title: title,
      name: name,
      details: details,
      warning: warning,
    ),
  );
}

class _ArchiveReasonDialog extends StatefulWidget {
  final String title;
  final String name;
  final String details;
  final String? warning;

  const _ArchiveReasonDialog({
    required this.title,
    required this.name,
    required this.details,
    this.warning,
  });

  @override
  State<_ArchiveReasonDialog> createState() => _ArchiveReasonDialogState();
}

class _ArchiveReasonDialogState extends State<_ArchiveReasonDialog> {
  String? _reason;

  Widget _reasonRow(String r, AppPalette p, {required bool last}) {
    final selected = _reason == r;

    return InkWell(
      onTap: () => setState(() => _reason = selected ? null : r),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        decoration: BoxDecoration(
          border: last
              ? null
              : Border(bottom: BorderSide(color: p.rowDivider)),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                r,
                style: TextStyle(fontSize: 14, color: p.textPrimary),
              ),
            ),
            AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                color: selected ? _formBlue : Colors.transparent,
                borderRadius: BorderRadius.circular(4),
                border: Border.all(color: _formBlue, width: 2),
              ),
              child: selected
                  ? const Icon(Icons.check, size: 16, color: Colors.white)
                  : null,
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final p = AppPalette(isDark);
    final warn = colorForStatus(ExpiryStatus.warning);
    final reasons = BatchService.archiveReasons.toList();

    return _FormDialogShell(
      title: widget.title,
      subtitle: 'Choose why this is being archived.',
      confirmLabel: 'Archive',
      confirmEnabled: _reason != null,
      saving: false,
      onConfirm: () => Navigator.pop(context, _reason),
      fields: [
        Text(
          widget.name,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: p.textPrimary,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          widget.details,
          style: TextStyle(fontSize: 13, color: p.textSecondary),
        ),
        if (widget.warning != null) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: warn.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: warn),
            ),
            child: Text(
              widget.warning!,
              style: TextStyle(fontSize: 13, color: p.textPrimary),
            ),
          ),
        ],
        const SizedBox(height: 16),
        _formLabel('Reason', p),
        Container(
          decoration: BoxDecoration(
            border: Border.all(color: p.cardBorder),
            borderRadius: BorderRadius.circular(12),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              for (var i = 0; i < reasons.length; i++)
                _reasonRow(reasons[i], p, last: i == reasons.length - 1),
            ],
          ),
        ),
        const SizedBox(height: 10),
      ],
    );
  }
}