import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/plan_provider.dart';
import '../theme/app_theme.dart';
import 'confirmation_dialog.dart';

/// Plans Management card widget for Global Settings (Super-Admin only)
class PlansManagementCard extends ConsumerWidget {
  const PlansManagementCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final plansState = ref.watch(plansManagementProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    // Auto-load plans if not loaded yet
    if (!plansState.isLoading && !plansState.hasLoaded && plansState.error == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        ref.read(plansManagementProvider.notifier).loadPlans();
      });
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppTheme.info.withAlpha(25),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(Icons.price_change, color: AppTheme.info, size: 20),
                ),
                const SizedBox(width: 12),
                Text(
                  'Subscription Plans',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                const Spacer(),
                FilledButton.icon(
                  onPressed: plansState.isLoading
                      ? null
                      : () => _showPlanDialog(context, ref, null),
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Create Plan'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Manage subscription plans and their quotas. Plans are assigned to tenants.',
              style: TextStyle(
                fontSize: 13,
                color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
              ),
            ),
            const SizedBox(height: 16),

            if (plansState.error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppTheme.error.withAlpha(25),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.error_outline, color: AppTheme.error, size: 20),
                      const SizedBox(width: 8),
                      Expanded(child: Text(plansState.error!)),
                    ],
                  ),
                ),
              ),

            if (plansState.isLoading && !plansState.hasLoaded)
              const Center(child: CircularProgressIndicator())
            else if (plansState.plans.isEmpty)
              Text(
                'No plans configured',
                style: TextStyle(
                  color: isDark
                      ? AppTheme.darkTextSecondary
                      : AppTheme.lightTextSecondary,
                  fontStyle: FontStyle.italic,
                ),
              )
            else
              _PlansTable(
                plans: plansState.plans,
                isDark: isDark,
                onEdit: (plan) => _showPlanDialog(context, ref, plan),
                onDelete: (plan) => _deletePlan(context, ref, plan),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _showPlanDialog(
    BuildContext context,
    WidgetRef ref,
    PlanDefinition? existingPlan,
  ) async {
    final result = await showDialog<PlanDefinition>(
      context: context,
      builder: (context) => _PlanDialog(plan: existingPlan),
    );

    if (result != null && context.mounted) {
      if (existingPlan == null) {
        // Create new plan
        final created = await ref.read(plansManagementProvider.notifier).createPlan(result);
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(created != null ? 'Plan created' : 'Failed to create plan'),
              backgroundColor: created != null ? AppTheme.success : AppTheme.error,
            ),
          );
        }
      } else {
        // Update existing plan
        final updated = await ref.read(plansManagementProvider.notifier).updatePlan(
              existingPlan.id,
              result.toJson(),
            );
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(updated != null ? 'Plan updated' : 'Failed to update plan'),
              backgroundColor: updated != null ? AppTheme.success : AppTheme.error,
            ),
          );
        }
      }
    }
  }

  Future<void> _deletePlan(BuildContext context, WidgetRef ref, PlanDefinition plan) async {
    final confirmed = await showConfirmationDialog(
      context: context,
      title: 'Delete Plan',
      message: 'Are you sure you want to delete "${plan.name}"?\n\n'
          'This will fail if any tenants are currently using this plan.',
      confirmText: 'Delete',
      isDestructive: true,
    );

    if (confirmed == true) {
      final success = await ref.read(plansManagementProvider.notifier).deletePlan(plan.id);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(success ? 'Plan deleted' : 'Failed to delete plan'),
            backgroundColor: success ? AppTheme.success : AppTheme.error,
          ),
        );
      }
    }
  }
}

class _PlansTable extends StatelessWidget {
  final List<PlanDefinition> plans;
  final bool isDark;
  final Function(PlanDefinition) onEdit;
  final Function(PlanDefinition) onDelete;

