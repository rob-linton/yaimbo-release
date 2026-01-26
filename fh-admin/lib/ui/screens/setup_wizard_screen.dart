import 'dart:async';
import 'dart:html' as html;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:intl/intl.dart';

import '../../providers/auth_provider.dart';
import '../../providers/setup_provider.dart';
import '../theme/app_theme.dart';

/// Multi-step setup wizard for first-time configuration
class SetupWizardScreen extends ConsumerStatefulWidget {
  final VoidCallback onSetupComplete;

  const SetupWizardScreen({super.key, required this.onSetupComplete});

  @override
  ConsumerState<SetupWizardScreen> createState() => _SetupWizardScreenState();
}

class _SetupWizardScreenState extends ConsumerState<SetupWizardScreen> {
  int _currentStep = 0;
  final _formKey = GlobalKey<FormState>();

  // Step 0: Account Link (yaimbo-web auth)
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _obscurePassword = true;
  bool _isLoginMode = false; // true = login, false = register
  Timer? _verificationTimer;

  // Step 1: TLS Configuration
  bool _configureTls = false;
  String _tlsDomain = '';
  bool _tlsStaging = true;
  bool _dnsVerified = false;
  String? _serverIp;
  bool _loadingServerIp = false;

  // DNS check state
  bool _checkingDns = false;
  String? _dnsError;

