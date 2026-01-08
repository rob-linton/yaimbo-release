import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../providers/developer_provider.dart';

/// Dialog for editing an existing license
class EditLicenseDialog extends ConsumerStatefulWidget {
  final Map<String, dynamic> license;

  const EditLicenseDialog({super.key, required this.license});

  @override
  ConsumerState<EditLicenseDialog> createState() => _EditLicenseDialogState();
}

class _EditLicenseDialogState extends ConsumerState<EditLicenseDialog> {
  final _formKey = GlobalKey<FormState>();
  late String _tier;
  late int _maxDomains;
  late int _maxTenants;
  late bool _apiAccess;
  late DateTime _expiresAt;
  late String _status;
  bool _isLoading = false;

  /// Safely parse an int from either int or String (PostgreSQL may return strings)
  static int _parseInt(dynamic value, int defaultValue) {
    if (value == null) return defaultValue;
    if (value is int) return value;
    if (value is String) return int.tryParse(value) ?? defaultValue;
    return defaultValue;
  }

  @override
  void initState() {
    super.initState();
    _tier = widget.license['tier'] as String? ?? 'professional';
    _maxDomains = _parseInt(widget.license['max_domains'], 10);
    _maxTenants = _parseInt(widget.license['max_tenants'], 2);
    _apiAccess = widget.license['api_access'] as bool? ?? true;
    _expiresAt = DateTime.parse(widget.license['expires_at'] as String);
    _status = widget.license['status'] as String? ?? 'active';
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isLoading = true);

    // Build updates map with only changed fields
    final updates = <String, dynamic>{};

    if (_tier != widget.license['tier']) {
      updates['tier'] = _tier;
    }
    if (_maxDomains != widget.license['max_domains']) {
      updates['max_domains'] = _maxDomains;
    }
    if (_maxTenants != widget.license['max_tenants']) {
      updates['max_tenants'] = _maxTenants;
    }
    if (_apiAccess != widget.license['api_access']) {
      updates['api_access'] = _apiAccess;
    }
    final originalExpiry = DateTime.parse(widget.license['expires_at'] as String);
    if (_expiresAt.difference(originalExpiry).inDays.abs() > 0) {
      updates['expires_at'] = _expiresAt.toIso8601String();
    }
    if (_status != widget.license['status']) {
      updates['status'] = _status;
    }

    if (updates.isEmpty) {
      Navigator.pop(context);
      return;
    }

    final success = await ref.read(developerStateProvider.notifier).updateLicense(
      widget.license['id'] as String,
      updates,
    );