  const _PlansTable({
    required this.plans,
    required this.isDark,
    required this.onEdit,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: ConstrainedBox(
            constraints: BoxConstraints(minWidth: constraints.maxWidth),
            child: DataTable(
              headingRowColor: WidgetStateProperty.all(
                isDark ? Colors.white.withAlpha(10) : Colors.black.withAlpha(10),
              ),
              columns: const [
                DataColumn(label: Text('Plan')),
                DataColumn(label: Text('Price')),
                DataColumn(label: Text('Routes')),
                DataColumn(label: Text('Domains')),
                DataColumn(label: Text('RPS')),
                DataColumn(label: Text('API Keys')),
                DataColumn(label: Text('Selectable')),
                DataColumn(label: Text('Actions')),
              ],
        rows: plans.map((plan) {
          return DataRow(
            cells: [
              DataCell(
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      plan.name,
                      style: const TextStyle(fontWeight: FontWeight.w500),
                    ),
                    if (plan.badge != null) ...[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: AppTheme.info.withAlpha(25),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          plan.badge!,
                          style: TextStyle(
                            fontSize: 10,
                            color: AppTheme.info,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              DataCell(Text(plan.formattedPrice)),
              DataCell(Text(_formatQuota(plan.quotas['max_routes']))),
              DataCell(Text(_formatQuota(plan.quotas['max_domains']))),
              DataCell(Text(_formatQuota(plan.quotas['max_rps']))),
              DataCell(Text(_formatQuota(plan.quotas['max_apikeys']))),
              DataCell(
                Icon(
                  plan.selectable ? Icons.check_circle : Icons.cancel,
                  color: plan.selectable ? AppTheme.success : AppTheme.error,
                  size: 18,
                ),
              ),
              DataCell(
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      icon: const Icon(Icons.edit, size: 18),
                      onPressed: () => onEdit(plan),
                      tooltip: 'Edit',
                    ),
                    IconButton(
                      icon: Icon(Icons.delete_outline, color: AppTheme.error, size: 18),
                      onPressed: () => onDelete(plan),
                      tooltip: 'Delete',
                    ),
                  ],
                ),
              ),
            ],
          );
        }).toList(),
            ),
          ),
        );
      },
    );
  }

  String _formatQuota(int? value) {
    if (value == null) return '-';
    if (value == 0) return 'Unlimited';
    return value.toString();
  }
}

class _PlanDialog extends StatefulWidget {
  final PlanDefinition? plan;

  const _PlanDialog({this.plan});

  @override
  State<_PlanDialog> createState() => _PlanDialogState();
}

class _PlanDialogState extends State<_PlanDialog> {
  late final TextEditingController _idController;
  late final TextEditingController _nameController;
  late final TextEditingController _descriptionController;
  late final TextEditingController _priceMonthlyController;
  late final TextEditingController _priceYearlyController;
  late final TextEditingController _displayOrderController;
  late final TextEditingController _badgeController;
  late final TextEditingController _featuresController;

  // Quota controllers
  late final TextEditingController _maxRoutesController;
  late final TextEditingController _maxDomainsController;
  late final TextEditingController _maxRpsController;
  late final TextEditingController _maxApikeysController;
  late final TextEditingController _maxBandwidthController;

  late bool _selectable;

  bool get isEditing => widget.plan != null;

  @override
  void initState() {
    super.initState();
    final plan = widget.plan;

    _idController = TextEditingController(text: plan?.id ?? '');
    _nameController = TextEditingController(text: plan?.name ?? '');
    _descriptionController = TextEditingController(text: plan?.description ?? '');
    _priceMonthlyController = TextEditingController(
      text: plan != null ? (plan.priceMonthly / 100).toStringAsFixed(0) : '',
    );
    _priceYearlyController = TextEditingController(
      text: plan?.priceYearly != null ? (plan!.priceYearly! / 100).toStringAsFixed(0) : '',
    );
    _displayOrderController = TextEditingController(
      text: plan?.displayOrder.toString() ?? '50',
    );
    _badgeController = TextEditingController(text: plan?.badge ?? '');
    _featuresController = TextEditingController(
      text: plan?.features.join('\n') ?? '',
    );

    _maxRoutesController = TextEditingController(
      text: plan?.quotas['max_routes']?.toString() ?? '',
    );
    _maxDomainsController = TextEditingController(
      text: plan?.quotas['max_domains']?.toString() ?? '',
    );
    _maxRpsController = TextEditingController(
      text: plan?.quotas['max_rps']?.toString() ?? '',
    );
    _maxApikeysController = TextEditingController(
      text: plan?.quotas['max_apikeys']?.toString() ?? '',
    );
    _maxBandwidthController = TextEditingController(
      text: plan?.quotas['max_bandwidth']?.toString() ?? '',
    );

    _selectable = plan?.selectable ?? true;
  }