  // Certificate request state
  bool _requestingCert = false;
  bool _certificateIssued = false;
  String? _certError;
  String? _certSuccess;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _fetchServerIp();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Check if account already linked - skip to TLS step
    final setupStatus = ref.read(setupProvider);
    if (setupStatus.accountLinked && _currentStep == 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _currentStep = 1);
      });
    }
    // Start verification polling if needed
    if (setupStatus.verificationRequired && _verificationTimer == null) {
      _startVerificationPolling();
    }
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _verificationTimer?.cancel();
    super.dispose();
  }

  Future<void> _fetchServerIp() async {
    if (_loadingServerIp || !mounted) return;
    setState(() => _loadingServerIp = true);
    try {
      final api = ref.read(apiClientProvider);
      final response = await api.getSetupServerIp();
      if (mounted) {
        setState(() {
          _serverIp = response['server_ip'] as String?;
          _loadingServerIp = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _loadingServerIp = false);
      }
    }
  }

  void _startVerificationPolling() {
    _verificationTimer?.cancel();
    _verificationTimer = Timer.periodic(const Duration(seconds: 3), (_) async {
      final setupNotifier = ref.read(setupProvider.notifier);
      // checkVerification() now auto-logs in with stored credentials if verified
      final success = await setupNotifier.checkVerification();
      if (success && mounted) {
        _verificationTimer?.cancel();
        // Check if auto-login succeeded (accountLinked will be true)
        final setupStatus = ref.read(setupProvider);
        if (setupStatus.accountLinked) {
          // Auto-login succeeded, try to activate license before advancing
          await _tryActivateLicense();
          if (mounted) setState(() => _currentStep = 1);
        }
        // If accountLinked is false, verification succeeded but login failed
        // The provider will have set an error, user can retry manually
      }
    });
  }

  Future<void> _handleYaimboAuth() async {
    if (!_formKey.currentState!.validate()) return;

    final setupNotifier = ref.read(setupProvider.notifier);

    if (_isLoginMode) {
      // Login
      final success = await setupNotifier.yaimboLogin(
        _emailController.text,
        _passwordController.text,
      );

      if (success && mounted) {
        // Try to activate license before moving to next step
        await _tryActivateLicense();
        if (mounted) setState(() => _currentStep = 1);
      } else {
        // Check if verification is required (login failed due to unverified email)
        final setupStatus = ref.read(setupProvider);
        if (setupStatus.verificationRequired) {
          // Password is stored in provider's pendingPassword field
          _startVerificationPolling();
        }
      }
    } else {
      // Register - password is stored in provider's pendingPassword field
      final success = await setupNotifier.yaimboRegister(
        _emailController.text,
        _passwordController.text,
      );

      if (success && mounted) {
        _startVerificationPolling();
      }
    }
  }

  Future<void> _checkDns() async {
    if (_tlsDomain.isEmpty) return;
    setState(() {
      _checkingDns = true;
      _dnsError = null;
    });
    try {
      final api = ref.read(apiClientProvider);
      final response = await api.checkSetupDns(_tlsDomain);
      if (mounted) {
        final isConfigured = response['dns_configured'] as bool? ?? false;
        final resolvedIps = (response['resolved_ips'] as List<dynamic>?)?.cast<String>() ?? [];
        setState(() {
          _checkingDns = false;
          _dnsVerified = isConfigured;
          _dnsError = null;
          if (!isConfigured) {
            if (resolvedIps.isEmpty) {
              _dnsError = 'No A record found for $_tlsDomain';
            } else {
              _dnsError = 'DNS resolves to ${resolvedIps.join(", ")} but should point to $_serverIp';
            }
          }
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _checkingDns = false;
          _dnsError = 'DNS check failed: $e';
        });
      }
    }
  }

  Future<void> _requestCertificate() async {
    final setupStatus = ref.read(setupProvider);
    if (_tlsDomain.isEmpty || setupStatus.accountEmail == null || !_dnsVerified) return;

    setState(() {
      _requestingCert = true;
      _certError = null;
      _certSuccess = null;
      _certificateIssued = false;
    });

    try {
      final api = ref.read(apiClientProvider);

      // First check if certificate is already active
      try {
        final existingStatus = await api.getSetupTlsStatus(_tlsDomain);
        final certStatus = existingStatus['status'] as String? ?? 'pending';

        if (certStatus == 'active') {
          setState(() {
            _requestingCert = false;
            _certificateIssued = true;
            _certSuccess = 'Certificate is active! You can continue.';
          });
          return;
        }
      } catch (e) {
        // Continue with request
      }

      // Request the certificate
      final response = await api.requestSetupTls(
        domain: _tlsDomain,
        email: setupStatus.accountEmail!,
        staging: _tlsStaging,
      );

      // Check if server reports cert is already active
      if (response['status'] == 'active') {
        setState(() {
          _requestingCert = false;
          _certificateIssued = true;
          _certSuccess = 'Certificate is active! You can continue.';
        });
        return;
      }

      if (!mounted) return;
      setState(() {
        _certSuccess = 'Certificate requested. Checking status...';
      });

      // Poll for certificate status
      const maxPollingSeconds = 120;
      const pollIntervalSeconds = 5;
      const maxIterations = maxPollingSeconds ~/ pollIntervalSeconds;
      String? lastError;

      for (int i = 0; i < maxIterations; i++) {
        await Future.delayed(const Duration(seconds: pollIntervalSeconds));
        if (!mounted) return;

        final elapsedSeconds = (i + 1) * pollIntervalSeconds;

        try {
          final status = await api.getSetupTlsStatus(_tlsDomain);
          final certStatus = status['status'] as String? ?? 'pending';
          lastError = status['error'] as String?;

          if (certStatus == 'active') {
            setState(() {
              _requestingCert = false;
              _certificateIssued = true;
              _certSuccess = 'Certificate issued successfully! You can continue.';
            });
            return;
          } else if (certStatus == 'error') {
            final error = lastError ?? 'Unknown error';
            setState(() {
              _requestingCert = false;
              _certError = 'Certificate request failed: $error';
            });
            return;
          }

          // Still pending, update progress message
          if (mounted) {
            setState(() {
              _certSuccess = 'Requesting certificate... ($elapsedSeconds seconds elapsed)';
            });
          }
        } catch (e) {
          // Continue polling on transient errors
        }
      }

      // Timeout
      if (mounted) {
        setState(() {
          _requestingCert = false;
          if (lastError != null) {
            _certError = 'Certificate request failed: $lastError';
          } else {
            _certError = 'Certificate request timed out after $maxPollingSeconds seconds.';
          }
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _requestingCert = false;
          _certError = 'Certificate request failed: $e';
        });
      }
    }
  }

  List<Step> _buildSteps(BuildContext context, SetupStatus setupStatus) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return [
      // Step 0: Account Link
      Step(
        title: const Text('Account'),
        subtitle: Text(setupStatus.accountLinked
            ? 'Connected to ${setupStatus.accountEmail}'
            : 'Link your Yaimbo account'),
        isActive: _currentStep >= 0,
        state: _currentStep > 0 ? StepState.complete : StepState.indexed,
        content: _buildAccountStep(context, isDark, setupStatus),
      ),

      // Step 1: TLS Configuration (Optional)
      Step(
        title: const Text('TLS Certificate'),
        subtitle: Text(_configureTls ? 'Configure HTTPS' : 'Optional'),
        isActive: _currentStep >= 1,
        state: _currentStep > 1
            ? StepState.complete
            : _currentStep == 1
                ? StepState.indexed
                : StepState.disabled,
        content: _buildTlsStep(context, isDark, setupStatus),
      ),

      // Step 2: Complete
      Step(
        title: const Text('Complete Setup'),
        subtitle: const Text('Review and finish'),
        isActive: _currentStep >= 2,
        state: _currentStep == 2 ? StepState.indexed : StepState.disabled,
        content: _buildCompleteStep(context, isDark, setupStatus),
      ),
    ];
  }

  Widget _buildAccountStep(BuildContext context, bool isDark, SetupStatus setupStatus) {
    // Show verification waiting UI if verification is required
    if (setupStatus.verificationRequired) {
      return _buildVerificationWaitingUI(isDark, setupStatus);
    }

    // Show account linked success if already connected
    if (setupStatus.accountLinked) {
      return _buildAccountLinkedUI(isDark, setupStatus);
    }

    // Show login/register form
    return _buildAuthForm(isDark, setupStatus);
  }

  Widget _buildVerificationWaitingUI(bool isDark, SetupStatus setupStatus) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Success icon
        Center(
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppTheme.info.withAlpha(25),
              shape: BoxShape.circle,
            ),
            child: Icon(Icons.email_outlined, color: AppTheme.info, size: 48),
          ),
        ),
        const SizedBox(height: 24),

        Text(
          'Check Your Email',
          style: Theme.of(context).textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.bold,
          ),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 8),

        Text(
          'We sent a verification link to:',
          style: TextStyle(
            color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
          ),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 8),

        Text(
          setupStatus.pendingVerificationEmail ?? _emailController.text,
          style: TextStyle(
            fontWeight: FontWeight.w600,
            color: isDark ? AppTheme.darkText : AppTheme.lightText,
          ),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 24),

        // Waiting indicator
        Center(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              const SizedBox(width: 12),
              Text(
                'Waiting for verification...',
                style: TextStyle(
                  color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),

        // Resend button
        Center(
          child: TextButton.icon(
            onPressed: setupStatus.isLoading
                ? null
                : () async {
                    final setupNotifier = ref.read(setupProvider.notifier);
                    await setupNotifier.resendVerification();
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Verification email sent')),
                      );
                    }
                  },
            icon: const Icon(Icons.refresh),
            label: const Text('Resend Email'),
          ),
        ),
        const SizedBox(height: 8),

        // Back button
        Center(
          child: TextButton(
            onPressed: () {
              _verificationTimer?.cancel();
              ref.read(setupProvider.notifier).clearVerification();
              // pendingPassword is cleared by clearVerification() in provider
            },
            child: const Text('Use a different email'),
          ),
        ),
      ],
    );
  }

  Widget _buildAccountLinkedUI(bool isDark, SetupStatus setupStatus) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Success icon
        Center(
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppTheme.success.withAlpha(25),
              shape: BoxShape.circle,
            ),
            child: Icon(Icons.check_circle_outline, color: AppTheme.success, size: 48),
          ),
        ),
        const SizedBox(height: 24),

        Text(
          'Account Linked!',
          style: Theme.of(context).textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.bold,
          ),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 16),

        // Account info card
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: isDark ? AppTheme.darkSurface : AppTheme.lightSurface,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: isDark ? AppTheme.darkBorder : AppTheme.lightBorder,
            ),
          ),
          child: Column(
            children: [
              _buildInfoRow('Email', setupStatus.accountEmail ?? '', Icons.email, isDark),
              const Divider(height: 24),
              _buildInfoRow(
                'Plan',
                _formatTier(setupStatus.licenseTier),
                Icons.card_membership,
                isDark,
              ),
              if (setupStatus.licenseStatus != null) ...[
                const Divider(height: 24),
                _buildInfoRow(
                  'Status',
                  _formatStatus(setupStatus.licenseStatus),
                  Icons.verified_user,
                  isDark,
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),

        // Upgrade prompt for free tier
        if (setupStatus.licenseTier == 'free' || setupStatus.licenseTier == null)
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppTheme.info.withAlpha(25),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: AppTheme.info.withAlpha(50)),
            ),
            child: Row(
              children: [
                Icon(Icons.star_outline, color: AppTheme.info, size: 20),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Upgrade your plan at portal.yaimbo.example.com for more tenants and domains.',
                    style: TextStyle(
                      color: isDark ? AppTheme.darkText : AppTheme.lightText,
                      fontSize: 13,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildInfoRow(String label, String value, IconData icon, bool isDark) {
    return Row(
      children: [
        Icon(icon, size: 20, color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                ),
              ),
              Text(
                value,
                style: TextStyle(
                  fontWeight: FontWeight.w500,
                  color: isDark ? AppTheme.darkText : AppTheme.lightText,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  String _formatTier(String? tier) {
    if (tier == null || tier.isEmpty) return 'Free';
    return tier[0].toUpperCase() + tier.substring(1);
  }

  String _formatStatus(String? status) {
    if (status == null) return 'Unknown';
    switch (status) {
      case 'active':
        return 'Active';
      case 'expired':
        return 'Expired';
      case 'unlicensed':
        return 'Free Tier';
      default:
        return status[0].toUpperCase() + status.substring(1);
    }
  }

  Widget _buildAuthForm(bool isDark, SetupStatus setupStatus) {
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Info box
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppTheme.info.withAlpha(25),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: AppTheme.info.withAlpha(50)),
            ),
            child: Row(
              children: [
                Icon(Icons.info_outline, color: AppTheme.info, size: 20),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    _isLoginMode
                        ? 'Log in with your Yaimbo account to activate this instance.'
                        : 'Create a free Yaimbo account to get started.',
                    style: TextStyle(
                      color: isDark ? AppTheme.darkText : AppTheme.lightText,
                      fontSize: 13,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),

          // Email field
          Semantics(
            identifier: 'setup-email-input',
            child: TextFormField(
              controller: _emailController,
              decoration: const InputDecoration(
                labelText: 'Email',
                hintText: 'your@email.com',
                prefixIcon: Icon(Icons.email),
              ),
              keyboardType: TextInputType.emailAddress,
              validator: (value) {
                if (value == null || value.isEmpty) return 'Please enter your email';
                final emailRegex = RegExp(r'^[\w-\.]+@([\w-]+\.)+[\w-]{2,4}$');
                if (!emailRegex.hasMatch(value)) return 'Please enter a valid email';
                return null;
              },
            ),
          ),
          const SizedBox(height: 16),

          // Password field
          Semantics(
            identifier: 'setup-password-input',
            child: TextFormField(
              controller: _passwordController,
              decoration: InputDecoration(
                labelText: 'Password',
                hintText: _isLoginMode ? 'Your password' : 'Minimum 12 characters',
                prefixIcon: const Icon(Icons.lock),
                suffixIcon: IconButton(
                  icon: Icon(_obscurePassword ? Icons.visibility_off : Icons.visibility),
                  onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                ),
              ),
              obscureText: _obscurePassword,
              validator: (value) {
                if (value == null || value.isEmpty) return 'Please enter a password';
                if (!_isLoginMode && value.length < 12) {
                  return 'Password must be at least 12 characters';
                }
                return null;
              },
            ),
          ),
          const SizedBox(height: 24),

          // Error message
          if (setupStatus.error != null)
            Container(
              padding: const EdgeInsets.all(12),
              margin: const EdgeInsets.only(bottom: 16),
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
                      setupStatus.error!.replaceAll('ApiException(400): ', '').replaceAll('ApiException(401): ', '').replaceAll('ApiException(403): ', ''),
                      style: const TextStyle(color: AppTheme.error),
                    ),
                  ),
                ],
              ),
            ),

          // Auth buttons
          Row(
            children: [
              Expanded(
                child: Semantics(
                  identifier: _isLoginMode ? 'setup-login-button' : 'setup-create-account-button',
                  child: FilledButton(
                    onPressed: setupStatus.isLoading ? null : _handleYaimboAuth,
                    child: setupStatus.isLoading
                        ? const SizedBox(
                            height: 20,
                            width: 20,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : Text(_isLoginMode ? 'Login' : 'Create Account'),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Toggle login/register
          Center(
            child: TextButton(
              onPressed: () {
                ref.read(setupProvider.notifier).clearError();
                setState(() => _isLoginMode = !_isLoginMode);
              },
              child: Text(
                _isLoginMode
                    ? "Don't have an account? Create one"
                    : 'Already have an account? Login',
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTlsStep(BuildContext context, bool isDark, SetupStatus setupStatus) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Configure a TLS certificate for HTTPS access. This is recommended for production use.',
          style: TextStyle(
            color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
          ),
        ),
        const SizedBox(height: 16),

        // Configure TLS toggle
        SwitchListTile(
          value: _configureTls,
          onChanged: (v) => setState(() {
            _configureTls = v;
            _dnsVerified = false;
            _certificateIssued = false;
            _certError = null;
            _certSuccess = null;
          }),
          title: const Text('Configure Let\'s Encrypt Certificate'),
          subtitle: const Text('Free, automatic HTTPS certificate'),
          contentPadding: EdgeInsets.zero,
        ),

        if (_configureTls) ...[
          const SizedBox(height: 16),

          // Prerequisites box
          _buildPrerequisitesBox(isDark),
          const SizedBox(height: 16),

          // DNS explanation box
          _buildDnsExplanationBox(isDark, setupStatus),
          const SizedBox(height: 24),

          // Domain input
          Semantics(
            identifier: 'setup-domain-input',
            child: TextFormField(
              initialValue: _tlsDomain,
              decoration: const InputDecoration(
                labelText: 'Domain Name',
                hintText: 'e.g., proxy.example.com',
                prefixIcon: Icon(Icons.language),
              ),
              onChanged: (v) => setState(() {
                _tlsDomain = v;
                _dnsVerified = false;
                _certificateIssued = false;
                _certError = null;
                _certSuccess = null;
              }),
            ),
          ),
          const SizedBox(height: 16),

          // Email display (uses account email)
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: isDark ? AppTheme.darkSurface : AppTheme.lightSurface,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: isDark ? AppTheme.darkBorder : AppTheme.lightBorder,
              ),
            ),
            child: Row(
              children: [
                Icon(Icons.email, color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Email for Certificate Notifications',
                        style: TextStyle(
                          color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                          fontSize: 12,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        setupStatus.accountEmail ?? '',
                        style: TextStyle(
                          color: isDark ? AppTheme.darkText : AppTheme.lightText,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.lock_outline, size: 16, color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Staging toggle
          CheckboxListTile(
            value: _tlsStaging,
            onChanged: (v) => setState(() => _tlsStaging = v ?? true),
            title: const Text('Use staging server (recommended for testing)'),
            subtitle: const Text('Staging certificates are not trusted by browsers'),
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
          ),

        ],

        if (!_configureTls) ...[
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppTheme.warning.withAlpha(25),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: AppTheme.warning.withAlpha(50)),
            ),
            child: Row(
              children: [
                Icon(Icons.info_outline, color: AppTheme.warning, size: 20),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Without TLS, Yaimbo will use a self-signed certificate. '
                    'You can configure TLS later in the Domains section.',
                    style: TextStyle(
                      color: isDark ? AppTheme.darkText : AppTheme.lightText,
                      fontSize: 13,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildPrerequisitesBox(bool isDark) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppTheme.info.withAlpha(25),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppTheme.info.withAlpha(50)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.checklist, color: AppTheme.info, size: 20),
              const SizedBox(width: 8),
              Text(
                'Before You Begin',
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: isDark ? AppTheme.darkText : AppTheme.lightText,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _buildPrerequisiteItem('You need a domain name (e.g., proxy.example.com)', isDark),
          _buildPrerequisiteItem('Access to your domain\'s DNS settings', isDark),
          _buildPrerequisiteItem('A few minutes for DNS changes to propagate', isDark),
        ],
      ),
    );
  }

  Widget _buildPrerequisiteItem(String text, bool isDark) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '• ',
            style: TextStyle(
              color: isDark ? AppTheme.darkText : AppTheme.lightText,
              fontSize: 13,
            ),
          ),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                color: isDark ? AppTheme.darkText : AppTheme.lightText,
                fontSize: 13,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDnsExplanationBox(bool isDark, SetupStatus setupStatus) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? AppTheme.darkSurface : AppTheme.lightSurface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: isDark ? AppTheme.darkBorder : AppTheme.lightBorder,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.dns_rounded, color: AppTheme.primary, size: 20),
              const SizedBox(width: 8),
              Text(
                'DNS Record Required',
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: isDark ? AppTheme.darkText : AppTheme.lightText,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            'Add an A record in your DNS provider:',
            style: TextStyle(
              color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
              fontSize: 13,
            ),
          ),
          const SizedBox(height: 12),
          _buildDnsExplanationRow('Type', 'A', isDark),
          _buildDnsExplanationRow('Name', _tlsDomain.isEmpty ? 'your-domain.com' : _tlsDomain, isDark),
          _buildDnsExplanationRow(
            'Value',
            _loadingServerIp ? 'Loading...' : (_serverIp ?? '[Public IP address of this server]'),
            isDark,
          ),
          _buildDnsExplanationRow('TTL', '300 (5 minutes)', isDark),
          const SizedBox(height: 12),
          // Cloudflare tip
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: AppTheme.warning.withAlpha(15),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.lightbulb_outline, size: 16, color: AppTheme.warning),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Cloudflare users: Set proxy status to "DNS only" (gray cloud) until certificate is issued',
                    style: TextStyle(
                      color: isDark ? AppTheme.darkText : AppTheme.lightText,
                      fontSize: 12,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          // DNS Check Result
          if (_dnsError != null) ...[
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: AppTheme.error.withAlpha(25),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Row(
                children: [
                  Icon(Icons.error_outline, size: 16, color: AppTheme.error),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _dnsError!,
                      style: TextStyle(fontSize: 12, color: AppTheme.error),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
          ],
          if (_dnsVerified) ...[
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: AppTheme.success.withAlpha(25),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Row(
                children: [
                  Icon(Icons.check_circle, size: 16, color: AppTheme.success),
                  const SizedBox(width: 8),
                  Text(
                    'DNS verified!',
                    style: TextStyle(fontSize: 12, color: AppTheme.success),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
          ],
          // Buttons
          Row(
            children: [
              Semantics(
                identifier: 'setup-check-dns-button',
                child: OutlinedButton.icon(
                  onPressed: _checkingDns || _tlsDomain.isEmpty ? null : _checkDns,
                  icon: _checkingDns
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.refresh, size: 18),
                  label: Text(_dnsVerified ? 'Re-check DNS' : 'Check DNS'),
                ),
              ),
              const SizedBox(width: 12),
              Semantics(
                identifier: 'setup-get-cert-button',
                child: FilledButton.icon(
                  onPressed: _requestingCert || !_dnsVerified || setupStatus.accountEmail == null
                      ? null
                      : _requestCertificate,
                  icon: _requestingCert
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.lock, size: 18),
                  label: const Text('Get Certificate'),
                ),
              ),
            ],
          ),
          // Certificate status
          if (_certificateIssued) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: AppTheme.success.withAlpha(25),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Row(
                children: [
                  Icon(Icons.verified, size: 16, color: AppTheme.success),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Certificate issued successfully!',
                      style: TextStyle(fontSize: 12, color: AppTheme.success),
                    ),
                  ),
                ],
              ),
            ),
          ] else if (_requestingCert) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: AppTheme.info.withAlpha(25),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Row(
                children: [
                  const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _certSuccess ?? 'Requesting certificate...',
                      style: TextStyle(fontSize: 12, color: isDark ? AppTheme.darkText : AppTheme.lightText),
                    ),
                  ),
                ],
              ),
            ),
          ] else if (_certError != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: AppTheme.error.withAlpha(25),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Row(
                children: [
                  Icon(Icons.error_outline, size: 16, color: AppTheme.error),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _certError!,
                      style: TextStyle(fontSize: 12, color: AppTheme.error),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildDnsExplanationRow(String label, String value, bool isDark) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 50,
            child: Text(
              label,
              style: TextStyle(
                color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                fontSize: 12,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                color: isDark ? AppTheme.darkText : AppTheme.lightText,
                fontFamily: 'monospace',
                fontSize: 12,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCompleteStep(BuildContext context, bool isDark, SetupStatus setupStatus) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Review your configuration:',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 16),

        _buildSummaryRow(context, 'Yaimbo Account', setupStatus.accountEmail ?? 'Connected', Icons.check_circle, AppTheme.success),
        _buildSummaryRow(
          context,
          'Plan',
          _formatTier(setupStatus.licenseTier),
          Icons.card_membership,
          AppTheme.info,
        ),
        _buildSummaryRow(
          context,
          'TLS Certificate',
          _configureTls ? 'Let\'s Encrypt ($_tlsDomain)' : 'Self-signed (configure later)',
          _configureTls ? Icons.lock : Icons.lock_open,
          _configureTls ? AppTheme.success : AppTheme.warning,
        ),

        const SizedBox(height: 24),

        if (setupStatus.error != null)
          Container(
            padding: const EdgeInsets.all(12),
            margin: const EdgeInsets.only(bottom: 16),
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
                    setupStatus.error!.replaceAll('ApiException(400): ', '').replaceAll('ApiException(403): ', ''),
                    style: const TextStyle(color: AppTheme.error),
                  ),
                ),
              ],
            ),
          ),

        Text(
          'Click "Complete Setup" to initialize the database with default plans, '
          'configuration, and bot protection signatures.',
          style: TextStyle(
            color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
            fontSize: 13,
          ),
        ),
      ],
    );
  }

  Widget _buildSummaryRow(BuildContext context, String label, String value, IconData icon, Color color) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: const TextStyle(fontWeight: FontWeight.w500)),
                Text(value, style: TextStyle(
                  color: Theme.of(context).brightness == Brightness.dark
                      ? AppTheme.darkTextSecondary
                      : AppTheme.lightTextSecondary,
                  fontSize: 13,
                )),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _handleStepContinue() async {
    if (_currentStep == 0) {
      final setupStatus = ref.read(setupProvider);

      // If account already linked, move to next step
      if (setupStatus.accountLinked) {
        if (mounted) setState(() => _currentStep = 1);
        return;
      }

      // Otherwise, handle auth
      await _handleYaimboAuth();
    } else if (_currentStep == 1) {
      // TLS step - require certificate if TLS is enabled
      if (_configureTls) {
        final setupStatus = ref.read(setupProvider);
        if (_tlsDomain.isEmpty) {
          setState(() => _certError = 'Please enter a domain name');
          return;
        }
        if (setupStatus.accountEmail == null) {
          setState(() => _certError = 'Account email required');
          return;
        }
        if (!_dnsVerified) {
          setState(() => _certError = 'Please verify DNS configuration first');
          return;
        }
        if (!_certificateIssued) {
          setState(() => _certError = 'Please request and verify your certificate before continuing');
          return;
        }
      }
      if (mounted) setState(() => _currentStep = 2);
    } else if (_currentStep == 2) {
      // Complete setup - pass auth notifier so token is set BEFORE needsSetup becomes false
      final setupNotifier = ref.read(setupProvider.notifier);
      final authNotifier = ref.read(authProvider.notifier);
      final token = await setupNotifier.completeSetup(authNotifier);

      // Check mounted before accessing ref after async operation
      if (!mounted) return;

      // Check if setup completed successfully (state will be initialized)
      final setupState = ref.read(setupProvider);
      if (setupState.initialized && token != null) {
        // If TLS was configured, redirect to the domain URL
        if (_configureTls && _tlsDomain.isNotEmpty && _certificateIssued) {
          html.window.location.replace('https://$_tlsDomain/_admin');
          return;
        }
        widget.onSetupComplete();
      }
    }
  }

  void _handleStepCancel() {
    if (_currentStep > 0) {
      setState(() => _currentStep -= 1);
    }
  }

  @override
  Widget build(BuildContext context) {
    final setupStatus = ref.watch(setupProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 700),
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
                  'Welcome to Yaimbo',
                  style: Theme.of(context).textTheme.displaySmall?.copyWith(fontWeight: FontWeight.bold),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                Text(
                  "Let's set up your instance",
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 32),

                // Stepper
                Card(
                  child: Theme(
                    data: Theme.of(context).copyWith(
                      colorScheme: Theme.of(context).colorScheme.copyWith(
                        primary: AppTheme.primary,
                      ),
                    ),
                    child: Stepper(
                      currentStep: _currentStep,
                      physics: const ClampingScrollPhysics(),
                      onStepContinue: setupStatus.isLoading ? null : _handleStepContinue,
                      onStepCancel: _currentStep > 0 && !setupStatus.isLoading ? _handleStepCancel : null,
                      onStepTapped: (step) {
                        // Only allow going back
                        if (step < _currentStep) {
                          setState(() => _currentStep = step);
                        }
                      },
                      controlsBuilder: (context, details) {
                        final setupStatus = ref.watch(setupProvider);

                        // Disable Continue on TLS step if certificate not yet issued
                        final tlsStepIncomplete = _currentStep == 1 &&
                            _configureTls &&
                            (!_dnsVerified || !_certificateIssued || _requestingCert);

                        // Disable Continue on Account step if verification pending
                        final accountStepIncomplete = _currentStep == 0 &&
                            !setupStatus.accountLinked &&
                            setupStatus.verificationRequired;

                        final continueDisabled = setupStatus.isLoading || tlsStepIncomplete || accountStepIncomplete;

                        // Different button text for account step
                        String buttonText;
                        if (_currentStep == 0 && !setupStatus.accountLinked) {
                          buttonText = _isLoginMode ? 'Login' : 'Create Account';
                        } else if (_currentStep == 2) {
                          buttonText = 'Complete Setup';
                        } else {
                          buttonText = 'Continue';
                        }

                        // Hide stepper buttons on step 0 when account not linked
                        // (the form has its own Login/Create Account button)
                        if (_currentStep == 0 && !setupStatus.accountLinked) {
                          return const SizedBox.shrink();
                        }

                        return Padding(
                          padding: const EdgeInsets.only(top: 24),
                          child: Row(
                            children: [
                              Semantics(
                                identifier: _currentStep == 2 ? 'setup-complete-button' : 'setup-continue-button',
                                child: ElevatedButton(
                                  onPressed: continueDisabled ? null : details.onStepContinue,
                                  child: setupStatus.isLoading
                                      ? const SizedBox(
                                          height: 20,
                                          width: 20,
                                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                        )
                                      : Text(buttonText),
                                ),
                              ),
                              if (_currentStep > 0 && !setupStatus.isLoading) ...[
                                const SizedBox(width: 12),
                                TextButton(
                                  onPressed: details.onStepCancel,
                                  child: const Text('Back'),
                                ),
                              ],
                            ],
                          ),
                        );
                      },
                      steps: _buildSteps(context, setupStatus),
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

  /// Try to activate a license after successful portal login
  Future<void> _tryActivateLicense() async {
    final setupNotifier = ref.read(setupProvider.notifier);
    final result = await setupNotifier.activateLicenseIfAvailable();

    if (!mounted) return;

    if (result.hasMultipleLicenses && result.licenses != null) {
      // Show picker dialog for multiple licenses
      final selected = await showDialog<Map<String, dynamic>>(
        context: context,
        barrierDismissible: false,
        builder: (context) => _SetupLicensePickerDialog(
          licenses: result.licenses!,
          token: result.token,
        ),
      );

      if (selected != null && mounted) {
        await setupNotifier.activateSelectedLicense(selected, token: result.token);
      }
    } else if (result.isActivated) {
      // Single license was auto-activated - show brief notification
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('License activated: ${_formatTier(result.activatedLicense?['tier'] as String?)} plan'),
            backgroundColor: AppTheme.success,
          ),
        );
      }
    }
    // For noLicenses or error, silently continue - user can activate later in Settings
  }
}

/// Dialog for selecting a license when multiple are available
class _SetupLicensePickerDialog extends StatelessWidget {
  final List<Map<String, dynamic>> licenses;
  final String? token;

  const _SetupLicensePickerDialog({
    required this.licenses,
    this.token,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return AlertDialog(
      title: const Text('Select a License'),
      content: SizedBox(
        width: 400,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'You have multiple licenses available. Select one to activate on this instance:',
              style: TextStyle(
                color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
              ),
            ),
            const SizedBox(height: 16),
            ...licenses.map((license) => _buildLicenseOption(context, license, isDark)),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(null),
          child: const Text('Skip for Now'),
        ),
      ],
    );
  }

  Widget _buildLicenseOption(BuildContext context, Map<String, dynamic> license, bool isDark) {
    final tier = license['tier'] as String? ?? 'unknown';
    final tierCapitalized = tier.isEmpty ? 'Unknown' : tier[0].toUpperCase() + tier.substring(1);
    // Handle expires_at as either int (Unix timestamp) or String (ISO 8601)
    DateTime? expiryDate;
    final expiresAtRaw = license['expires_at'];
    if (expiresAtRaw is int) {
      expiryDate = DateTime.fromMillisecondsSinceEpoch(expiresAtRaw * 1000);
    } else if (expiresAtRaw is String) {
      expiryDate = DateTime.tryParse(expiresAtRaw);
    }
    final maxDomains = license['max_domains'] as int? ?? 0;
    final maxTenants = license['max_tenants'] as int? ?? 1;

    String expiryText = 'No expiration';
    if (expiryDate != null) {
      expiryText = 'Expires: ${DateFormat('MMM d, yyyy').format(expiryDate)}';
    }

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        onTap: () => Navigator.of(context).pop(license),
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppTheme.primary.withAlpha(25),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(
                  Icons.card_membership,
                  color: AppTheme.primary,
                  size: 24,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '$tierCapitalized Plan',
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 15,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '$maxTenants tenant${maxTenants == 1 ? '' : 's'} • $maxDomains domain${maxDomains == 1 ? '' : 's'} • $expiryText',
                      style: TextStyle(
                        fontSize: 12,
                        color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right,
                color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
