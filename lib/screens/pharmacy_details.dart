import 'package:flutter/material.dart';
import '../services/pharmacy_service.dart';
import '../services/account_service.dart';
import '../services/session_service.dart';
import '../utils/app_palette.dart';   // ← ADDED
import '../widgets/top_banner.dart';

class PharmacyDetailsScreen extends StatefulWidget {
  const PharmacyDetailsScreen({super.key});

  @override
  State<PharmacyDetailsScreen> createState() => _PharmacyDetailsScreenState();
}

class _PharmacyDetailsScreenState extends State<PharmacyDetailsScreen> {
  final _nameController = TextEditingController();
  final _addressController = TextEditingController();
  final _phoneController = TextEditingController();
  final _emailController = TextEditingController();

  static const _types = ['Retail Pharmacy', 'Hospital Pharmacy', 'Clinic Pharmacy'];
  String _selectedType = 'Retail Pharmacy';

  bool _isLoading = true;
  bool _isSaving = false;
  bool _isAdmin = false;
  bool _isCheckingAccess = true;

  // Required-field errors show after "Save Changes" is tapped, or as soon
  // as the user has edited (and emptied) a field.
  bool _submitted = false;
  final Set<TextEditingController> _touched = {};

  bool _showEmptyError(TextEditingController c) =>
      c.text.trim().isEmpty && (_submitted || _touched.contains(c));

  String? get _nameError =>
      _showEmptyError(_nameController) ? 'Pharmacy name is required.' : null;

  String? get _addressError => _showEmptyError(_addressController)
      ? 'Business address is required.'
      : null;

  // One text style for every input (text fields AND the type dropdown).
  TextStyle _fieldStyle(AppPalette p) =>
      (Theme.of(context).textTheme.bodyLarge ?? const TextStyle())
          .copyWith(color: p.textPrimary, fontSize: 16);

  @override
  void initState() {
    super.initState();
    _checkAccess();
  }