    if (mounted) {
      setState(() => _isLoading = false);
      if (success) {
        Navigator.pop(context, true);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('License updated successfully')),
        );
      } else {
        final error = ref.read(developerStateProvider).error;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(error ?? 'Failed to update license')),
        );
      }
    }
  }

  void _extendExpiry(int days) {
    setState(() {
      _expiresAt = _expiresAt.add(Duration(days: days));
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Dialog(
      child: Container(
        width: 500,
        padding: const EdgeInsets.all(24),
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.edit, color: theme.colorScheme.primary),
                  const SizedBox(width: 8),
                  Text('Edit License', style: theme.textTheme.titleLarge),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                widget.license['customer_email'] as String? ?? 'Unknown',
                style: theme.textTheme.bodyMedium?.copyWith(color: Colors.grey),
              ),
              const SizedBox(height: 24),

              // Tier dropdown
              DropdownButtonFormField<String>(
                initialValue: _tier,
                decoration: const InputDecoration(
                  labelText: 'Tier',
                  border: OutlineInputBorder(),
                ),
                items: const [
                  DropdownMenuItem(value: 'free', child: Text('Free')),
                  DropdownMenuItem(value: 'personal', child: Text('Personal')),
                  DropdownMenuItem(value: 'professional', child: Text('Professional')),
                  DropdownMenuItem(value: 'business', child: Text('Business')),
                  DropdownMenuItem(value: 'agency', child: Text('Agency')),
                ],
                onChanged: (value) {
                  if (value != null) {
                    setState(() {
                      _tier = value;
                      // Update defaults based on tier
                      switch (value) {
                        case 'free':
                          _maxDomains = 1;
                          _maxTenants = 1;
                          _apiAccess = false;
                          break;
                        case 'personal':
                          _maxDomains = 3;
                          _maxTenants = 1;
                          _apiAccess = false;
                          break;
                        case 'professional':
                          _maxDomains = 10;
                          _maxTenants = 2;
                          _apiAccess = true;
                          break;
                        case 'business':
                          _maxDomains = 50;
                          _maxTenants = 5;
                          _apiAccess = true;
                          break;
                        case 'agency':
                          _maxDomains = 0; // Unlimited
                          _maxTenants = 0; // Unlimited
                          _apiAccess = true;
                          break;
                      }
                    });
                  }
                },
              ),
              const SizedBox(height: 16),

              // Max domains and tenants row
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      initialValue: _maxDomains.toString(),
                      decoration: InputDecoration(
                        labelText: 'Max Domains',
                        helperText: _tier == 'agency' ? '0 = Unlimited' : null,
                        border: const OutlineInputBorder(),
                      ),
                      keyboardType: TextInputType.number,
                      validator: (value) {
                        if (value == null || value.isEmpty) return 'Required';
                        final parsed = int.tryParse(value);
                        if (parsed == null || parsed < 0) return 'Invalid';
                        return null;
                      },
                      onChanged: (value) {
                        final parsed = int.tryParse(value);
                        if (parsed != null) _maxDomains = parsed;
                      },
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: TextFormField(
                      initialValue: _maxTenants.toString(),
                      decoration: InputDecoration(
                        labelText: 'Max Tenants',
                        helperText: _tier == 'agency' ? '0 = Unlimited' : null,
                        border: const OutlineInputBorder(),
                      ),
                      keyboardType: TextInputType.number,
                      validator: (value) {
                        if (value == null || value.isEmpty) return 'Required';
                        final parsed = int.tryParse(value);
                        if (parsed == null || parsed < 0) return 'Invalid';
                        return null;
                      },
                      onChanged: (value) {
                        final parsed = int.tryParse(value);
                        if (parsed != null) _maxTenants = parsed;
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // API access checkbox
              CheckboxListTile(
                title: const Text('API Access'),
                subtitle: const Text('Allow REST API access'),
                value: _apiAccess,
                onChanged: (value) => setState(() => _apiAccess = value ?? false),
                controlAffinity: ListTileControlAffinity.leading,
                contentPadding: EdgeInsets.zero,
              ),
              const SizedBox(height: 16),

              // Status dropdown
              DropdownButtonFormField<String>(
                initialValue: _status,
                decoration: const InputDecoration(
                  labelText: 'Status',
                  border: OutlineInputBorder(),
                ),
                items: const [
                  DropdownMenuItem(value: 'active', child: Text('Active')),
                  DropdownMenuItem(value: 'expired', child: Text('Expired')),
                  DropdownMenuItem(value: 'revoked', child: Text('Revoked')),
                  DropdownMenuItem(value: 'pending', child: Text('Pending')),
                ],
                onChanged: (value) {
                  if (value != null) setState(() => _status = value);
                },
              ),
              const SizedBox(height: 16),

              // Expiry date
              Row(
                children: [
                  Expanded(
                    child: InputDecorator(
                      decoration: const InputDecoration(
                        labelText: 'Expires At',
                        border: OutlineInputBorder(),
                      ),
                      child: InkWell(
                        onTap: () async {
                          final picked = await showDatePicker(
                            context: context,
                            initialDate: _expiresAt,
                            firstDate: DateTime.now().subtract(const Duration(days: 365)),
                            lastDate: DateTime.now().add(const Duration(days: 3650)),
                          );
                          if (picked != null) {
                            setState(() => _expiresAt = picked);
                          }
                        },
                        child: Text(
                          '${_expiresAt.year}-${_expiresAt.month.toString().padLeft(2, '0')}-${_expiresAt.day.toString().padLeft(2, '0')}',
                          style: theme.textTheme.bodyLarge,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),

              // Quick extend buttons
              Wrap(
                spacing: 8,
                children: [
                  ActionChip(
                    label: const Text('+30 days'),
                    onPressed: () => _extendExpiry(30),
                  ),
                  ActionChip(
                    label: const Text('+90 days'),
                    onPressed: () => _extendExpiry(90),
                  ),
                  ActionChip(
                    label: const Text('+1 year'),
                    onPressed: () => _extendExpiry(365),
                  ),
                ],
              ),
              const SizedBox(height: 24),

              // Actions
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: _isLoading ? null : () => Navigator.pop(context),
                    child: const Text('Cancel'),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton(
                    onPressed: _isLoading ? null : _save,
                    child: _isLoading
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('Save Changes'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
