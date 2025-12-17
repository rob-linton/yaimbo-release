import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../providers/raw_browser_provider.dart';
import '../../../providers/auth_provider.dart';
import '../../theme/app_theme.dart';
import '../../widgets/confirmation_dialog.dart';

/// Raw key browser screen for super-admin access to Redis
class RawKeyBrowserScreen extends ConsumerStatefulWidget {
  const RawKeyBrowserScreen({super.key});

  @override
  ConsumerState<RawKeyBrowserScreen> createState() => _RawKeyBrowserScreenState();
}

class _RawKeyBrowserScreenState extends ConsumerState<RawKeyBrowserScreen> {
  final _searchController = TextEditingController(text: 'fh:*');
  final _commandController = TextEditingController();
  final _editController = TextEditingController();
  final _pubsubChannelController = TextEditingController(text: 'fh:routes:updates');
  final _pubsubMessageController = TextEditingController(text: '{"action": "reload_all"}');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(rawBrowserProvider.notifier).searchKeys('fh:*');
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    _commandController.dispose();
    _editController.dispose();
    _pubsubChannelController.dispose();
    _pubsubMessageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    // Only super-admin can access this screen
    if (!authState.isSuperAdmin) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.lock,
              size: 64,
              color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
            ),
            const SizedBox(height: 16),
            Text(
              'Super-Admin Access Required',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 8),
            Text(
              'This feature is only available to super-administrators.',
              style: TextStyle(
                color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
              ),
            ),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header with warning
          _buildHeader(isDark),
          const SizedBox(height: 24),

          // Main content
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Key browser panel
                SizedBox(
                  width: 350,
                  child: _buildKeyBrowserPanel(isDark),
                ),
                const SizedBox(width: 24),

                // Key detail / Command panel
                Expanded(
                  child: _buildDetailPanel(isDark),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHeader(bool isDark) {
    return Row(
      children: [
        Icon(
          Icons.storage,
          size: 32,
          color: Theme.of(context).colorScheme.primary,
        ),
        const SizedBox(width: 12),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Raw Key Browser',
              style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
            ),
            Text(
              'Direct Redis access - Use with caution',
              style: TextStyle(
                color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
              ),
            ),
          ],
        ),
        const Spacer(),
        // Warning banner
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          decoration: BoxDecoration(
            color: AppTheme.warning.withAlpha(25),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: AppTheme.warning.withAlpha(100)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.warning_amber, color: AppTheme.warning, size: 20),
              const SizedBox(width: 8),
              Text(
                'Changes are immediate and may affect running proxies',
                style: TextStyle(
                  color: AppTheme.warning,
                  fontWeight: FontWeight.w500,
                  fontSize: 13,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildKeyBrowserPanel(bool isDark) {
    final state = ref.watch(rawBrowserProvider);

    return Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Search bar
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _searchController,
                    decoration: InputDecoration(
                      hintText: 'Key pattern (e.g., fh:tenant:*)',
                      prefixIcon: const Icon(Icons.search, size: 20),
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 12,
                      ),
                    ),
                    onSubmitted: (value) {
                      ref.read(rawBrowserProvider.notifier).searchKeys(value);
                    },
                  ),
                ),
                const SizedBox(width: 8),
                IconButton(
                  icon: const Icon(Icons.search),
                  onPressed: () {
                    ref.read(rawBrowserProvider.notifier).searchKeys(
                          _searchController.text,
                        );
                  },
                  tooltip: 'Search',
                ),
              ],
            ),
          ),

          const Divider(height: 1),

          // Key count
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                Text(
                  '${state.keys.length} keys',
                  style: TextStyle(
                    fontSize: 12,
                    color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                  ),
                ),
                const Spacer(),
                if (state.isLoading)
                  SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
              ],
            ),
          ),

          // Key list
          Expanded(
            child: state.isLoading && state.keys.isEmpty
                ? Center(child: CircularProgressIndicator())
                : state.keys.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.key_off,
                              size: 48,
                              color: isDark
                                  ? AppTheme.darkTextSecondary
                                  : AppTheme.lightTextSecondary,
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'No keys found',
                              style: TextStyle(
                                color: isDark
                                    ? AppTheme.darkTextSecondary
                                    : AppTheme.lightTextSecondary,
                              ),
                            ),
                          ],
                        ),
                      )
                    : ListView.builder(
                        itemCount: state.keys.length,
                        itemBuilder: (context, index) {
                          final key = state.keys[index];
                          final isSelected = key == state.selectedKey;

                          return ListTile(
                            dense: true,
                            selected: isSelected,
                            selectedTileColor: Theme.of(context)
                                .colorScheme
                                .primary
                                .withAlpha(25),
                            leading: Icon(
                              _getKeyIcon(key),
                              size: 18,
                              color: isSelected
                                  ? Theme.of(context).colorScheme.primary
                                  : isDark
                                      ? AppTheme.darkTextSecondary
                                      : AppTheme.lightTextSecondary,
                            ),
                            title: Text(
                              key,
                              style: TextStyle(
                                fontSize: 13,
                                fontFamily: 'JetBrains Mono, monospace',
                                fontWeight:
                                    isSelected ? FontWeight.w600 : FontWeight.normal,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                            onTap: () {
                              ref.read(rawBrowserProvider.notifier).loadKey(key);
                            },
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }

  Widget _buildDetailPanel(bool isDark) {
    final state = ref.watch(rawBrowserProvider);

    return Column(
      children: [
        // Key detail card
        Expanded(
          flex: 2,
          child: Card(
            child: state.selectedKey == null
                ? Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.touch_app,
                          size: 48,
                          color: isDark
                              ? AppTheme.darkTextSecondary
                              : AppTheme.lightTextSecondary,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Select a key to view its value',
                          style: TextStyle(
                            color: isDark
                                ? AppTheme.darkTextSecondary
                                : AppTheme.lightTextSecondary,
                          ),
                        ),
                      ],
                    ),
                  )
                : _buildKeyDetail(isDark, state),
          ),
        ),

        const SizedBox(height: 16),

        // Bottom row with command and pubsub panels
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Command panel
              Expanded(child: _buildCommandPanel(isDark, state)),
              const SizedBox(width: 16),
              // Pub/Sub panel
              Expanded(child: _buildPubSubPanel(isDark, state)),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildCommandPanel(bool isDark, RawBrowserState state) {
    return
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.terminal,
                      size: 20,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Raw Command',
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                    ),
                    const Spacer(),
                    TextButton.icon(
                      icon: const Icon(Icons.clear_all, size: 18),
                      label: const Text('Clear History'),
                      onPressed: state.commandHistory.isEmpty
                          ? null
                          : () {
                              ref.read(rawBrowserProvider.notifier).clearHistory();
                            },
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _commandController,
                        decoration: InputDecoration(
                          hintText: 'Enter Redis command (e.g., INFO, KEYS fh:*)',
                          prefixIcon: const Icon(Icons.chevron_right, size: 20),
                          isDense: true,
                        ),
                        style: TextStyle(
                          fontFamily: 'JetBrains Mono, monospace',
                          fontSize: 13,
                        ),
                        onSubmitted: (value) => _executeCommand(),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: _executeCommand,
                      child: const Text('Execute'),
                    ),
                  ],
                ),
                if (state.commandHistory.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Container(
                    height: 150,
                    decoration: BoxDecoration(
                      color: isDark ? Colors.black26 : Colors.grey[100],
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: ListView.builder(
                      padding: const EdgeInsets.all(12),
                      itemCount: state.commandHistory.length,
                      itemBuilder: (context, index) {
                        final cmd = state.commandHistory[index];
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Icon(
                                    cmd.isSuccess ? Icons.check_circle : Icons.error,
                                    size: 14,
                                    color: cmd.isSuccess
                                        ? AppTheme.success
                                        : AppTheme.error,
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      '> ${cmd.command}',
                                      style: TextStyle(
                                        fontFamily: 'JetBrains Mono, monospace',
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold,
                                        color: isDark ? Colors.white : Colors.black87,
                                      ),
                                    ),
                                  ),
                                  Text(
                                    _formatTime(cmd.timestamp),
                                    style: TextStyle(
                                      fontSize: 10,
                                      color: isDark
                                          ? AppTheme.darkTextSecondary
                                          : AppTheme.lightTextSecondary,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                cmd.displayResult,
                                style: TextStyle(
                                  fontFamily: 'JetBrains Mono, monospace',
                                  fontSize: 11,
                                  color: cmd.isSuccess
                                      ? (isDark ? Colors.white70 : Colors.black54)
                                      : AppTheme.error,
                                ),
                                maxLines: 5,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
  }

  Widget _buildPubSubPanel(bool isDark, RawBrowserState state) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.rss_feed,
                  size: 20,
                  color: AppTheme.warning,
                ),
                const SizedBox(width: 8),
                Text(
                  'Pub/Sub',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                const Spacer(),
                TextButton.icon(
                  icon: const Icon(Icons.clear_all, size: 18),
                  label: const Text('Clear'),
                  onPressed: state.publishHistory.isEmpty
                      ? null
                      : () {
                          ref.read(rawBrowserProvider.notifier).clearPublishHistory();
                        },
                ),
              ],
            ),
            const SizedBox(height: 12),
            // Channel dropdown
            DropdownButtonFormField<String>(
              initialValue: _pubsubChannelController.text,
              decoration: InputDecoration(
                labelText: 'Channel',
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              ),
              items: const [
                DropdownMenuItem(value: 'fh:routes:updates', child: Text('fh:routes:updates')),
                DropdownMenuItem(value: 'fh:config:updates', child: Text('fh:config:updates')),
                DropdownMenuItem(value: 'fh:tenant:updates', child: Text('fh:tenant:updates')),
              ],
              onChanged: (value) {
                if (value != null) {
                  _pubsubChannelController.text = value;
                }
              },
            ),
            const SizedBox(height: 8),
            // Message input
            TextField(
              controller: _pubsubMessageController,
              decoration: InputDecoration(
                labelText: 'Message (JSON)',
                isDense: true,
              ),
              style: TextStyle(
                fontFamily: 'JetBrains Mono, monospace',
                fontSize: 13,
              ),
              maxLines: 2,
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _publishMessage,
                icon: const Icon(Icons.send, size: 18),
                label: const Text('Publish'),
              ),
            ),
            if (state.publishHistory.isNotEmpty) ...[
              const SizedBox(height: 16),
              Container(
                height: 100,
                decoration: BoxDecoration(
                  color: isDark ? Colors.black26 : Colors.grey[100],
                  borderRadius: BorderRadius.circular(8),
                ),
                child: ListView.builder(
                  padding: const EdgeInsets.all(8),
                  itemCount: state.publishHistory.length,
                  itemBuilder: (context, index) {
                    final pub = state.publishHistory[index];
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Row(
                        children: [
                          Icon(
                            pub.success ? Icons.check_circle : Icons.error,
                            size: 14,
                            color: pub.success ? AppTheme.success : AppTheme.error,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              pub.channel,
                              style: TextStyle(
                                fontFamily: 'JetBrains Mono, monospace',
                                fontSize: 11,
                                color: isDark ? Colors.white70 : Colors.black54,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          Text(
                            _formatTime(pub.timestamp),
                            style: TextStyle(
                              fontSize: 10,
                              color: isDark
                                  ? AppTheme.darkTextSecondary
                                  : AppTheme.lightTextSecondary,
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _publishMessage() async {
    final channel = _pubsubChannelController.text.trim();
    if (channel.isEmpty) return;

    Map<String, dynamic> message;
    try {
      message = jsonDecode(_pubsubMessageController.text) as Map<String, dynamic>;
    } catch (_) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Invalid JSON message'),
          backgroundColor: AppTheme.error,
        ),
      );
      return;
    }

    final success = await ref.read(rawBrowserProvider.notifier).publishMessage(channel, message);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(success ? 'Message published to $channel' : 'Failed to publish'),
          backgroundColor: success ? AppTheme.success : AppTheme.error,
        ),
      );
    }
  }

  Widget _buildKeyDetail(bool isDark, RawBrowserState state) {
    final keyData = state.selectedKeyData;

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Key header
          Row(
            children: [
              Icon(
                _getKeyIcon(state.selectedKey!),
                color: Theme.of(context).colorScheme.primary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      state.selectedKey!,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                            fontFamily: 'JetBrains Mono, monospace',
                          ),
                    ),
                    if (keyData != null)
                      Text(
                        'Type: ${keyData.type}${keyData.ttl != null ? ' | TTL: ${keyData.ttl}s' : ' | No expiry'}',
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
              // Actions
              IconButton(
                icon: const Icon(Icons.copy, size: 20),
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: state.selectedKey!));
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Key copied to clipboard')),
                  );
                },
                tooltip: 'Copy key name',
              ),
              IconButton(
                icon: const Icon(Icons.refresh, size: 20),
                onPressed: () {
                  ref.read(rawBrowserProvider.notifier).loadKey(state.selectedKey!);
                },
                tooltip: 'Refresh',
              ),
              IconButton(
                icon: Icon(Icons.delete, size: 20, color: AppTheme.error),
                onPressed: () => _confirmDelete(state.selectedKey!),
                tooltip: 'Delete key',
              ),
            ],
          ),

          const SizedBox(height: 16),
          const Divider(),
          const SizedBox(height: 16),

          // Value display
          Expanded(
            child: state.isLoadingKey
                ? const Center(child: CircularProgressIndicator())
                : keyData == null
                    ? const Center(child: Text('Loading...'))
                    : _buildValueDisplay(isDark, keyData),
          ),
        ],
      ),
    );
  }

  Widget _buildValueDisplay(bool isDark, RedisKey keyData) {
    if (keyData.value == null) {
      return Center(
        child: Text(
          '(nil)',
          style: TextStyle(
            fontStyle: FontStyle.italic,
            color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
          ),
        ),
      );
    }

    // For complex types, show structured view
    if (keyData.type == 'hash' && keyData.value is Map) {
      return _buildHashView(isDark, keyData.value as Map);
    }

    if (keyData.type == 'list' && keyData.value is List) {
      return _buildListView(isDark, keyData.value as List);
    }

    if (keyData.type == 'set' && keyData.value is List) {
      return _buildSetView(isDark, keyData.value as List);
    }

    if (keyData.type == 'zset' && keyData.value is List) {
      return _buildZSetView(isDark, keyData.value as List);
    }

    // String type - show editable text
    return _buildStringView(isDark, keyData);
  }

  Widget _buildStringView(bool isDark, RedisKey keyData) {
    final value = keyData.value.toString();
    final isJson = _isJson(value);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              'Value',
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
            ),
            if (isJson) ...[
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: AppTheme.info.withAlpha(25),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  'JSON',
                  style: TextStyle(
                    fontSize: 10,
                    color: AppTheme.info,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
            const Spacer(),
            IconButton(
              icon: const Icon(Icons.copy, size: 18),
              onPressed: () {
                Clipboard.setData(ClipboardData(text: value));
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Value copied to clipboard')),
                );
              },
              tooltip: 'Copy value',
            ),
          ],
        ),
        const SizedBox(height: 8),
        Expanded(
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: isDark ? Colors.black26 : Colors.grey[100],
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: isDark ? AppTheme.darkBorder : AppTheme.lightBorder,
              ),
            ),
            child: SingleChildScrollView(
              child: SelectableText(
                isJson ? _formatJson(value) : value,
                style: TextStyle(
                  fontFamily: 'JetBrains Mono, monospace',
                  fontSize: 12,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildHashView(bool isDark, Map hash) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Hash Fields (${hash.length})',
          style: Theme.of(context).textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.bold,
              ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: ListView.builder(
            itemCount: hash.length,
            itemBuilder: (context, index) {
              final entry = hash.entries.elementAt(index);
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 150,
                      child: Text(
                        entry.key.toString(),
                        style: TextStyle(
                          fontFamily: 'JetBrains Mono, monospace',
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                      ),
                    ),
                    Expanded(
                      child: Text(
                        entry.value.toString(),
                        style: TextStyle(
                          fontFamily: 'JetBrains Mono, monospace',
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildListView(bool isDark, List list) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'List Items (${list.length})',
          style: Theme.of(context).textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.bold,
              ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: ListView.builder(
            itemCount: list.length,
            itemBuilder: (context, index) {
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 40,
                      child: Text(
                        '[$index]',
                        style: TextStyle(
                          fontFamily: 'JetBrains Mono, monospace',
                          fontSize: 12,
                          color: isDark
                              ? AppTheme.darkTextSecondary
                              : AppTheme.lightTextSecondary,
                        ),
                      ),
                    ),
                    Expanded(
                      child: Text(
                        list[index].toString(),
                        style: TextStyle(
                          fontFamily: 'JetBrains Mono, monospace',
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildSetView(bool isDark, List members) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Set Members (${members.length})',
          style: Theme.of(context).textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.bold,
              ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: members.map((member) {
              return Chip(
                label: Text(
                  member.toString(),
                  style: TextStyle(
                    fontFamily: 'JetBrains Mono, monospace',
                    fontSize: 12,
                  ),
                ),
              );
            }).toList(),
          ),
        ),
      ],
    );
  }

  Widget _buildZSetView(bool isDark, List items) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Sorted Set (${items.length ~/ 2} members)',
          style: Theme.of(context).textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.bold,
              ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: ListView.builder(
            itemCount: items.length ~/ 2,
            itemBuilder: (context, index) {
              final member = items[index * 2];
              final score = items[index * 2 + 1];
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  children: [
                    Container(
                      width: 60,
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.primary.withAlpha(25),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        score.toString(),
                        style: TextStyle(
                          fontFamily: 'JetBrains Mono, monospace',
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        member.toString(),
                        style: TextStyle(
                          fontFamily: 'JetBrains Mono, monospace',
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  void _executeCommand() {
    final command = _commandController.text.trim();
    if (command.isEmpty) return;

    ref.read(rawBrowserProvider.notifier).executeCommand(command);
    _commandController.clear();
  }

  Future<void> _confirmDelete(String key) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => ConfirmationDialog(
        title: 'Delete Key',
        message: 'Are you sure you want to delete this key?\n\n$key\n\nThis action cannot be undone.',
        confirmText: 'Delete',
        isDestructive: true,
      ),
    );

    if (confirmed == true) {
      final success = await ref.read(rawBrowserProvider.notifier).deleteKey(key);
      if (success && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Key deleted')),
        );
      }
    }
  }

  IconData _getKeyIcon(String key) {
    if (key.contains(':routes')) return Icons.alt_route;
    if (key.contains(':domains')) return Icons.dns;
    if (key.contains(':config')) return Icons.settings;
    if (key.contains(':quota')) return Icons.speed;
    if (key.contains(':apikeys')) return Icons.key;
    if (key.contains(':metrics')) return Icons.analytics;
    if (key.contains(':tenant')) return Icons.business;
    if (key.contains(':password')) return Icons.lock;
    if (key.contains(':enabled')) return Icons.toggle_on;
    return Icons.data_object;
  }

  bool _isJson(String value) {
    try {
      final trimmed = value.trim();
      if ((trimmed.startsWith('{') && trimmed.endsWith('}')) ||
          (trimmed.startsWith('[') && trimmed.endsWith(']'))) {
        return true;
      }
    } catch (_) {}
    return false;
  }

  String _formatJson(String value) {
    try {
      final decoded = const JsonDecoder().convert(value);
      return const JsonEncoder.withIndent('  ').convert(decoded);
    } catch (_) {
      return value;
    }
  }

  String _formatTime(DateTime time) {
    final now = DateTime.now();
    final diff = now.difference(time);
    if (diff.inSeconds < 60) return '${diff.inSeconds}s ago';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    return '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';
  }
}