  Future<void> _checkAccess() async {
    try {
      final email = await SessionService.email;
      if (email == null || email.isEmpty) {
        if (mounted) {
          setState(() {
            _isAdmin = false;
            _isCheckingAccess = false;
            _isLoading = false;
          });
        }
        return;
      }

      final isAdmin = await AccountService.isAdmin(email);
      if (!mounted) return;

      setState(() {
        _isAdmin = isAdmin;
        _isCheckingAccess = false;
      });

      if (isAdmin) {
        await _load();
      } else if (mounted) {
        setState(() => _isLoading = false);
      }
    } catch (e) {
      debugPrint('PharmacyDetails access check failed: $e');
      if (mounted) {
        setState(() {
          _isAdmin = false;
          _isCheckingAccess = false;
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _load() async {
    final details = await PharmacyService.getDetails();
    if (!mounted) return;
    setState(() {
      _nameController.text = details['name']!;
      _addressController.text = details['address']!;
      _phoneController.text = details['phone']!;
      _emailController.text = details['email']!;
      _selectedType =
          _types.contains(details['type']) ? details['type']! : _types.first;
      _isLoading = false;
    });
  }

  Future<void> _save() async {
    if (!_isAdmin) return;

    // Show inline errors for every required field at once.
    setState(() => _submitted = true);
    if (_nameError != null || _addressError != null) return;

    setState(() => _isSaving = true);
    try {
      await PharmacyService.saveDetails(
        name: _nameController.text.trim(),
        address: _addressController.text.trim(),
        phone: _phoneController.text.trim(),
        email: _emailController.text.trim(),
        type: _selectedType,
      );
      if (!mounted) return;
      setState(() => _isSaving = false);

      // Same top banner used for "Profile updated successfully!".
      TopBanner.show(
        context,
        message: 'Pharmacy details saved!',
        width: 320,
        alignment: Alignment.topCenter,
      );
    } catch (e) {
      debugPrint('Save pharmacy details failed: $e');
      if (!mounted) return;
      setState(() => _isSaving = false);
      TopBanner.show(
        context,
        message: 'Failed to save pharmacy details.',
        backgroundColor: Colors.red,
        icon: Icons.error_outline,
        duration: const Duration(seconds: 4),
        width: 320,
        alignment: Alignment.topCenter,
      );
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _addressController.dispose();
    _phoneController.dispose();
    _emailController.dispose();
    super.dispose();
  }

  // ← CHANGED: now takes `p` so every color is theme-aware.
  Widget _field(
    String label,
    IconData icon,
    TextEditingController controller,
    AppPalette p, {
    TextInputType? keyboardType,
    String? errorText,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 16, color: const Color(0xFF3C83F6)),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: p.textPrimary,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        TextField(
          controller: controller,
          keyboardType: keyboardType,
          onChanged: (_) => setState(() => _touched.add(controller)),
          style: _fieldStyle(p),
          decoration: InputDecoration(
            errorText: errorText,
            errorMaxLines: 2,
            errorStyle: const TextStyle(
              color: Color(0xFFDC2626),
              fontSize: 12.5,
              height: 1.3,
            ),
            filled: true,
            fillColor: p.searchBg,
            hintStyle: TextStyle(color: p.textSecondary),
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
              borderSide: const BorderSide(color: Color(0xFF3C83F6), width: 2),
            ),
            errorBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: const BorderSide(color: Color(0xFFDC2626)),
            ),
            focusedErrorBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: const BorderSide(color: Color(0xFFDC2626), width: 2),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    const primaryBlue = Color(0xFF3C83F6);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final p = AppPalette(isDark);

    return Scaffold(
      // ← CHANGED
      backgroundColor: p.scaffoldBg,
      appBar: AppBar(
        // ← CHANGED
        backgroundColor: p.appBarBg,
        elevation: 0,
        surfaceTintColor: p.appBarBg,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: primaryBlue),
          onPressed: () => Navigator.maybePop(context),
        ),
        title: Text(
          'Pharmacy Details',
          style: TextStyle(
            color: p.textPrimary,
            fontWeight: FontWeight.bold,
            fontSize: 18,
          ),
        ),
      ),
      body: _isCheckingAccess || _isLoading
          ? const Center(child: CircularProgressIndicator())
          : !_isAdmin
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      'Only administrators can edit pharmacy details.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: p.textSecondary, fontSize: 15),
                    ),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.all(20),
                  children: [
                    Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        // ← CHANGED
                        color: p.cardBg,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: p.cardBorder),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'General Information',
                            style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                                color: primaryBlue),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            "Maintain your pharmacy's public-facing records and operational details.",
                            style: TextStyle(color: p.textSecondary, fontSize: 13),
                          ),
                          const SizedBox(height: 20),
                          _field('Pharmacy Name', Icons.storefront_outlined,
                              _nameController, p,
                              errorText: _nameError),
                          const SizedBox(height: 16),
                          _field('Business Address', Icons.location_on_outlined,
                              _addressController, p,
                              errorText: _addressError),
                          const SizedBox(height: 16),
                          _field('Contact Number', Icons.phone_outlined,
                              _phoneController, p,
                              keyboardType: TextInputType.phone),
                          const SizedBox(height: 16),
                          _field('Email Address', Icons.mail_outline,
                              _emailController, p,
                              keyboardType: TextInputType.emailAddress),
                          const SizedBox(height: 16),
                          Row(
                            children: [
                              const Icon(Icons.category_outlined,
                                  size: 16, color: primaryBlue),
                              const SizedBox(width: 6),
                              Text(
                                'Pharmacy Type',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: p.textPrimary,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            decoration: BoxDecoration(
                              // ← CHANGED
                              color: p.searchBg,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: p.cardBorder),
                            ),
                            child: DropdownButtonHideUnderline(
                              child: DropdownButton<String>(
                                value: _selectedType,
                                isExpanded: true,
                                dropdownColor: p.cardBg,
                                borderRadius: BorderRadius.circular(10),
                                style: _fieldStyle(p),
                                items: _types
                                    .map((t) => DropdownMenuItem(
                                          value: t,
                                          child: Text(
                                            t,
                                            style: _fieldStyle(p),
                                          ),
                                        ))
                                    .toList(),
                                onChanged: (v) {
                                  if (v != null) setState(() => _selectedType = v);
                                },
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 24),
                    SizedBox(
                      width: double.infinity,
                      height: 54,
                      child: ElevatedButton.icon(
                        onPressed: _isSaving ? null : _save,
                        icon: _isSaving
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(Icons.arrow_forward),
                        label: Text(_isSaving ? 'Saving...' : 'Save Changes',
                            style: const TextStyle(
                                fontSize: 15, fontWeight: FontWeight.w700)),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: primaryBlue,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
    );
  }
}