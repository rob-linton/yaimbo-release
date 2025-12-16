import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../models/tenant.dart';
import '../../../providers/route_provider.dart';
import '../../theme/app_theme.dart';

class RouteEditorScreen extends ConsumerStatefulWidget {
  final String? tenantId;

  const RouteEditorScreen({super.key, this.tenantId});

  @override
  ConsumerState<RouteEditorScreen> createState() => _RouteEditorScreenState();
}

class _RouteEditorScreenState extends ConsumerState<RouteEditorScreen> {
  final _formKey = GlobalKey<FormState>();
  late TextEditingController _idController;
  late TextEditingController _hostController;
  late TextEditingController _pathPrefixController;
  late TextEditingController _healthCheckPathController;
  late TextEditingController _healthCheckIntervalController;

  @override
  void initState() {
    super.initState();
    final editorState = ref.read(routeEditorProvider);
    _idController = TextEditingController(text: editorState.id);
    _hostController = TextEditingController(text: editorState.host);
    _pathPrefixController = TextEditingController(text: editorState.pathPrefix);
    _healthCheckPathController =
        TextEditingController(text: editorState.healthCheckPath ?? '');
    _healthCheckIntervalController = TextEditingController(
      text: editorState.healthCheckInterval?.toString() ?? '',
    );
  }

  @override
  void dispose() {
    _idController.dispose();
    _hostController.dispose();
    _pathPrefixController.dispose();
    _healthCheckPathController.dispose();
    _healthCheckIntervalController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final editorState = ref.watch(routeEditorProvider);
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
                onPressed: () => context.go('/routes'),
                icon: const Icon(Icons.arrow_back, size: 18),
                label: const Text('Routes'),
              ),
              Icon(
                Icons.chevron_right,
                size: 20,
                color: isDark
                    ? AppTheme.darkTextSecondary
                    : AppTheme.lightTextSecondary,
              ),
              Text(
                editorState.isNew ? 'Create Route' : 'Edit Route',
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
            editorState.isNew ? 'Create New Route' : 'Edit Route',
            style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
          ),
          const SizedBox(height: 8),
          Text(
            'Configure routing rules to direct traffic to your upstream servers',
            style: TextStyle(
              color: isDark
                  ? AppTheme.darkTextSecondary
                  : AppTheme.lightTextSecondary,
            ),
          ),
          const SizedBox(height: 24),

