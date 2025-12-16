import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../providers/auth_provider.dart';
import '../../../providers/config_provider.dart';
import '../../theme/app_theme.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final authState = ref.read(authProvider);
      if (authState.tenantId != null) {
        ref.read(configProvider(authState.tenantId!).notifier).loadConfig();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    if (authState.tenantId == null) {
      return const Center(child: Text('Not logged in as tenant'));
    }

    final tenantId = authState.tenantId!;
    final configState = ref.watch(configProvider(tenantId));

    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Settings',
                      style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Configure load balancer behavior for your tenant',
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: isDark
                                ? AppTheme.darkTextSecondary
                                : AppTheme.lightTextSecondary,
                          ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),

          // Config section
          Expanded(
            child: SingleChildScrollView(
              child: _ConfigSection(
                tenantId: tenantId,
                configState: configState,
                isDark: isDark,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// Config Section Widget
class _ConfigSection extends ConsumerWidget {
  final String tenantId;
  final ConfigState configState;
  final bool isDark;

  const _ConfigSection({
    required this.tenantId,
    required this.configState,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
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
                    color: AppTheme.primary.withAlpha(25),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(Icons.settings, color: AppTheme.primary, size: 20),
                ),
                const SizedBox(width: 12),
                Text(
                  'Load Balancer Config',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                const Spacer(),
                if (configState.isDirty)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Text(
                      'Unsaved changes',
                      style: TextStyle(
                        color: AppTheme.warning,
                        fontSize: 12,
                      ),
                    ),
                  ),
                if (configState.isDirty)
                  FilledButton(
                    onPressed: configState.isLoading
                        ? null
                        : () async {
                            final success = await ref
                                .read(configProvider(tenantId).notifier)
                                .saveConfig();
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(success
                                      ? 'Config saved'
                                      : 'Failed to save config'),
                                  backgroundColor:
                                      success ? AppTheme.success : AppTheme.error,
                                ),
                              );
                            }
                          },
                    child: configState.isLoading
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('Save'),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            if (configState.error != null)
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
                      Expanded(child: Text(configState.error!)),
                    ],
                  ),
                ),
              ),
            if (configState.isLoading && configState.config.isEmpty)
              const Center(child: CircularProgressIndicator())
            else
              ...ConfigState.configFields.values.map((field) {
                final currentValue = configState.config[field.key] ?? '';
                return _ConfigFieldEditor(
                  field: field,
                  value: currentValue,
                  isDark: isDark,
                  onChanged: (value) {
                    ref.read(configProvider(tenantId).notifier).setValue(field.key, value);
                  },
                );
              }),
          ],
        ),
      ),
    );
  }
}

class _ConfigFieldEditor extends StatelessWidget {
  final ConfigField field;
  final String value;
  final bool isDark;
  final ValueChanged<String> onChanged;

  const _ConfigFieldEditor({
    required this.field,
    required this.value,
    required this.isDark,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 2,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  field.label,
                  style: const TextStyle(fontWeight: FontWeight.w500),
                ),
                const SizedBox(height: 4),
                Text(
                  field.description,
                  style: TextStyle(
                    fontSize: 12,
                    color: isDark
                        ? AppTheme.darkTextSecondary
                        : AppTheme.lightTextSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: TextFormField(
              initialValue: value,
              decoration: InputDecoration(
                hintText: field.defaultValue,
                suffixText: field.unit,
                border: const OutlineInputBorder(),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
              ),
              onChanged: onChanged,
              keyboardType: TextInputType.number,
            ),
          ),
        ],
      ),
    );
  }
}
