import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/auth_provider.dart';
import '../../services/api_client.dart';
import '../theme/app_theme.dart';

/// Provider for DNS check state
final dnsCheckProvider = StateNotifierProvider.autoDispose
    .family<DnsCheckNotifier, DnsCheckState, String>((ref, domain) {
  return DnsCheckNotifier(ref.watch(apiClientProvider), domain);
});

class DnsCheckState {
  final bool isLoading;
  final bool isChecking;
  final String? serverIp;
  final List<String> resolvedIps;
  final bool isPointingToServer;
  final String? error;
  final String? message;
  final List<String>? steps;

  const DnsCheckState({
    this.isLoading = false,
    this.isChecking = false,
    this.serverIp,
    this.resolvedIps = const [],
    this.isPointingToServer = false,
    this.error,
    this.message,
    this.steps,
  });

  DnsCheckState copyWith({
    bool? isLoading,
    bool? isChecking,
    String? serverIp,
    List<String>? resolvedIps,
    bool? isPointingToServer,
    String? error,
    String? message,
    List<String>? steps,
  }) {
    return DnsCheckState(
      isLoading: isLoading ?? this.isLoading,
      isChecking: isChecking ?? this.isChecking,
      serverIp: serverIp ?? this.serverIp,
      resolvedIps: resolvedIps ?? this.resolvedIps,
      isPointingToServer: isPointingToServer ?? this.isPointingToServer,
      error: error,
      message: message ?? this.message,
      steps: steps ?? this.steps,
    );
  }
}

class DnsCheckNotifier extends StateNotifier<DnsCheckState> {
  final ApiClient _apiClient;
  final String _domain;

  DnsCheckNotifier(this._apiClient, this._domain) : super(const DnsCheckState()) {
    loadInstructions();
  }

  Future<void> loadInstructions() async {
    state = state.copyWith(isLoading: true, error: null);
    try {
      final result = await _apiClient.getDnsInstructions(_domain);
      final instructions = result['instructions'] as Map<String, dynamic>?;
      final steps = (result['steps'] as List<dynamic>?)?.cast<String>();

      state = state.copyWith(
        isLoading: false,
        serverIp: instructions?['value'] as String? ?? result['server_ip'] as String?,
        steps: steps,
      );
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        error: e.toString(),
      );
    }
  }

  Future<void> checkDns() async {
    state = state.copyWith(isChecking: true, error: null);
    try {
      final result = await _apiClient.checkDns(_domain);
      state = state.copyWith(
        isChecking: false,
        resolvedIps: (result['resolved_ips'] as List<dynamic>?)?.cast<String>() ?? [],
        isPointingToServer: result['is_pointing_to_server'] as bool? ?? false,
        serverIp: result['server_ip'] as String?,
        message: result['message'] as String?,
        error: result['error'] as String?,
      );
    } catch (e) {
      state = state.copyWith(
        isChecking: false,
        error: e.toString(),
      );
    }
  }
}

/// A card widget that shows DNS setup instructions for ACME certificate requests
class DnsInstructionsCard extends ConsumerWidget {
  final String domain;
  final VoidCallback? onDnsVerified;

