import 'dart:html' as html;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';

import '../../../providers/auth_provider.dart';
import '../../theme/app_theme.dart';

/// Screen shown when a tenant clicks their invitation link.
///
/// Route: /_admin/invite/:token
///
/// Flow:
/// 1. Shows loading state while validating token
/// 2. On success: stores JWT, redirects to /set-password
/// 3. On error: shows error message with option to contact admin
class InviteScreen extends ConsumerStatefulWidget {
  final String token;

  const InviteScreen({super.key, required this.token});

  @override
  ConsumerState<InviteScreen> createState() => _InviteScreenState();
}

class _InviteScreenState extends ConsumerState<InviteScreen> {
  bool _isLoading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _validateToken();
  }

  Future<void> _validateToken() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      final apiClient = ref.read(apiClientProvider);
      final result = await apiClient.post('/api/auth/invite/validate', {
        'token': widget.token,
      });

      if (result['success'] == true && result['token'] != null) {
        // Store the JWT token
        final jwt = result['token'] as String;
        html.window.localStorage['fh_admin_token'] = jwt;
        apiClient.setToken(jwt);

        // Update auth state
        final mustSetPassword = result['must_set_password'] as bool? ?? true;
        final tenantId = result['tenant_id'] as String?;

        if (mounted) {
          if (mustSetPassword) {
            // Redirect to set password screen with tenant context
            context.go('/set-password${tenantId != null ? '?tenant=$tenantId' : ''}');
          } else {
            // Password already set (shouldn't happen in normal flow)
            // Refresh auth state and redirect to dashboard
            await ref.read(authProvider.notifier).refreshSession();
            if (mounted) {
              context.go('/');
            }
          }
        }
      } else {
        setState(() {
          _error = result['message'] as String? ?? 'Invalid invitation link';
          _isLoading = false;
        });
      }
    } catch (e) {
      setState(() {
        _error = _parseError(e.toString());
        _isLoading = false;
      });
    }
  }

  String _parseError(String error) {
    // Extract message from ApiException
    if (error.contains('invalid_token')) {
      return 'This invitation link is invalid or has expired. Please contact your administrator to request a new invitation.';
    }
    if (error.contains('ApiException')) {
      final match = RegExp(r'ApiException\(\d+\): (.+)').firstMatch(error);
      if (match != null) {
        return match.group(1) ?? error;
      }
    }
    return error;
  }

  @override
  Widget build(BuildContext context) {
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
                const SizedBox(height: 48),

                // Content card
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: Column(
                      children: [
                        if (_isLoading) ...[
                          const SizedBox(
                            width: 48,
                            height: 48,
                            child: CircularProgressIndicator(strokeWidth: 3),
                          ),
                          const SizedBox(height: 24),
                          Text(
                            'Verifying your invitation...',
                            style: Theme.of(context).textTheme.titleMedium,
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Please wait while we set up your account.',
                            style: TextStyle(
                              color: isDark
                                  ? AppTheme.darkTextSecondary
                                  : AppTheme.lightTextSecondary,
                            ),
                            textAlign: TextAlign.center,
                          ),
                        ] else if (_error != null) ...[
                          Container(
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: AppTheme.error.withAlpha(25),
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              Icons.error_outline,
                              color: AppTheme.error,
                              size: 48,
                            ),
                          ),
                          const SizedBox(height: 24),
                          Text(
                            'Invitation Error',
                            style: Theme.of(context)
                                .textTheme
                                .titleLarge
                                ?.copyWith(fontWeight: FontWeight.bold),
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 16),
                          Text(
                            _error!,
                            style: TextStyle(
                              color: isDark
                                  ? AppTheme.darkTextSecondary
                                  : AppTheme.lightTextSecondary,
                            ),
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 24),
                          OutlinedButton.icon(
                            onPressed: () => context.go('/login'),
                            icon: const Icon(Icons.login),
                            label: const Text('Go to Login'),
                          ),
                        ],
                      ],
                    ),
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
