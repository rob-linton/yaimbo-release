import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../providers/developer_provider.dart';
import 'dev_layout.dart';

/// Developer screen for generating licenses manually
class DevGenerateScreen extends ConsumerStatefulWidget {
  final String? prefilledEmail;

  const DevGenerateScreen({super.key, this.prefilledEmail});

  @override
  ConsumerState<DevGenerateScreen> createState() => _DevGenerateScreenState();
}

class _DevGenerateScreenState extends ConsumerState<DevGenerateScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _daysController = TextEditingController();

  String _selectedTier = 'professional';
  String _selectedBillingPeriod = 'yearly';
  bool _isGenerating = false;
  Map<String, dynamic>? _generatedLicense;

  // Tier specifications
  static const _tierSpecs = {
    'free': {'domains': 1, 'tenants': 1, 'api': false},
    'personal': {'domains': 3, 'tenants': 1, 'api': false},
    'professional': {'domains': 10, 'tenants': 2, 'api': true},
    'business': {'domains': 50, 'tenants': 5, 'api': true},
    'agency': {'domains': 0, 'tenants': 0, 'api': true}, // 0 = unlimited
  };

  @override
  void initState() {
    super.initState();
    if (widget.prefilledEmail != null) {
      _emailController.text = widget.prefilledEmail!;
    }
  }

  @override
  void dispose() {
    _emailController.dispose();
    _daysController.dispose();
    super.dispose();
  }

  Future<void> _generateLicense() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() {
      _isGenerating = true;
      _generatedLicense = null;
    });

    final result = await ref.read(developerStateProvider.notifier).generateLicense(
      email: _emailController.text.trim(),
      tier: _selectedTier,
      licenseType: _selectedTier == 'free' ? 'free' : _selectedBillingPeriod,
      expiresInDays: _daysController.text.isNotEmpty ? int.tryParse(_daysController.text) : null,
      sendEmail: false,
    );

    setState(() {
      _isGenerating = false;
      _generatedLicense = result;
    });

    if (result != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('License generated! Customer can activate it from their instance.'),
          backgroundColor: Colors.green,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(developerStateProvider);

    return DevLayout(
      title: 'Generate License',
      currentPath: '/dev/generate',
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Generate New License',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 8),
              Text(
                'Create a license for a customer manually. The customer will be created if they don\'t exist.',
                style: TextStyle(color: Theme.of(context).colorScheme.onSurface.withAlpha(150)),
              ),
              const SizedBox(height: 24),

              // Customer email
              TextFormField(
                controller: _emailController,
                decoration: const InputDecoration(
                  labelText: 'Customer Email',
                  hintText: 'customer@example.com',
                  prefixIcon: Icon(Icons.email),
                ),
                keyboardType: TextInputType.emailAddress,
                validator: (value) {
                  if (value == null || value.isEmpty) {
                    return 'Email is required';
                  }
                  if (!RegExp(r'^[\w\.\-\+]+@[\w\.\-]+\.\w{2,}$').hasMatch(value)) {
                    return 'Please enter a valid email';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 16),

              // Tier selection
              DropdownButtonFormField<String>(
                value: _selectedTier,
                decoration: const InputDecoration(
                  labelText: 'Tier',
                  hintText: 'Select tier',
                  prefixIcon: Icon(Icons.workspace_premium),
                ),
                items: const [
                  DropdownMenuItem(value: 'free', child: Text('Free')),
                  DropdownMenuItem(value: 'personal', child: Text('Personal')),
                  DropdownMenuItem(value: 'professional', child: Text('Professional')),
                  DropdownMenuItem(value: 'business', child: Text('Business')),
                  DropdownMenuItem(value: 'agency', child: Text('Agency')),
                ],
                onChanged: (value) {
                  setState(() {
                    _selectedTier = value!;
                    // Reset billing period when switching to free tier
                    if (value == 'free') {
                      _selectedBillingPeriod = 'free';
                    } else if (_selectedBillingPeriod == 'free') {
                      _selectedBillingPeriod = 'yearly';
                    }
                  });
                },
              ),
              const SizedBox(height: 8),

              // Tier info card
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.primary.withAlpha(25),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Theme.of(context).colorScheme.primary.withAlpha(50)),
                ),
                child: Row(
                  children: [
                    Icon(Icons.info_outline, color: Theme.of(context).colorScheme.primary, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _getTierDescription(_selectedTier),
                        style: TextStyle(color: Theme.of(context).colorScheme.primary, fontSize: 13),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // Billing period (hidden for free tier)
              if (_selectedTier != 'free')
                DropdownButtonFormField<String>(
                  value: _selectedBillingPeriod,
                  decoration: const InputDecoration(
                    labelText: 'Billing Period',
                    hintText: 'Select billing period',
                    prefixIcon: Icon(Icons.calendar_month),
                  ),
                  items: const [
                    DropdownMenuItem(value: 'monthly', child: Text('Monthly (30 days)')),
                    DropdownMenuItem(value: 'yearly', child: Text('Yearly (365 days)')),
                  ],
                  onChanged: (value) {
                    setState(() => _selectedBillingPeriod = value!);
                  },
                ),
              if (_selectedTier != 'free')
                const SizedBox(height: 16),

              // Custom expiry (optional)
              TextFormField(
                controller: _daysController,
                decoration: const InputDecoration(
                  labelText: 'Custom Expiry (days)',
                  hintText: 'Leave empty for default',
                  prefixIcon: Icon(Icons.calendar_today),
                  helperText: 'Override the default expiry based on license type',
                ),
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                validator: (value) {
                  if (value != null && value.isNotEmpty) {
                    final num = int.tryParse(value);
                    if (num == null || num < 1) {
                      return 'Must be at least 1 day';
                    }
                  }
                  return null;
                },
              ),
              const SizedBox(height: 16),

              // Info note about automatic license fetching
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.primary.withAlpha(25),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Theme.of(context).colorScheme.primary.withAlpha(50)),
                ),
                child: Row(
                  children: [
                    Icon(Icons.info_outline, color: Theme.of(context).colorScheme.primary, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'The customer\'s Yaimbo instance will automatically fetch this license from the portal when they link their account.',
                        style: TextStyle(color: Theme.of(context).colorScheme.primary, fontSize: 13),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),

              // Error message
              if (state.error != null)
                Container(
                  padding: const EdgeInsets.all(12),
                  margin: const EdgeInsets.only(bottom: 16),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.error.withAlpha(25),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Theme.of(context).colorScheme.error.withAlpha(50)),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.error, color: Theme.of(context).colorScheme.error),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(state.error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                      ),
                    ],
                  ),
                ),

              // Generate button
              SizedBox(
                width: double.infinity,
                height: 48,
                child: ElevatedButton.icon(
                  icon: _isGenerating
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(Icons.vpn_key),
                  label: Text(_isGenerating ? 'Generating...' : 'Generate License'),
                  onPressed: _isGenerating ? null : _generateLicense,
                ),
              ),

              // Generated license result
              if (_generatedLicense != null) ...[
                const SizedBox(height: 32),
                const Divider(),
                const SizedBox(height: 16),
                Text(
                  'License Generated Successfully',
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(color: const Color(0xFF22C55E)),
                ),
                const SizedBox(height: 16),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _buildResultRow(context, 'License ID', _generatedLicense!['license']?['id'] ?? 'N/A'),
                        _buildResultRow(context, 'Tier', _generatedLicense!['license']?['tier']?.toString().toUpperCase() ?? 'N/A'),
                        const SizedBox(height: 16),
                        const Text('License Key:', style: TextStyle(fontWeight: FontWeight.bold)),
                        const SizedBox(height: 8),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: Theme.of(context).colorScheme.surface,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: Theme.of(context).dividerColor),
                          ),
                          child: SelectableText(
                            _generatedLicense!['license']?['license_key'] ?? 'N/A',
                            style: TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 11,
                              color: Theme.of(context).colorScheme.onSurface.withAlpha(200),
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            icon: const Icon(Icons.copy),
                            label: const Text('Copy License Key'),
                            onPressed: () {
                              final key = _generatedLicense!['license']?['license_key'];
                              if (key != null) {
                                Clipboard.setData(ClipboardData(text: key));
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(content: Text('License key copied to clipboard')),
                                );
                              }
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () {
                          setState(() {
                            _generatedLicense = null;
                            _emailController.clear();
                          });
                        },
                        child: const Text('Generate Another'),
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: ElevatedButton(
                        onPressed: () => context.go('/dev/licenses'),
                        child: const Text('View All Licenses'),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildResultRow(BuildContext context, String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          SizedBox(
            width: 100,
            child: Text(label, style: TextStyle(color: Theme.of(context).colorScheme.onSurface.withAlpha(150))),
          ),
          Expanded(child: Text(value)),
        ],
      ),
    );
  }

  String _getTierDescription(String tier) {
    final spec = _tierSpecs[tier]!;
    final domains = spec['domains'] as int;
    final tenants = spec['tenants'] as int;
    final api = spec['api'] as bool;

    switch (tier) {
      case 'free':
        return '1 domain, 1 tenant, dashboard only. Never expires.';
      case 'personal':
        return '3 domains, 1 tenant, dashboard only.';
      case 'professional':
        return '10 domains, 2 tenants, full API access.';
      case 'business':
        return '50 domains, 5 tenants, full API access.';
      case 'agency':
        return 'Unlimited domains & tenants, full API access. Usage-based billing.';
      default:
        return '${domains == 0 ? "Unlimited" : domains} domains, ${tenants == 0 ? "Unlimited" : tenants} tenants${api ? ", API access" : ""}.';
    }
  }
}
