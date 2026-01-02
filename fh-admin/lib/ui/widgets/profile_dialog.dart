import 'package:flutter/material.dart';

import '../../services/api_client.dart';
import '../theme/app_theme.dart';

/// Shows the profile dialog for editing email and password
Future<bool?> showProfileDialog({
  required BuildContext context,
  required ApiClient apiClient,
  required bool isSuperAdmin,
  String? tenantId,
  String? currentEmail,
}) {
  return showDialog<bool>(
    context: context,
    builder: (context) => ProfileDialog(
      apiClient: apiClient,
      isSuperAdmin: isSuperAdmin,
      tenantId: tenantId,
      currentEmail: currentEmail,
    ),
  );
}

class ProfileDialog extends StatefulWidget {
  final ApiClient apiClient;
  final bool isSuperAdmin;
  final String? tenantId;
  final String? currentEmail;

  const ProfileDialog({
    super.key,
    required this.apiClient,
    required this.isSuperAdmin,
    this.tenantId,
    this.currentEmail,
  });

  @override
  State<ProfileDialog> createState() => _ProfileDialogState();
}

class _ProfileDialogState extends State<ProfileDialog> {
  final _formKey = GlobalKey<FormState>();

  // Email
  late final TextEditingController _emailController;

  // Password
  final _currentPasswordController = TextEditingController();
  final _newPasswordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();
  bool _obscureCurrentPassword = true;
  bool _obscureNewPassword = true;
  bool _obscureConfirmPassword = true;

  bool _isLoading = false;
  String? _error;
  String? _success;

  // Track what changed
  bool _emailChanged = false;
  bool _passwordChanged = false;

  @override
  void initState() {
    super.initState();
    _emailController = TextEditingController(text: widget.currentEmail ?? '');
  }

  @override
  void dispose() {
    _emailController.dispose();
    _currentPasswordController.dispose();
    _newPasswordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  Future<void> _saveChanges() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() {
      _isLoading = true;
      _error = null;
      _success = null;
    });

