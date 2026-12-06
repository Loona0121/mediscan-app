import 'package:flutter/material.dart';
import '../services/password_service.dart';
import '../services/session_service.dart';
import '../widgets/web_shell.dart';
import '../widgets/top_banner.dart';
import '../utils/app_palette.dart';   // ← ADDED

class ChangePasswordScreen extends StatefulWidget {
  const ChangePasswordScreen({super.key});

  @override
  State<ChangePasswordScreen> createState() => _ChangePasswordScreenState();
}

class _ChangePasswordScreenState extends State<ChangePasswordScreen> {
  final _currentController = TextEditingController();
  final _newController = TextEditingController();
  final _confirmController = TextEditingController();

  bool _obscureCurrent = true;
  bool _obscureNew = true;
  bool _obscureConfirm = true;
  bool _isSaving = false;

  @override
  void dispose() {
    _currentController.dispose();
    _newController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  // Set once the user taps "Update Password", so empty fields can show
  // "required" messages. Everything else validates live while typing.
  bool _submitted = false;

  // Server-side error for the current-password field (wrong password).
  String? _currentError;

  String? get _currentFieldError {
    if (_currentError != null) return _currentError;
    if (_submitted && _currentController.text.trim().isEmpty) {
      return 'Please enter your current password.';
    }
    return null;
  }

  String? get _newFieldError {
    final value = _newController.text.trim();
    if (value.isEmpty) {
      return _submitted ? 'Please enter a new password.' : null;
    }
    if (value.length < 8) {
      return 'The password must be at least 8 characters long.';
    }
    final hasLetter = RegExp(r'[A-Za-z]').hasMatch(value);
    final hasNumber = RegExp(r'[0-9]').hasMatch(value);
    if (!hasLetter || !hasNumber) {
      return 'The password must include letters and numbers.';
    }
    if (value == _currentController.text.trim()) {
      return 'New password must be different from the current one.';
    }
    return null;
  }

  String? get _confirmFieldError {
    final value = _confirmController.text.trim();
    if (value.isEmpty) {
      return _submitted ? 'Please confirm your new password.' : null;
    }
    if (value != _newController.text.trim()) {
      return 'Passwords do not match.';
    }
    return null;
  }

  bool get _hasFieldErrors =>
      _currentFieldError != null ||
      _newFieldError != null ||
      _confirmFieldError != null;

  Future<void> _updatePassword() async {
    final current = _currentController.text.trim();
    final newPass = _newController.text.trim();

    // Show every field's inline error at once, then stop if any exist.
    setState(() => _submitted = true);
    if (_hasFieldErrors) return;

    setState(() => _isSaving = true);

    try {
      final username = await SessionService.username;
      final isAdmin = await SessionService.isAdmin;
      print('🔍 ChangePassword - Username: $username');
      print('🔍 ChangePassword - IsAdmin: $isAdmin');
      print('🔍 ChangePassword - Current password length: ${current.length}');

      print('🔍 Verifying current password...');
      final isValid = await PasswordService.verifyCurrentPassword(current);
      print('🔍 Password verification result: $isValid');

      if (!isValid) {
        if (!mounted) return;
        setState(() {
          _currentError = 'Current password is incorrect.';
          _isSaving = false;
        });
        return;
      }

      print('🔍 Updating password...');
      await PasswordService.setPassword(newPass);
      print('✅ Password updated successfully!');

      if (!mounted) return;

      // Same top banner used for "Profile updated successfully!".
      TopBanner.show(
        context,
        message: 'Password updated successfully!',
        width: 320,
        alignment: Alignment.topCenter,
      );

      _currentController.clear();
      _newController.clear();
      _confirmController.clear();

      Navigator.pop(context, true);
    } catch (e) {
      print('❌ Error in _updatePassword: $e');
      if (!mounted) return;
      setState(() => _isSaving = false);
      _showError('Failed to update password: ${e.toString()}');
    }
  }

  // Unexpected / network failures only. Field problems are shown inline.
  void _showError(String message) {
    TopBanner.show(
      context,
      message: message,
      backgroundColor: Colors.red,
      icon: Icons.error_outline,
      duration: const Duration(seconds: 4),
      width: 320,
      alignment: Alignment.topCenter,
    );
  }

  // ← CHANGED: takes `p` and uses theme-aware colors.
  Widget _passwordField({
    required String label,
    required String hint,
    required TextEditingController controller,
    required bool obscure,
    required VoidCallback onToggle,
    required AppPalette p,
    String? errorText,
    VoidCallback? onChanged,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: p.textPrimary,
          ),
        ),
        const SizedBox(height: 6),
        TextField(
          controller: controller,
          obscureText: obscure,
          enabled: !_isSaving,
          onChanged: (_) {
            onChanged?.call();
            // Rebuild so every field's live error updates (e.g. the
            // confirm field when "new password" changes).
            setState(() {});
          },
          style: TextStyle(color: p.textPrimary),
          decoration: InputDecoration(
            hintText: hint,
            errorText: errorText,
            errorMaxLines: 2,
            errorStyle: const TextStyle(
              color: Color(0xFFDC2626),
              fontSize: 12.5,
              height: 1.3,
            ),
            hintStyle: TextStyle(color: p.textSecondary, fontSize: 14),
            filled: true,
            fillColor: p.searchBg,
            suffixIcon: IconButton(
              icon: Icon(
                obscure ? Icons.visibility_off : Icons.visibility,
                color: p.textSecondary,
                size: 20,
              ),
              onPressed: onToggle,
            ),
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
    final isWeb = MediaQuery.of(context).size.width >= 900;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final p = AppPalette(isDark);

    if (isWeb) {
      return WebShell(
        activeRoute: 'settings',
        activeSubRoute: 'security',
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Security',
                style: TextStyle(
                  fontSize: 26,
                  fontWeight: FontWeight.bold,
                  color: p.textPrimary,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Manage your account password and login security.',
                style: TextStyle(color: p.textSecondary),
              ),
              const SizedBox(height: 24),
              _buildContent(context, primaryBlue, p),
            ],
          ),
        ),
      );
    }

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
          'Security',
          style: TextStyle(
            color: p.textPrimary,
            fontWeight: FontWeight.bold,
            fontSize: 18,
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: _buildContent(context, primaryBlue, p),
            ),
          ),
        ],
      ),
    );
  }

  // ← CHANGED: takes `p` so every card/box is theme-aware.
  Widget _buildContent(BuildContext context, Color primaryBlue, AppPalette p) {
    final isDark = p.isDark;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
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
              Text(
                'Change Password',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: p.textPrimary,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Manage your account security by updating your password regularly.',
                style: TextStyle(color: p.textSecondary, fontSize: 13),
              ),
              const SizedBox(height: 20),
              _passwordField(
                label: 'Current Password',
                hint: 'Enter current password',
                controller: _currentController,
                obscure: _obscureCurrent,
                onToggle: () =>
                    setState(() => _obscureCurrent = !_obscureCurrent),
                p: p,
                errorText: _currentFieldError,
                onChanged: () => _currentError = null,
              ),
              const SizedBox(height: 16),
              _passwordField(
                label: 'New Password',
                hint: 'Create new password',
                controller: _newController,
                obscure: _obscureNew,
                onToggle: () => setState(() => _obscureNew = !_obscureNew),
                p: p,
                errorText: _newFieldError,
              ),
              const SizedBox(height: 16),
              _passwordField(
                label: 'Confirm New Password',
                hint: 'Confirm new password',
                controller: _confirmController,
                obscure: _obscureConfirm,
                onToggle: () =>
                    setState(() => _obscureConfirm = !_obscureConfirm),
                p: p,
                errorText: _confirmFieldError,
              ),
              const SizedBox(height: 24),
              SizedBox(
                width: double.infinity,
                height: 52,
                child: ElevatedButton(
                  onPressed: _isSaving ? null : _updatePassword,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: primaryBlue,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: _isSaving
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Text(
                          'Update Password',
                          style: TextStyle(
                              fontSize: 15, fontWeight: FontWeight.w700),
                        ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            // ← CHANGED: tinted primary instead of hard-coded light blue
            color: primaryBlue.withValues(alpha: isDark ? 0.15 : 0.08),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.info_outline, color: primaryBlue, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Strong passwords contain at least 8 characters, including letters, numbers, and symbols. Avoid using information like birthdays or common words.',
                  style: TextStyle(
                      color: p.textSecondary, fontSize: 12.5, height: 1.4),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}