          // Form
          Expanded(
            child: Form(
              key: _formKey,
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Basic Info Card
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Basic Information',
                              style: Theme.of(context)
                                  .textTheme
                                  .titleMedium
                                  ?.copyWith(fontWeight: FontWeight.bold),
                            ),
                            const SizedBox(height: 16),

                            // Route ID
                            TextFormField(
                              controller: _idController,
                              decoration: InputDecoration(
                                labelText: 'Route ID',
                                hintText: 'e.g., api-v1',
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                prefixIcon: const Icon(Icons.tag),
                              ),
                              enabled: editorState.isNew,
                              validator: (value) {
                                if (value == null || value.isEmpty) {
                                  return 'Route ID is required';
                                }
                                if (!RegExp(r'^[a-z0-9-]+$').hasMatch(value)) {
                                  return 'Use lowercase letters, numbers, and hyphens only';
                                }
                                return null;
                              },
                              onChanged: (value) {
                                ref.read(routeEditorProvider.notifier).setId(value);
                              },
                            ),
                            const SizedBox(height: 16),

                            // Host and Path in a row
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: TextFormField(
                                    controller: _hostController,
                                    decoration: InputDecoration(
                                      labelText: 'Host',
                                      hintText: '* or example.com',
                                      border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      prefixIcon: const Icon(Icons.dns),
                                    ),
                                    validator: (value) {
                                      if (value == null || value.isEmpty) {
                                        return 'Host is required';
                                      }
                                      return null;
                                    },
                                    onChanged: (value) {
                                      ref
                                          .read(routeEditorProvider.notifier)
                                          .setHost(value);
                                    },
                                  ),
                                ),
                                const SizedBox(width: 16),
                                Expanded(
                                  child: TextFormField(
                                    controller: _pathPrefixController,
                                    decoration: InputDecoration(
                                      labelText: 'Path Prefix',
                                      hintText: '/',
                                      border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      prefixIcon: const Icon(Icons.folder),
                                    ),
                                    validator: (value) {
                                      if (value == null || value.isEmpty) {
                                        return 'Path prefix is required';
                                      }
                                      if (!value.startsWith('/')) {
                                        return 'Must start with /';
                                      }
                                      return null;
                                    },
                                    onChanged: (value) {
                                      ref
                                          .read(routeEditorProvider.notifier)
                                          .setPathPrefix(value);
                                    },
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 16),

                            // Priority and Enabled
                            Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Priority: ${editorState.priority}',
                                        style: Theme.of(context).textTheme.labelMedium,
                                      ),
                                      const SizedBox(height: 8),
                                      Slider(
                                        value: editorState.priority.toDouble(),
                                        min: 0,
                                        max: 1000,
                                        divisions: 100,
                                        label: editorState.priority.toString(),
                                        onChanged: (value) {
                                          ref
                                              .read(routeEditorProvider.notifier)
                                              .setPriority(value.toInt());
                                        },
                                      ),
                                      Text(
                                        'Higher priority routes are matched first',
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodySmall
                                            ?.copyWith(
                                              color: isDark
                                                  ? AppTheme.darkTextSecondary
                                                  : AppTheme.lightTextSecondary,
                                            ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 32),
                                Column(
                                  children: [
                                    Text(
                                      'Enabled',
                                      style: Theme.of(context).textTheme.labelMedium,
                                    ),
                                    Switch(
                                      value: editorState.enabled,
                                      onChanged: (value) {
                                        ref
                                            .read(routeEditorProvider.notifier)
                                            .setEnabled(value);
                                      },
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),

                    // Upstreams Card
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Text(
                                  'Upstreams',
                                  style: Theme.of(context)
                                      .textTheme
                                      .titleMedium
                                      ?.copyWith(fontWeight: FontWeight.bold),
                                ),
                                const Spacer(),
                                FilledButton.icon(
                                  onPressed: () => _showAddUpstreamDialog(),
                                  icon: const Icon(Icons.add, size: 18),
                                  label: const Text('Add Upstream'),
                                ),
                              ],
                            ),
                            const SizedBox(height: 16),

                            if (editorState.upstreams.isEmpty)
                              Container(
                                padding: const EdgeInsets.all(24),
                                decoration: BoxDecoration(
                                  color: isDark
                                      ? AppTheme.darkSurface
                                      : Colors.grey.shade100,
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color: isDark
                                        ? AppTheme.darkBorder
                                        : AppTheme.lightBorder,
                                  ),
                                ),
                                child: Center(
                                  child: Column(
                                    children: [
                                      Icon(
                                        Icons.upload_outlined,
                                        size: 32,
                                        color: isDark
                                            ? AppTheme.darkTextSecondary
                                            : AppTheme.lightTextSecondary,
                                      ),
                                      const SizedBox(height: 8),
                                      Text(
                                        'No upstreams configured',
                                        style: TextStyle(
                                          color: isDark
                                              ? AppTheme.darkTextSecondary
                                              : AppTheme.lightTextSecondary,
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        'Add at least one upstream server',
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodySmall
                                            ?.copyWith(
                                              color: isDark
                                                  ? AppTheme.darkTextSecondary
                                                  : AppTheme.lightTextSecondary,
                                            ),
                                      ),
                                    ],
                                  ),
                                ),
                              )
                            else
                              ...editorState.upstreams.asMap().entries.map((entry) {
                                return _UpstreamRow(
                                  index: entry.key,
                                  upstream: entry.value,
                                  isDark: isDark,
                                  onUpdate: (url, weight) {
                                    ref
                                        .read(routeEditorProvider.notifier)
                                        .updateUpstream(entry.key,
                                            url: url, weight: weight);
                                  },
                                  onDelete: () {
                                    ref
                                        .read(routeEditorProvider.notifier)
                                        .removeUpstream(entry.key);
                                  },
                                );
                              }),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),