  const DnsInstructionsCard({
    super.key,
    required this.domain,
    this.onDnsVerified,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dnsState = ref.watch(dnsCheckProvider(domain));
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header
            Row(
              children: [
                Icon(
                  Icons.dns_rounded,
                  color: AppTheme.primary,
                  size: 20,
                ),
                const SizedBox(width: 8),
                Text(
                  'DNS Configuration Required',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                ),
              ],
            ),
            const SizedBox(height: 16),

            // Explanation
            Text(
              'To obtain a Let\'s Encrypt certificate, your domain must point to this server. '
              'Add the following DNS record:',
              style: TextStyle(
                color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                fontSize: 14,
              ),
            ),
            const SizedBox(height: 16),

            // DNS Record Box
            if (dnsState.isLoading)
              const Center(child: CircularProgressIndicator())
            else
              _buildDnsRecordBox(context, dnsState, isDark),

            const SizedBox(height: 16),

            // Status indicator
            if (dnsState.message != null || dnsState.error != null)
              _buildStatusIndicator(context, dnsState, isDark),

            const SizedBox(height: 16),

            // Actions
            Row(
              children: [
                OutlinedButton.icon(
                  onPressed: dnsState.isChecking
                      ? null
                      : () => ref.read(dnsCheckProvider(domain).notifier).checkDns(),
                  icon: dnsState.isChecking
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.refresh, size: 18),
                  label: const Text('Verify DNS'),
                ),
                const SizedBox(width: 12),
                if (dnsState.isPointingToServer && onDnsVerified != null)
                  ElevatedButton.icon(
                    onPressed: onDnsVerified,
                    icon: const Icon(Icons.check, size: 18),
                    label: const Text('Continue'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDnsRecordBox(BuildContext context, DnsCheckState state, bool isDark) {
    final serverIp = state.serverIp ?? 'Loading...';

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
          _buildDnsRow(context, 'Type', 'A', isDark),
          const SizedBox(height: 8),
          _buildDnsRow(context, 'Name', domain, isDark),
          const SizedBox(height: 8),
          _buildDnsRow(context, 'Value', serverIp, isDark, copyable: true),
          const SizedBox(height: 8),
          _buildDnsRow(context, 'TTL', '300 (5 minutes)', isDark),
        ],
      ),
    );
  }

  Widget _buildDnsRow(BuildContext context, String label, String value, bool isDark,
      {bool copyable = false}) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 60,
          child: Text(
            label,
            style: TextStyle(
              color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
              fontSize: 13,
            ),
          ),
        ),
        Expanded(
          child: Row(
            children: [
              Flexible(
                child: SelectableText(
                  value,
                  style: TextStyle(
                    color: isDark ? AppTheme.darkText : AppTheme.lightText,
                    fontFamily: 'monospace',
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              if (copyable) ...[
                const SizedBox(width: 8),
                IconButton(
                  icon: const Icon(Icons.copy, size: 16),
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: value));
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Copied to clipboard'),
                        duration: Duration(seconds: 2),
                      ),
                    );
                  },
                  tooltip: 'Copy',
                  constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                  padding: EdgeInsets.zero,
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildStatusIndicator(BuildContext context, DnsCheckState state, bool isDark) {
    final isSuccess = state.isPointingToServer;
    final hasError = state.error != null;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isSuccess
            ? AppTheme.success.withAlpha(25)
            : hasError
                ? AppTheme.error.withAlpha(25)
                : AppTheme.warning.withAlpha(25),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: isSuccess
              ? AppTheme.success.withAlpha(50)
              : hasError
                  ? AppTheme.error.withAlpha(50)
                  : AppTheme.warning.withAlpha(50),
        ),
      ),
      child: Row(
        children: [
          Icon(
            isSuccess
                ? Icons.check_circle
                : hasError
                    ? Icons.error
                    : Icons.warning,
            color: isSuccess
                ? AppTheme.success
                : hasError
                    ? AppTheme.error
                    : AppTheme.warning,
            size: 20,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isSuccess
                      ? 'DNS Verified'
                      : hasError
                          ? 'DNS Check Failed'
                          : 'DNS Not Configured',
                  style: TextStyle(
                    color: isDark ? AppTheme.darkText : AppTheme.lightText,
                    fontWeight: FontWeight.w600,
                    fontSize: 14,
                  ),
                ),
                if (state.message != null || state.error != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    state.error ?? state.message ?? '',
                    style: TextStyle(
                      color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                      fontSize: 13,
                    ),
                  ),
                ],
                if (state.resolvedIps.isNotEmpty && !isSuccess) ...[
                  const SizedBox(height: 4),
                  Text(
                    'Currently resolves to: ${state.resolvedIps.join(", ")}',
                    style: TextStyle(
                      color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                      fontSize: 12,
                      fontFamily: 'monospace',
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
