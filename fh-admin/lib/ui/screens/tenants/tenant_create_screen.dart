import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../providers/plan_provider.dart';
import '../../../providers/tenant_provider.dart';
import '../../theme/app_theme.dart';

class TenantCreateScreen extends ConsumerStatefulWidget {
  const TenantCreateScreen({super.key});

  @override
  ConsumerState<TenantCreateScreen> createState() => _TenantCreateScreenState();
}

class _TenantCreateScreenState extends ConsumerState<TenantCreateScreen> {
  final _formKey = GlobalKey<FormState>();
  final _idController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();
  final _companyNameController = TextEditingController();
  final _contactEmailController = TextEditingController();

  int _currentStep = 0;
  String _selectedPlan = 'free';
  bool _obscurePassword = true;
  bool _obscureConfirmPassword = true;

  @override
  void dispose() {
    _idController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    _companyNameController.dispose();
    _contactEmailController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final createState = ref.watch(tenantCreateProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header
          Row(
            children: [
              TextButton.icon(
                onPressed: () => context.go('/tenants'),
                icon: const Icon(Icons.arrow_back, size: 18),
                label: const Text('Tenants'),
              ),
              Icon(
                Icons.chevron_right,
                size: 20,
                color: isDark
                    ? AppTheme.darkTextSecondary
                    : AppTheme.lightTextSecondary,
              ),
              Text(
                'Create Tenant',
                style: TextStyle(
                  color: isDark
                      ? AppTheme.darkTextSecondary
                      : AppTheme.lightTextSecondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),

          Text(
            'Create New Tenant',
            style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
          ),
          const SizedBox(height: 8),
          Text(
            'Set up a new tenant account with credentials and metadata',
            style: TextStyle(
              color: isDark
                  ? AppTheme.darkTextSecondary
                  : AppTheme.lightTextSecondary,
            ),
          ),
          const SizedBox(height: 32),

          // Error message
          if (createState.error != null)
            Card(
              color: AppTheme.error.withAlpha(25),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    Icon(Icons.error_outline, color: AppTheme.error),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        createState.error!,
                        style: TextStyle(color: AppTheme.error),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (createState.error != null) const SizedBox(height: 16),

          // Stepper
          Expanded(
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Form(
                  key: _formKey,
                  child: Stepper(
                    currentStep: _currentStep,
                    onStepContinue: _onStepContinue,
                    onStepCancel: _onStepCancel,
                    onStepTapped: (step) {
                      if (step < _currentStep) {
                        setState(() => _currentStep = step);
                      }
                    },
                    controlsBuilder: (context, details) {
                      return Padding(
                        padding: const EdgeInsets.only(top: 24),
                        child: Row(
                          children: [
                            if (_currentStep < 2)
                              FilledButton(
                                onPressed: details.onStepContinue,
                                child: const Text('Continue'),
                              )
                            else
                              FilledButton(
                                onPressed: createState.isLoading
                                    ? null
                                    : details.onStepContinue,
                                child: createState.isLoading
                                    ? const SizedBox(
                                        width: 20,
                                        height: 20,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: Colors.white,
                                        ),
                                      )
                                    : const Text('Create Tenant'),
                              ),
                            const SizedBox(width: 12),
                            if (_currentStep > 0)
                              TextButton(
                                onPressed: details.onStepCancel,
                                child: const Text('Back'),
                              ),
                          ],
                        ),
                      );
                    },
                    steps: [
                      // Step 1: Tenant ID
                      Step(
                        title: const Text('Tenant ID'),
                        subtitle: const Text('Unique identifier for the tenant'),
                        isActive: _currentStep >= 0,
                        state: _currentStep > 0
                            ? StepState.complete
                            : StepState.indexed,
                        content: _buildStep1(),
                      ),

                      // Step 2: Password
                      Step(
                        title: const Text('Password'),
                        subtitle: const Text('Set tenant login credentials'),
                        isActive: _currentStep >= 1,
                        state: _currentStep > 1
                            ? StepState.complete
                            : StepState.indexed,
                        content: _buildStep2(),
                      ),

                      // Step 3: Metadata
                      Step(
                        title: const Text('Metadata'),
                        subtitle: const Text('Tenant information and plan'),
                        isActive: _currentStep >= 2,
                        state: _currentStep > 2
                            ? StepState.complete
                            : StepState.indexed,
                        content: _buildStep3(),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStep1() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextFormField(
          controller: _idController,
          decoration: InputDecoration(
            labelText: 'Tenant ID',
            hintText: 'e.g., acme-corp',
            helperText: 'Must be lowercase letters, numbers, and hyphens only',
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
            ),
            prefixIcon: const Icon(Icons.badge_outlined),
          ),
          textInputAction: TextInputAction.next,
          validator: _validateTenantId,
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 16),
        _buildValidationHints(),
      ],
    );
  }

  Widget _buildValidationHints() {
    final id = _idController.text;
    final checks = [
      (
        'At least 3 characters',
        id.length >= 3,
      ),
      (
        'Only lowercase letters, numbers, and hyphens',
        RegExp(r'^[a-z0-9-]*$').hasMatch(id),
      ),
      (
        'Starts with a letter or number',
        id.isEmpty || RegExp(r'^[a-z0-9]').hasMatch(id),
      ),
      (
        'Ends with a letter or number',
        id.isEmpty || RegExp(r'[a-z0-9]$').hasMatch(id),
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: checks.map((check) {
        final (label, valid) = check;
        return Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Row(
            children: [
              Icon(
                valid ? Icons.check_circle : Icons.circle_outlined,
                size: 16,
                color: valid ? AppTheme.success : AppTheme.darkTextSecondary,
              ),
              const SizedBox(width: 8),
              Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  color: valid ? AppTheme.success : AppTheme.darkTextSecondary,
                ),
              ),
            ],
          ),
        );
      }).toList(),
    );
  }

  Widget _buildStep2() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextFormField(
          controller: _passwordController,
          decoration: InputDecoration(
            labelText: 'Password',
            hintText: 'Enter a secure password',
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
            ),
            prefixIcon: const Icon(Icons.lock_outline),
            suffixIcon: IconButton(
              icon: Icon(
                _obscurePassword ? Icons.visibility : Icons.visibility_off,
              ),
              onPressed: () {
                setState(() => _obscurePassword = !_obscurePassword);
              },
            ),
          ),
          obscureText: _obscurePassword,
          textInputAction: TextInputAction.next,
          validator: (value) {
            if (value == null || value.isEmpty) {
              return 'Password is required';
            }
            if (value.length < 8) {
              return 'Password must be at least 8 characters';
            }
            return null;
          },
        ),
        const SizedBox(height: 16),
        TextFormField(
          controller: _confirmPasswordController,
          decoration: InputDecoration(
            labelText: 'Confirm Password',
            hintText: 'Re-enter the password',
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
            ),
            prefixIcon: const Icon(Icons.lock_outline),
            suffixIcon: IconButton(
              icon: Icon(
                _obscureConfirmPassword
                    ? Icons.visibility
                    : Icons.visibility_off,
              ),
              onPressed: () {
                setState(
                    () => _obscureConfirmPassword = !_obscureConfirmPassword);
              },
            ),
          ),
          obscureText: _obscureConfirmPassword,
          validator: (value) {
            if (value != _passwordController.text) {
              return 'Passwords do not match';
            }
            return null;
          },
        ),
        const SizedBox(height: 16),
        Card(
          color: AppTheme.info.withAlpha(25),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Icon(Icons.info_outline, color: AppTheme.info, size: 20),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'The password will be securely hashed before storage.',
                    style: TextStyle(
                      color: AppTheme.info,
                      fontSize: 13,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildStep3() {
    // Get plans from provider
    final plansState = ref.watch(plansManagementProvider);

    // Load plans if not already loaded
    if (!plansState.hasLoaded && !plansState.isLoading) {
      Future.microtask(() {
        ref.read(plansManagementProvider.notifier).loadPlans();
      });
    }

    // Filter to only selectable plans and sort by display order
    final selectablePlans = plansState.plans
        .where((p) => p.selectable)
        .toList()
      ..sort((a, b) => a.displayOrder.compareTo(b.displayOrder));

    // Ensure selected plan is valid
    if (selectablePlans.isNotEmpty &&
        !selectablePlans.any((p) => p.id == _selectedPlan)) {
      Future.microtask(() {
        setState(() => _selectedPlan = selectablePlans.first.id);
      });
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextFormField(
          controller: _companyNameController,
          decoration: InputDecoration(
            labelText: 'Company Name',
            hintText: 'e.g., Acme Corporation',
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
            ),
            prefixIcon: const Icon(Icons.business),
          ),
          textInputAction: TextInputAction.next,
        ),
        const SizedBox(height: 16),
        TextFormField(
          controller: _contactEmailController,
          decoration: InputDecoration(
            labelText: 'Contact Email',
            hintText: 'e.g., admin@acme.com',
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
            ),
            prefixIcon: const Icon(Icons.email_outlined),
          ),
          textInputAction: TextInputAction.next,
          validator: (value) {
            if (value == null || value.isEmpty) {
              return 'Email is required';
            }
            final emailRegex = RegExp(r'^[\w-\.]+@([\w-]+\.)+[\w-]{2,4}$');
            if (!emailRegex.hasMatch(value)) {
              return 'Please enter a valid email address';
            }
            return null;
          },
        ),
        const SizedBox(height: 16),
        DropdownButtonFormField<String>(
          initialValue: _selectedPlan,
          decoration: InputDecoration(
            labelText: 'Tenant Plan',
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
            ),
            prefixIcon: const Icon(Icons.workspace_premium),
          ),
          items: plansState.isLoading
              ? [const DropdownMenuItem(value: 'free', child: Text('Loading...'))]
              : selectablePlans.map((plan) {
                  final label = plan.badge != null
                      ? '${plan.name} (${plan.badge})'
                      : plan.name;
                  return DropdownMenuItem(
                    value: plan.id,
                    child: Text(label),
                  );
                }).toList(),
          onChanged: (value) {
            if (value != null) {
              setState(() => _selectedPlan = value);
            }
          },
        ),
        const SizedBox(height: 24),

        // Summary
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Summary',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                const SizedBox(height: 12),
                _SummaryRow(label: 'Tenant ID', value: _idController.text),
                _SummaryRow(label: 'Password', value: '••••••••'),
                if (_companyNameController.text.isNotEmpty)
                  _SummaryRow(
                      label: 'Company', value: _companyNameController.text),
                _SummaryRow(
                    label: 'Email', value: _contactEmailController.text),
                _SummaryRow(
                  label: 'Plan',
                  value: selectablePlans
                          .where((p) => p.id == _selectedPlan)
                          .firstOrNull
                          ?.name ??
                      _selectedPlan,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  String? _validateTenantId(String? value) {
    if (value == null || value.isEmpty) {
      return 'Tenant ID is required';
    }
    if (value.length < 3) {
      return 'Tenant ID must be at least 3 characters';
    }
    if (!RegExp(r'^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?$').hasMatch(value)) {
      return 'Invalid tenant ID format';
    }
    return null;
  }

  void _onStepContinue() {
    if (_currentStep == 0) {
      if (_validateTenantId(_idController.text) == null) {
        setState(() => _currentStep++);
      } else {
        _formKey.currentState?.validate();
      }
    } else if (_currentStep == 1) {
      if (_formKey.currentState?.validate() ?? false) {
        setState(() => _currentStep++);
      }
    } else if (_currentStep == 2) {
      _createTenant();
    }
  }

  void _onStepCancel() {
    if (_currentStep > 0) {
      setState(() => _currentStep--);
    }
  }

  Future<void> _createTenant() async {
    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }

    final metadata = <String, String>{
      'plan': _selectedPlan,
      'contact_email': _contactEmailController.text,
    };

    if (_companyNameController.text.isNotEmpty) {
      metadata['company_name'] = _companyNameController.text;
    }

    final success = await ref.read(tenantCreateProvider.notifier).createTenant(
          id: _idController.text,
          password: _passwordController.text,
          metadata: metadata,
        );

    if (success && mounted) {
      // Refresh tenant list
      ref.read(tenantListProvider.notifier).loadTenants();

      // Navigate to the new tenant
      context.go('/tenants/${_idController.text}');

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Tenant "${_idController.text}" created successfully'),
          backgroundColor: AppTheme.success,
        ),
      );

      // Reset the create state
      ref.read(tenantCreateProvider.notifier).reset();
    }
  }
}

class _SummaryRow extends StatelessWidget {
  final String label;
  final String value;

  const _SummaryRow({
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          SizedBox(
            width: 100,
            child: Text(
              label,
              style: TextStyle(
                color: isDark
                    ? AppTheme.darkTextSecondary
                    : AppTheme.lightTextSecondary,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(fontWeight: FontWeight.w500),
            ),
          ),
        ],
      ),
    );
  }
}