                    // Health Check Card
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Health Check (Optional)',
                              style: Theme.of(context)
                                  .textTheme
                                  .titleMedium
                                  ?.copyWith(fontWeight: FontWeight.bold),
                            ),
                            const SizedBox(height: 16),
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  flex: 2,
                                  child: TextFormField(
                                    controller: _healthCheckPathController,
                                    decoration: InputDecoration(
                                      labelText: 'Health Check Path',
                                      hintText: '/health',
                                      border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      prefixIcon: const Icon(Icons.favorite),
                                    ),
                                    onChanged: (value) {
                                      ref
                                          .read(routeEditorProvider.notifier)
                                          .setHealthCheckPath(
                                              value.isEmpty ? null : value);
                                    },
                                  ),
                                ),
                                const SizedBox(width: 16),
                                Expanded(
                                  child: TextFormField(
                                    controller: _healthCheckIntervalController,
                                    decoration: InputDecoration(
                                      labelText: 'Interval (seconds)',
                                      hintText: '30',
                                      border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      prefixIcon: const Icon(Icons.timer),
                                    ),
                                    keyboardType: TextInputType.number,
                                    onChanged: (value) {
                                      ref
                                          .read(routeEditorProvider.notifier)
                                          .setHealthCheckInterval(
                                            value.isEmpty
                                                ? null
                                                : int.tryParse(value),
                                          );
                                    },
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 24),

                    // Actions
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        OutlinedButton(
                          onPressed: () {
                            ref.read(routeEditorProvider.notifier).reset();
                            context.go('/routes');
                          },
                          child: const Text('Cancel'),
                        ),
                        const SizedBox(width: 12),
                        FilledButton.icon(
                          onPressed: editorState.isValid ? _saveRoute : null,
                          icon: const Icon(Icons.save),
                          label: Text(editorState.isNew ? 'Create' : 'Save'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _showAddUpstreamDialog() async {
    final urlController = TextEditingController();
    final weightController = TextEditingController(text: '100');
    final formKey = GlobalKey<FormState>();

    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Add Upstream'),
        content: Form(
          key: formKey,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: urlController,
                  decoration: InputDecoration(
                    labelText: 'URL',
                    hintText: 'http://localhost:8080',
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                    prefixIcon: const Icon(Icons.link),
                  ),
                  validator: (value) {
                    if (value == null || value.isEmpty) {
                      return 'URL is required';
                    }
                    if (!value.startsWith('http://') &&
                        !value.startsWith('https://')) {
                      return 'Must be a valid HTTP(S) URL';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: weightController,
                  decoration: InputDecoration(
                    labelText: 'Weight',
                    hintText: '100',
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                    prefixIcon: const Icon(Icons.balance),
                  ),
                  keyboardType: TextInputType.number,
                  validator: (value) {
                    if (value == null || value.isEmpty) {
                      return 'Weight is required';
                    }
                    final weight = int.tryParse(value);
                    if (weight == null || weight < 1 || weight > 100) {
                      return 'Weight must be 1-100';
                    }
                    return null;
                  },
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (formKey.currentState?.validate() ?? false) {
                Navigator.pop(context, true);
              }
            },
            child: const Text('Add'),
          ),
        ],
      ),
    );

    if (result == true) {
      ref.read(routeEditorProvider.notifier).addUpstream(
            urlController.text.trim(),
            weight: int.parse(weightController.text),
          );
    }
  }

  Future<void> _saveRoute() async {
    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }

    final editorState = ref.read(routeEditorProvider);
    final tenantId = widget.tenantId;

    if (tenantId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No tenant selected'),
          backgroundColor: AppTheme.error,
        ),
      );
      return;
    }

    bool success;
    if (editorState.isNew) {
      success = await ref
          .read(routeListProvider(tenantId).notifier)
          .createRoute(editorState.toJson());
    } else {
      success = await ref
          .read(routeListProvider(tenantId).notifier)
          .updateRoute(editorState.id, editorState.toJson());
    }

    if (mounted) {
      if (success) {
        ref.read(routeEditorProvider.notifier).reset();
        context.go('/routes');
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              editorState.isNew ? 'Route created' : 'Route updated',
            ),
            backgroundColor: AppTheme.success,
          ),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Failed to save route'),
            backgroundColor: AppTheme.error,
          ),
        );
      }
    }
  }
}

class _UpstreamRow extends StatelessWidget {
  final int index;
  final Upstream upstream;
  final bool isDark;
  final void Function(String? url, int? weight) onUpdate;
  final VoidCallback onDelete;

  const _UpstreamRow({
    required this.index,
    required this.upstream,
    required this.isDark,
    required this.onUpdate,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isDark ? AppTheme.darkSurface : Colors.grey.shade50,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: isDark ? AppTheme.darkBorder : AppTheme.lightBorder,
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: AppTheme.info.withAlpha(25),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Center(
              child: Text(
                '${index + 1}',
                style: TextStyle(
                  color: AppTheme.info,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            flex: 3,
            child: Text(
              upstream.url,
              style: const TextStyle(fontFamily: 'monospace'),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 12),
          SizedBox(
            width: 120,
            child: Row(
              children: [
                Text(
                  'Weight:',
                  style: TextStyle(
                    color: isDark
                        ? AppTheme.darkTextSecondary
                        : AppTheme.lightTextSecondary,
                    fontSize: 12,
                  ),
                ),
                const SizedBox(width: 4),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: AppTheme.primary.withAlpha(25),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    '${upstream.weight}',
                    style: TextStyle(
                      color: AppTheme.primary,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            icon: Icon(Icons.delete_outline, size: 20, color: AppTheme.error),
            onPressed: onDelete,
            tooltip: 'Remove',
          ),
        ],
      ),
    );
  }
}
