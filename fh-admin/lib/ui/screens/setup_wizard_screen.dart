import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';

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

  // Step 1: Password and Email
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();
  final _adminEmailController = TextEditingController();
  bool _obscurePassword = true;
  bool _obscureConfirmPassword = true;

  // Step 1 optional: Default tenant
  bool _createDefaultTenant = false;
  final _tenantPasswordController = TextEditingController();
  bool _obscureTenantPassword = true;

  // Step 2: TLS Configuration
  bool _configureTls = false;
  String _tlsDomain = '';
  String _tlsEmail = '';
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
    // Defer IP fetch to avoid setState during build
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _fetchServerIp();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Check if password already set - skip to step 1
    final setupStatus = ref.read(setupProvider);
    if (setupStatus.hasPassword && _currentStep == 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _currentStep = 1);
      });
    }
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
    if (_tlsDomain.isEmpty || _tlsEmail.isEmpty || !_dnsVerified) return;
    setState(() {
      _requestingCert = true;
      _certError = null;
      _certSuccess = null;
      _certificateIssued = false;
    });
    try {
      final api = ref.read(apiClientProvider);

      // First check if certificate is already active (from previous request or background renewal)
      try {
        final existingStatus = await api.getSetupTlsStatus(_tlsDomain);
        final certStatus = existingStatus['status'] as String? ?? 'pending';
        debugPrint('[TLS Setup] Existing status for $_tlsDomain: $certStatus');

        if (certStatus == 'active') {
          debugPrint('[TLS Setup] Certificate already active for $_tlsDomain');
          setState(() {
            _requestingCert = false;
            _certificateIssued = true;
            _certSuccess = 'Certificate is active! You can continue.';
          });
          return;
        }
      } catch (e) {
        debugPrint('[TLS Setup] Could not check existing status: $e');
        // Continue with request
      }

      // Request the certificate
      debugPrint('[TLS Setup] Requesting certificate for $_tlsDomain (staging: $_tlsStaging)');
      final response = await api.requestSetupTls(
        domain: _tlsDomain,
        email: _tlsEmail,
        staging: _tlsStaging,
      );

      // Check if server reports cert is already active
      if (response['status'] == 'active') {
        debugPrint('[TLS Setup] Server reports certificate already active for $_tlsDomain');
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

      // Poll for certificate status (ACME can take up to 90 seconds typically)
      // We poll for up to 2 minutes (24 iterations * 5 seconds)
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

          debugPrint('[TLS Setup] Poll ${i + 1}/$maxIterations: status=$certStatus, error=$lastError');

          if (certStatus == 'active') {
            debugPrint('[TLS Setup] Certificate issued successfully for $_tlsDomain');
            setState(() {
              _requestingCert = false;
              _certificateIssued = true;
              _certSuccess = 'Certificate issued successfully! You can continue.';
            });
            return;
          } else if (certStatus == 'error') {
            final error = lastError ?? 'Unknown error';
            debugPrint('[TLS Setup] Certificate request failed: $error');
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
          debugPrint('[TLS Setup] Status check error at ${elapsedSeconds}s: $e');
          // Continue polling on transient errors
        }
      }

      // Timeout - try one more status check to get any error details
      debugPrint('[TLS Setup] Polling timed out after $maxPollingSeconds seconds');
      try {
        final finalStatus = await api.getSetupTlsStatus(_tlsDomain);
        lastError = finalStatus['error'] as String?;
        debugPrint('[TLS Setup] Final status check: ${finalStatus['status']}, error: $lastError');
      } catch (e) {
        debugPrint('[TLS Setup] Final status check failed: $e');
      }

      if (mounted) {
        setState(() {
          _requestingCert = false;
          if (lastError != null) {
            _certError = 'Certificate request failed: $lastError';
          } else {
            _certError = 'Certificate request timed out after $maxPollingSeconds seconds. '
                'Click "Get Certificate" to check status again.';
          }
        });
      }
    } catch (e) {
      debugPrint('[TLS Setup] Certificate request exception: $e');
      if (mounted) {
        setState(() {
          _requestingCert = false;
          _certError = 'Certificate request failed: $e';
        });
      }
    }
  }

  @override
  void dispose() {
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    _adminEmailController.dispose();
    _tenantPasswordController.dispose();
    super.dispose();
  }

  List<Step> _buildSteps(BuildContext context, SetupStatus setupStatus) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return [
      // Step 1: Admin Password
      Step(
        title: const Text('Admin Account'),
        subtitle: const Text('Set your super-admin password'),
        isActive: _currentStep >= 0,
        state: _currentStep > 0 ? StepState.complete : StepState.indexed,
        content: _buildPasswordStep(context, isDark),
      ),

      // Step 2: TLS Configuration (Optional)
      Step(
        title: const Text('TLS Certificate'),
        subtitle: Text(_configureTls ? 'Configure HTTPS' : 'Optional'),
        isActive: _currentStep >= 1,
        state: _currentStep > 1
            ? StepState.complete
            : _currentStep == 1
                ? StepState.indexed
                : StepState.disabled,
        content: _buildTlsStep(context, isDark),
      ),

      // Step 3: Complete
      Step(
        title: const Text('Complete Setup'),
        subtitle: const Text('Review and finish'),
        isActive: _currentStep >= 2,
        state: _currentStep == 2 ? StepState.indexed : StepState.disabled,
        content: _buildCompleteStep(context, isDark, setupStatus),
      ),
    ];
  }

  Widget _buildPasswordStep(BuildContext context, bool isDark) {
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Passphrase tip
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppTheme.info.withAlpha(25),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: AppTheme.info.withAlpha(50)),
            ),
            child: Row(
              children: [
                Icon(Icons.lightbulb_outline, color: AppTheme.info, size: 20),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Tip: Use a passphrase like "correct horse battery staple"',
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

          // Password field
          TextFormField(
            controller: _passwordController,
            decoration: InputDecoration(
              labelText: 'Super Admin Password',
              hintText: 'Minimum 12 characters',
              prefixIcon: const Icon(Icons.lock),
              suffixIcon: IconButton(
                icon: Icon(_obscurePassword ? Icons.visibility_off : Icons.visibility),
                onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
              ),
            ),
            obscureText: _obscurePassword,
            validator: (value) {
              if (value == null || value.isEmpty) return 'Please enter a password';
              if (value.length < 12) return 'Password must be at least 12 characters';
              return null;
            },
          ),
          const SizedBox(height: 16),

          // Confirm password
          TextFormField(
            controller: _confirmPasswordController,
            decoration: InputDecoration(
              labelText: 'Confirm Password',
              hintText: 'Re-enter your password',
              prefixIcon: const Icon(Icons.lock_outline),
              suffixIcon: IconButton(
                icon: Icon(_obscureConfirmPassword ? Icons.visibility_off : Icons.visibility),
                onPressed: () => setState(() => _obscureConfirmPassword = !_obscureConfirmPassword),
              ),
            ),
            obscureText: _obscureConfirmPassword,
            validator: (value) {
              if (value != _passwordController.text) return 'Passwords do not match';
              return null;
            },
          ),
          const SizedBox(height: 16),

          // Email field
          TextFormField(
            controller: _adminEmailController,
            decoration: const InputDecoration(
              labelText: 'Email Address',
              hintText: 'For account recovery and notifications',
              prefixIcon: Icon(Icons.email),
            ),
            keyboardType: TextInputType.emailAddress,
            validator: (value) {
              if (value == null || value.isEmpty) {
                return 'Please enter an email address';
              }
              final emailRegex = RegExp(r'^[\w-\.]+@([\w-]+\.)+[\w-]{2,4}$');
              if (!emailRegex.hasMatch(value)) {
                return 'Please enter a valid email address';
              }
              return null;
            },
          ),
          const SizedBox(height: 24),

          // Divider
          Row(
            children: [
              Expanded(child: Divider(color: isDark ? AppTheme.darkBorder : AppTheme.lightBorder)),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Text('Optional', style: TextStyle(
                  color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                  fontSize: 12,
                )),
              ),
              Expanded(child: Divider(color: isDark ? AppTheme.darkBorder : AppTheme.lightBorder)),
            ],
          ),
          const SizedBox(height: 16),

          // Create default tenant
          CheckboxListTile(
            value: _createDefaultTenant,
            onChanged: (v) => setState(() => _createDefaultTenant = v ?? false),
            title: const Text('Create a default tenant'),
            subtitle: const Text('Creates a "default" tenant with localhost domain'),
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
          ),

          if (_createDefaultTenant) ...[
            const SizedBox(height: 16),
            TextFormField(
              controller: _tenantPasswordController,
              decoration: InputDecoration(
                labelText: 'Default Tenant Password',
                hintText: 'Password for the default tenant',
                prefixIcon: const Icon(Icons.business),
                suffixIcon: IconButton(
                  icon: Icon(_obscureTenantPassword ? Icons.visibility_off : Icons.visibility),
                  onPressed: () => setState(() => _obscureTenantPassword = !_obscureTenantPassword),
                ),
              ),
              obscureText: _obscureTenantPassword,
              validator: (value) {
                if (_createDefaultTenant) {
                  if (value == null || value.isEmpty) return 'Please enter a tenant password';
                  if (value.length < 12) return 'Password must be at least 12 characters';
                }
                return null;
              },
            ),
          ],
        ],
      ),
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

  Widget _buildDnsExplanationBox(bool isDark) {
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
              OutlinedButton.icon(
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
              const SizedBox(width: 12),
              FilledButton.icon(
                onPressed: _requestingCert || !_dnsVerified || _tlsEmail.isEmpty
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

  Widget _buildTlsStep(BuildContext context, bool isDark) {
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
          _buildDnsExplanationBox(isDark),
          const SizedBox(height: 24),

          // Domain input
          TextFormField(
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
          const SizedBox(height: 16),

          // Email input
          TextFormField(
            initialValue: _tlsEmail,
            decoration: const InputDecoration(
              labelText: 'Email Address',
              hintText: 'For certificate expiry notifications',
              prefixIcon: Icon(Icons.email),
            ),
            onChanged: (v) => setState(() => _tlsEmail = v),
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

  Widget _buildCompleteStep(BuildContext context, bool isDark, SetupStatus setupStatus) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Review your configuration:',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 16),

        _buildSummaryRow(context, 'Super Admin Password', 'Configured', Icons.check_circle, AppTheme.success),
        if (_adminEmailController.text.isNotEmpty)
          _buildSummaryRow(context, 'Admin Email', _adminEmailController.text, Icons.email, AppTheme.info),
        if (_createDefaultTenant)
          _buildSummaryRow(context, 'Default Tenant', 'Will be created', Icons.check_circle, AppTheme.success),
        _buildSummaryRow(
          context,
          'TLS Certificate',
          _configureTls ? 'Let\'s Encrypt ($_tlsDomain)' : 'Self-signed (configure later)',
          _configureTls ? Icons.lock : Icons.lock_open,
          _configureTls ? AppTheme.success : AppTheme.warning,
        ),

        const SizedBox(height: 24),

        // Bookmark reminder
        Container(
          padding: const EdgeInsets.all(16),
          margin: const EdgeInsets.only(bottom: 16),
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
                  Icon(Icons.bookmark, color: AppTheme.info, size: 20),
                  const SizedBox(width: 8),
                  Text(
                    'Bookmark your admin URL',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: isDark ? AppTheme.darkText : AppTheme.lightText,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SelectableText(
                '${Uri.base.origin}/_admin',
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 14,
                  color: isDark ? AppTheme.darkText : AppTheme.lightText,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'After setup, access the admin dashboard at /_admin',
                style: TextStyle(
                  fontSize: 13,
                  color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                ),
              ),
            ],
          ),
        ),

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
      final setupNotifier = ref.read(setupProvider.notifier);
      final setupStatus = ref.read(setupProvider);

      // If password already set, skip to next step
      if (setupStatus.hasPassword) {
        // Just create tenant if requested (and validate tenant password)
        if (_createDefaultTenant) {
          if (_tenantPasswordController.text.isEmpty ||
              _tenantPasswordController.text.length < 12) {
            // Show validation error for tenant password
            _formKey.currentState?.validate();
            return;
          }
          final tenantCreated = await setupNotifier.createDefaultTenant(
            _tenantPasswordController.text,
          );
          if (!tenantCreated) return;
        }
        if (mounted) setState(() => _currentStep = 1);
        return;
      }

      // Validate password form
      if (!_formKey.currentState!.validate()) return;

      // Set password and email
      final passwordSet = await setupNotifier.setPassword(
        _passwordController.text,
        _confirmPasswordController.text,
        email: _adminEmailController.text.isNotEmpty ? _adminEmailController.text : null,
      );

      if (!passwordSet) return;

      // Create default tenant if requested
      if (_createDefaultTenant) {
        final tenantCreated = await setupNotifier.createDefaultTenant(
          _tenantPasswordController.text,
        );
        if (!tenantCreated) return;
      }

      if (mounted) setState(() => _currentStep = 1);
    } else if (_currentStep == 1) {
      // TLS step - require certificate if TLS is enabled
      if (_configureTls) {
        // Validate required fields
        if (_tlsDomain.isEmpty) {
          setState(() => _certError = 'Please enter a domain name');
          return;
        }
        if (_tlsEmail.isEmpty) {
          setState(() => _certError = 'Please enter an email address');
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
      // Complete setup
      final setupNotifier = ref.read(setupProvider.notifier);
      final completed = await setupNotifier.completeSetup();

      if (completed && mounted) {
        // TLS certificate was already requested and verified in step 1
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
                  isDark ? 'assets/yaimbo-logo-dark.svg' : 'assets/yaimbo-logo-light.svg',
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
                  "Let's set up your admin account",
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
                        // Disable Continue on TLS step if certificate not yet issued
                        final tlsStepIncomplete = _currentStep == 1 &&
                            _configureTls &&
                            (!_dnsVerified || !_certificateIssued || _requestingCert);
                        final continueDisabled = setupStatus.isLoading || tlsStepIncomplete;

                        return Padding(
                          padding: const EdgeInsets.only(top: 24),
                          child: Row(
                            children: [
                              ElevatedButton(
                                onPressed: continueDisabled ? null : details.onStepContinue,
                                child: setupStatus.isLoading
                                    ? const SizedBox(
                                        height: 20,
                                        width: 20,
                                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                      )
                                    : Text(_currentStep == 2 ? 'Complete Setup' : 'Continue'),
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
}