  @override
  void dispose() {
    _idController.dispose();
    _nameController.dispose();
    _descriptionController.dispose();
    _priceMonthlyController.dispose();
    _priceYearlyController.dispose();
    _displayOrderController.dispose();
    _badgeController.dispose();
    _featuresController.dispose();
    _maxRoutesController.dispose();
    _maxDomainsController.dispose();
    _maxRpsController.dispose();
    _maxApikeysController.dispose();
    _maxBandwidthController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(isEditing ? 'Edit Plan' : 'Create Plan'),
      content: SizedBox(
        width: 500,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Basic Info
              Text(
                'Basic Information',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _idController,
                      decoration: const InputDecoration(
                        labelText: 'ID',
                        hintText: 'e.g., pro, enterprise',
                        helperText: 'Lowercase, alphanumeric',
                      ),
                      enabled: !isEditing,
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: TextField(
                      controller: _nameController,
                      decoration: const InputDecoration(
                        labelText: 'Display Name',
                        hintText: 'e.g., Pro, Enterprise',
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _descriptionController,
                decoration: const InputDecoration(
                  labelText: 'Description',
                  hintText: 'Brief description of the plan',
                ),
                maxLines: 2,
              ),
              const SizedBox(height: 24),

              // Pricing
              Text(
                'Pricing',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _priceMonthlyController,
                      decoration: const InputDecoration(
                        labelText: 'Monthly Price (\$)',
                        hintText: '0 = free, -1 = contact',
                      ),
                      keyboardType: TextInputType.number,
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: TextField(
                      controller: _priceYearlyController,
                      decoration: const InputDecoration(
                        labelText: 'Yearly Price (\$)',
                        hintText: 'Optional',
                      ),
                      keyboardType: TextInputType.number,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 24),

              // Quotas
              Text(
                'Quotas (0 = unlimited)',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _maxRoutesController,
                      decoration: const InputDecoration(
                        labelText: 'Max Routes',
                      ),
                      keyboardType: TextInputType.number,
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: TextField(
                      controller: _maxDomainsController,
                      decoration: const InputDecoration(
                        labelText: 'Max Domains',
                      ),
                      keyboardType: TextInputType.number,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _maxRpsController,
                      decoration: const InputDecoration(
                        labelText: 'Max RPS',
                      ),
                      keyboardType: TextInputType.number,
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: TextField(
                      controller: _maxApikeysController,
                      decoration: const InputDecoration(
                        labelText: 'Max API Keys',
                      ),
                      keyboardType: TextInputType.number,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _maxBandwidthController,
                decoration: const InputDecoration(
                  labelText: 'Max Bandwidth (GB)',
                ),
                keyboardType: TextInputType.number,
              ),
              const SizedBox(height: 24),

              // Display Settings
              Text(
                'Display Settings',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _displayOrderController,
                      decoration: const InputDecoration(
                        labelText: 'Display Order',
                        hintText: 'Lower = first',
                      ),
                      keyboardType: TextInputType.number,
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: TextField(
                      controller: _badgeController,
                      decoration: const InputDecoration(
                        labelText: 'Badge',
                        hintText: 'e.g., Popular',
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              SwitchListTile(
                title: const Text('Selectable'),
                subtitle: const Text('Can tenants choose this plan?'),
                value: _selectable,
                onChanged: (value) => setState(() => _selectable = value),
                contentPadding: EdgeInsets.zero,
              ),
              const SizedBox(height: 24),

              // Features
              Text(
                'Features (one per line)',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _featuresController,
                decoration: const InputDecoration(
                  hintText: 'Basic routing\nSSL/TLS termination\nCommunity support',
                  border: OutlineInputBorder(),
                ),
                maxLines: 5,
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _submit,
          child: Text(isEditing ? 'Update' : 'Create'),
        ),
      ],
    );
  }

  void _submit() {
    final id = _idController.text.trim();
    final name = _nameController.text.trim();

    if (!isEditing && id.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('ID is required')),
      );
      return;
    }

    if (name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Name is required')),
      );
      return;
    }

    final priceMonthlyText = _priceMonthlyController.text.trim();
    final priceMonthly = priceMonthlyText.isEmpty
        ? 0
        : (double.tryParse(priceMonthlyText) ?? 0) * 100;

    final priceYearlyText = _priceYearlyController.text.trim();
    final priceYearly = priceYearlyText.isEmpty
        ? null
        : ((double.tryParse(priceYearlyText) ?? 0) * 100).toInt();

    final features = _featuresController.text
        .split('\n')
        .map((f) => f.trim())
        .where((f) => f.isNotEmpty)
        .toList();

    final quotas = <String, int>{};
    if (_maxRoutesController.text.isNotEmpty) {
      quotas['max_routes'] = int.tryParse(_maxRoutesController.text) ?? 0;
    }
    if (_maxDomainsController.text.isNotEmpty) {
      quotas['max_domains'] = int.tryParse(_maxDomainsController.text) ?? 0;
    }
    if (_maxRpsController.text.isNotEmpty) {
      quotas['max_rps'] = int.tryParse(_maxRpsController.text) ?? 0;
    }
    if (_maxApikeysController.text.isNotEmpty) {
      quotas['max_apikeys'] = int.tryParse(_maxApikeysController.text) ?? 0;
    }
    if (_maxBandwidthController.text.isNotEmpty) {
      quotas['max_bandwidth'] = int.tryParse(_maxBandwidthController.text) ?? 0;
    }

    final plan = PlanDefinition(
      id: isEditing ? widget.plan!.id : id,
      name: name,
      description: _descriptionController.text.trim(),
      quotas: quotas,
      priceMonthly: priceMonthly.toInt(),
      priceYearly: priceYearly,
      features: features,
      selectable: _selectable,
      displayOrder: int.tryParse(_displayOrderController.text) ?? 50,
      badge: _badgeController.text.trim().isEmpty ? null : _badgeController.text.trim(),
    );

    Navigator.pop(context, plan);
  }
}
