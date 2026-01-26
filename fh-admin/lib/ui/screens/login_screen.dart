import 'dart:html' as html;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';

import '../../providers/auth_provider.dart';
import '../theme/app_theme.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _tenantIdController = TextEditingController();
  final _usernameController = TextEditingController();
  final _passwordController = TextEditingController();
  final _emailController = TextEditingController();
  bool _isSuperAdmin = false;
  bool _isTeamMember = false;
  bool _obscurePassword = true;

  @override
  void dispose() {
    _tenantIdController.dispose();
    _usernameController.dispose();
    _passwordController.dispose();
    _emailController.dispose();
    super.dispose();
  }

  Future<void> _handleLogin() async {
    if (!_formKey.currentState!.validate()) return;

    final authNotifier = ref.read(authProvider.notifier);
    bool success;

    if (_isSuperAdmin) {
      success = await authNotifier.loginAsSuperAdminWithYaimbo(
        _emailController.text,
        _passwordController.text,
      );
    } else if (_isTeamMember) {
      success = await authNotifier.loginAsUser(
        _tenantIdController.text,
        _usernameController.text,
        _passwordController.text,
      );
    } else {
      success = await authNotifier.loginAsTenant(
        _tenantIdController.text,
        _passwordController.text,
      );
    }

    if (success && mounted) {
      context.go('/');
    }
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Logo/Title
                SvgPicture.asset(
                  'assets/yaimbo-logo.svg',
                  width: 80,
                  height: 80,
                ),
                const SizedBox(height: 16),
                Text(
                  'Yaimbo',
                  style: Theme.of(context).textTheme.displaySmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                Text(
                  'Admin Dashboard',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        color: isDark
                            ? AppTheme.darkTextSecondary
                            : AppTheme.lightTextSecondary,
                      ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 48),

                // Login form
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Form(
                      key: _formKey,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // Login mode toggle
                          Row(
                            children: [
                              Expanded(
                                child: Semantics(
                                  identifier: 'login-tenant-tab',
                                  child: _LoginModeButton(
                                    icon: Icons.business,
                                    label: 'Tenant Login',
                                    isSelected: !_isSuperAdmin,
                                    onTap: () {
                                      setState(() => _isSuperAdmin = false);
                                      ref.read(authProvider.notifier).clearError();
                                    },
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Semantics(
                                  identifier: 'login-super-admin-tab',
                                  child: _LoginModeButton(
                                    icon: Icons.admin_panel_settings,
                                    label: 'Super Admin',
                                    isSelected: _isSuperAdmin,
                                    onTap: () {
                                      setState(() => _isSuperAdmin = true);
                                      ref.read(authProvider.notifier).clearError();
                                    },
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 24),

                          // Super Admin: Email field
                          if (_isSuperAdmin) ...[
                            Semantics(
                              identifier: 'login-email-input',
                              child: TextFormField(
                                controller: _emailController,
                                decoration: const InputDecoration(
                                  labelText: 'Email',
                                  hintText: 'Enter your Yaimbo account email',
                                  prefixIcon: Icon(Icons.email),
                                ),
                                keyboardType: TextInputType.emailAddress,
                                validator: (value) {
                                  if (_isSuperAdmin && (value == null || value.isEmpty)) {
                                    return 'Please enter your email';
                                  }
                                  final emailRegex = RegExp(r'^[\w-\.]+@([\w-]+\.)+[\w-]{2,4}$');
                                  if (_isSuperAdmin && !emailRegex.hasMatch(value ?? '')) {
                                    return 'Please enter a valid email';
                                  }
                                  return null;
                                },
                                textInputAction: TextInputAction.next,
                              ),
                            ),
                            const SizedBox(height: 16),
                          ],

                          // Tenant ID field (hidden for super admin)
                          if (!_isSuperAdmin) ...[
                            Semantics(
                              identifier: 'login-tenant-id-input',
                              child: TextFormField(
                                controller: _tenantIdController,
                                decoration: const InputDecoration(
                                  labelText: 'Tenant ID',
                                  hintText: 'Enter your tenant ID',
                                  prefixIcon: Icon(Icons.business),
                                ),
                                validator: (value) {
                                  if (value == null || value.isEmpty) {
                                    return 'Please enter your tenant ID';
                                  }
                                  return null;
                                },
                                textInputAction: TextInputAction.next,
                              ),
                            ),
                            const SizedBox(height: 16),

                            // Team member toggle
                            Semantics(
                              identifier: 'login-team-member-checkbox',
                              child: InkWell(
                                onTap: () {
                                  setState(() => _isTeamMember = !_isTeamMember);
                                  ref.read(authProvider.notifier).clearError();
                                },
                                borderRadius: BorderRadius.circular(8),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 8),
                                  child: Row(
                                    children: [
                                      SizedBox(
                                        width: 24,
                                        height: 24,
                                        child: Checkbox(
                                          value: _isTeamMember,
                                          onChanged: (value) {
                                            setState(() => _isTeamMember = value ?? false);
                                            ref.read(authProvider.notifier).clearError();
                                          },
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        'Login as team member',
                                        style: Theme.of(context).textTheme.bodyMedium,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),

                            // Username field (shown for team members)
                            if (_isTeamMember) ...[
                              const SizedBox(height: 8),
                              Semantics(
                                identifier: 'login-username-input',
                                child: TextFormField(
                                  controller: _usernameController,
                                  decoration: const InputDecoration(
                                    labelText: 'Username',
                                    hintText: 'Enter your username',
                                    prefixIcon: Icon(Icons.person),
                                  ),
                                  validator: (value) {
                                    if (_isTeamMember && (value == null || value.isEmpty)) {
                                      return 'Please enter your username';
                                    }
                                    return null;
                                  },
                                  textInputAction: TextInputAction.next,
                                ),
                              ),
                            ],
                            const SizedBox(height: 16),
                          ],

                          // Password field
                          Semantics(
                            identifier: 'login-password-input',
                            child: TextFormField(
                              controller: _passwordController,
                              decoration: InputDecoration(
                                labelText: 'Password',
                                hintText: _isSuperAdmin
                                    ? 'Enter your Yaimbo account password'
                                    : 'Enter your password',
                                prefixIcon: const Icon(Icons.lock),
                                suffixIcon: IconButton(
                                  icon: Icon(
                                    _obscurePassword
                                        ? Icons.visibility_off
                                        : Icons.visibility,
                                  ),
                                  onPressed: () {
                                    setState(() {
                                      _obscurePassword = !_obscurePassword;
                                    });
                                  },
                                ),
                              ),
                              obscureText: _obscurePassword,
                              validator: (value) {
                                if (value == null || value.isEmpty) {
                                  return 'Please enter your password';
                                }
                                return null;
                              },
                              onFieldSubmitted: (_) => _handleLogin(),
                            ),
                          ),

                          // Super Admin: Forgot password and create account links
                          if (_isSuperAdmin) ...[
                            const SizedBox(height: 8),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                TextButton(
                                  onPressed: () {
                                    html.window.open(
                                      'https://portal.yaimbo.example.com/forgot-password',
                                      '_blank',
                                    );
                                  },
                                  child: const Text('Forgot Password?'),
                                ),
                                TextButton(
                                  onPressed: () {
                                    html.window.open(
                                      'https://portal.yaimbo.example.com/register',
                                      '_blank',
                                    );
                                  },
                                  child: const Text('Create Account'),
                                ),
                              ],
                            ),
                          ],
                          const SizedBox(height: 24),

                          // Error message
                          if (authState.error != null) ...[
                            Semantics(
                              identifier: 'login-error-message',
                              child: Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: AppTheme.error.withAlpha(25),
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color: AppTheme.error.withAlpha(50),
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    const Icon(
                                      Icons.error_outline,
                                      color: AppTheme.error,
                                      size: 20,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        authState.error!.replaceAll('ApiException(401): ', ''),
                                        style: const TextStyle(color: AppTheme.error),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(height: 16),
                          ],

                          // Login button
                          Semantics(
                            identifier: 'login-submit-button',
                            child: ElevatedButton(
                              onPressed: authState.isLoading ? null : _handleLogin,
                              child: authState.isLoading
                                  ? const SizedBox(
                                      height: 20,
                                      width: 20,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : const Text('Sign In'),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),

                const SizedBox(height: 24),

                // Help text
                Text(
                  _isSuperAdmin
                      ? 'Use the super admin password to access all tenants'
                      : _isTeamMember
                          ? 'Team members can view settings and manage IP blocks'
                          : 'Enter your tenant credentials to manage your routes and domains',
                  style: Theme.of(context).textTheme.bodySmall,
                  textAlign: TextAlign.center,
                ),

                const SizedBox(height: 24),

                // Bookmark reminder
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: AppTheme.info.withAlpha(25),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: AppTheme.info.withAlpha(50)),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.bookmark, color: AppTheme.info, size: 20),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          Theme.of(context).platform == TargetPlatform.macOS
                              ? 'Press ⌘+D to bookmark this admin URL'
                              : 'Press Ctrl+D to bookmark this admin URL',
                          style: TextStyle(
                            fontSize: 13,
                            color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _LoginModeButton extends StatefulWidget {
  final IconData icon;
  final String label;
  final bool isSelected;
  final VoidCallback onTap;

  const _LoginModeButton({
    required this.icon,
    required this.label,
    required this.isSelected,
    required this.onTap,
  });

  @override
  State<_LoginModeButton> createState() => _LoginModeButtonState();
}

class _LoginModeButtonState extends State<_LoginModeButton> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    // Make unselected buttons look clearly clickable
    final Color bgColor;
    final Color iconColor;
    final Color textColor;
    final Color borderColor;

    if (widget.isSelected) {
      bgColor = AppTheme.primary.withAlpha(30);
      iconColor = AppTheme.primary;
      textColor = AppTheme.primary;
      borderColor = AppTheme.primary;
    } else if (_isHovered) {
      bgColor = AppTheme.primary.withAlpha(15);
      iconColor = AppTheme.primary.withAlpha(200);
      textColor = isDark ? AppTheme.darkText : AppTheme.lightText;
      borderColor = AppTheme.primary.withAlpha(150);
    } else {
      // Unselected - make it look clearly interactive, not disabled
      bgColor = isDark ? AppTheme.darkCard : Colors.grey.shade100;
      iconColor = isDark ? AppTheme.darkText : AppTheme.lightText;
      textColor = isDark ? AppTheme.darkText : AppTheme.lightText;
      borderColor = isDark ? AppTheme.darkBorder : AppTheme.lightBorder;
    }

    return Material(
      color: bgColor,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        onTap: widget.onTap,
        onHover: (hovering) => setState(() => _isHovered = hovering),
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: borderColor,
              width: widget.isSelected ? 2 : 1,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                widget.icon,
                color: iconColor,
                size: 28,
              ),
              const SizedBox(height: 6),
              Text(
                widget.label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: widget.isSelected ? FontWeight.w600 : FontWeight.w500,
                  color: textColor,
                ),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