    try {
      bool anySuccess = false;

      // Update email if changed
      final newEmail = _emailController.text.trim();
      final emailDiffers = newEmail != (widget.currentEmail ?? '');

      if (emailDiffers) {
        if (widget.isSuperAdmin) {
          await widget.apiClient.updateAdminProfile(email: newEmail.isEmpty ? null : newEmail);
        } else if (widget.tenantId != null) {
          await widget.apiClient.updateTenantProfile(widget.tenantId!, email: newEmail.isEmpty ? null : newEmail);
        }
        _emailChanged = true;
        anySuccess = true;
      }

      // Update password if provided
      final currentPwd = _currentPasswordController.text;
      final newPwd = _newPasswordController.text;

      if (currentPwd.isNotEmpty && newPwd.isNotEmpty) {
        if (widget.isSuperAdmin) {
          await widget.apiClient.updateAdminPassword(currentPwd, newPwd);
        } else if (widget.tenantId != null) {
          await widget.apiClient.changeTenantPassword(widget.tenantId!, currentPwd, newPwd);
        }
        _passwordChanged = true;
        anySuccess = true;

        // Clear password fields on success
        _currentPasswordController.clear();
        _newPasswordController.clear();
        _confirmPasswordController.clear();
      }

      if (anySuccess) {
        setState(() {
          _success = _getSuccessMessage();
          _isLoading = false;
        });

        // Close dialog after brief delay
        await Future.delayed(const Duration(milliseconds: 1500));
        if (mounted) {
          Navigator.of(context).pop(true);
        }
      } else {
        setState(() {
          _error = 'No changes to save';
          _isLoading = false;
        });
      }
    } on ApiException catch (e) {
      setState(() {
        _error = e.message;
        _isLoading = false;
      });
    } catch (e) {
      setState(() {
        _error = 'An error occurred: $e';
        _isLoading = false;
      });
    }
  }

  String _getSuccessMessage() {
    if (_emailChanged && _passwordChanged) {
      return 'Email and password updated successfully';
    } else if (_emailChanged) {
      return 'Email updated successfully';
    } else if (_passwordChanged) {
      return 'Password updated successfully';
    }
    return 'Profile updated successfully';
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return AlertDialog(
      title: Row(
        children: [
          Icon(
            Icons.person,
            color: isDark ? AppTheme.darkText : AppTheme.lightText,
          ),
          const SizedBox(width: 12),
          Text(widget.isSuperAdmin ? 'Admin Profile' : 'Account Settings'),
        ],
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400, maxHeight: 500),
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Error message
                if (_error != null) ...[
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppTheme.error.withAlpha(25),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: AppTheme.error.withAlpha(50)),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.error_outline, color: AppTheme.error, size: 20),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _error!,
                            style: const TextStyle(color: AppTheme.error),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                ],

                // Success message
                if (_success != null) ...[
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppTheme.success.withAlpha(25),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: AppTheme.success.withAlpha(50)),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.check_circle, color: AppTheme.success, size: 20),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _success!,
                            style: const TextStyle(color: AppTheme.success),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                ],

                // Email section
                Text(
                  'Email Address',
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: isDark ? AppTheme.darkText : AppTheme.lightText,
                  ),
                ),
                const SizedBox(height: 8),
                TextFormField(
                  controller: _emailController,
                  decoration: const InputDecoration(
                    hintText: 'Enter email address',
                    prefixIcon: Icon(Icons.email),
                  ),
                  keyboardType: TextInputType.emailAddress,
                  validator: (value) {
                    if (value != null && value.isNotEmpty) {
                      final emailRegex = RegExp(r'^[\w-\.]+@([\w-]+\.)+[\w-]{2,4}$');
                      if (!emailRegex.hasMatch(value)) {
                        return 'Please enter a valid email address';
                      }
                    }
                    return null;
                  },
                ),

                const SizedBox(height: 24),

                // Password section
                Row(
                  children: [
                    Expanded(child: Divider(color: isDark ? AppTheme.darkBorder : AppTheme.lightBorder)),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Text(
                        'Change Password',
                        style: TextStyle(
                          color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                          fontSize: 12,
                        ),
                      ),
                    ),
                    Expanded(child: Divider(color: isDark ? AppTheme.darkBorder : AppTheme.lightBorder)),
                  ],
                ),
                const SizedBox(height: 16),

                // Current password
                TextFormField(
                  controller: _currentPasswordController,
                  decoration: InputDecoration(
                    labelText: 'Current Password',
                    prefixIcon: const Icon(Icons.lock),
                    suffixIcon: IconButton(
                      icon: Icon(_obscureCurrentPassword ? Icons.visibility_off : Icons.visibility),
                      onPressed: () => setState(() => _obscureCurrentPassword = !_obscureCurrentPassword),
                    ),
                  ),
                  obscureText: _obscureCurrentPassword,
                  validator: (value) {
                    // Only validate if new password is provided
                    if (_newPasswordController.text.isNotEmpty && (value == null || value.isEmpty)) {
                      return 'Current password is required to change password';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 12),

                // New password
                TextFormField(
                  controller: _newPasswordController,
                  decoration: InputDecoration(
                    labelText: 'New Password',
                    hintText: 'Minimum 12 characters',
                    prefixIcon: const Icon(Icons.lock_outline),
                    suffixIcon: IconButton(
                      icon: Icon(_obscureNewPassword ? Icons.visibility_off : Icons.visibility),
                      onPressed: () => setState(() => _obscureNewPassword = !_obscureNewPassword),
                    ),
                  ),
                  obscureText: _obscureNewPassword,
                  validator: (value) {
                    if (value != null && value.isNotEmpty && value.length < 12) {
                      return 'Password must be at least 12 characters';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 12),

                // Confirm password
                TextFormField(
                  controller: _confirmPasswordController,
                  decoration: InputDecoration(
                    labelText: 'Confirm New Password',
                    prefixIcon: const Icon(Icons.lock_outline),
                    suffixIcon: IconButton(
                      icon: Icon(_obscureConfirmPassword ? Icons.visibility_off : Icons.visibility),
                      onPressed: () => setState(() => _obscureConfirmPassword = !_obscureConfirmPassword),
                    ),
                  ),
                  obscureText: _obscureConfirmPassword,
                  validator: (value) {
                    if (_newPasswordController.text.isNotEmpty && value != _newPasswordController.text) {
                      return 'Passwords do not match';
                    }
                    return null;
                  },
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isLoading ? null : () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _isLoading ? null : _saveChanges,
          child: _isLoading
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Save Changes'),
        ),
      ],
    );
  }
}
