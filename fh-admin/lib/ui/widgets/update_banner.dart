import 'dart:html' as html;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/auth_provider.dart';
import '../../providers/version_provider.dart';
import '../theme/app_theme.dart';

/// Banner widget that displays when a new version is available
class UpdateBanner extends ConsumerStatefulWidget {
  const UpdateBanner({super.key});

  @override
  ConsumerState<UpdateBanner> createState() => _UpdateBannerState();
}

class _UpdateBannerState extends ConsumerState<UpdateBanner> {
  bool _showInstructions = false;

  @override
  void initState() {
    super.initState();
    // Check for updates on init (for super-admins only)
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final authState = ref.read(authProvider);
      if (authState.isSuperAdmin) {
        ref.read(versionProvider.notifier).checkForUpdates();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authProvider);
    if (!authState.isSuperAdmin) return const SizedBox.shrink();

    final versionState = ref.watch(versionProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    // Don't show if loading or no update
    if (versionState.isLoading) return const SizedBox.shrink();
    if (!versionState.shouldShowBanner) return const SizedBox.shrink();

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: AppTheme.info.withAlpha(25),
            border: Border(
              bottom: BorderSide(color: AppTheme.info.withAlpha(50)),
            ),
          ),
          child: Row(
            children: [
              const Icon(
                Icons.system_update,
                color: AppTheme.info,
                size: 20,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Update Available',
                      style: TextStyle(
                        color: isDark ? AppTheme.darkText : AppTheme.lightText,
                        fontWeight: FontWeight.w600,
                        fontSize: 14,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Version ${versionState.latestVersion} is available (current: ${versionState.currentVersion})',
                      style: TextStyle(
                        color: isDark
                            ? AppTheme.darkTextSecondary
                            : AppTheme.lightTextSecondary,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
              TextButton(
                onPressed: () {
                  setState(() => _showInstructions = !_showInstructions);
                },
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      'Update',
                      style: TextStyle(
                        color: AppTheme.info,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    Icon(
                      _showInstructions
                          ? Icons.expand_less
                          : Icons.expand_more,
                      color: AppTheme.info,
                      size: 18,
                    ),
                  ],
                ),
              ),
              IconButton(
                icon: Icon(
                  Icons.close,
                  size: 18,
                  color: isDark
                      ? AppTheme.darkTextSecondary
                      : AppTheme.lightTextSecondary,
                ),
                onPressed: () {
                  ref.read(versionProvider.notifier).dismissUpdate();
                },
                tooltip: 'Dismiss',
                constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                padding: EdgeInsets.zero,
              ),
            ],
          ),
        ),

        // Collapsible update instructions
        if (_showInstructions)
          _UpdateInstructions(
            dockerImage: versionState.dockerImage ?? 'yaimbo/all-in-one',
            releaseNotesUrl: versionState.releaseNotesUrl,
          ),
      ],
    );
  }
}

class _UpdateInstructions extends StatelessWidget {
  final String dockerImage;
  final String? releaseNotesUrl;

  const _UpdateInstructions({
    required this.dockerImage,
    this.releaseNotesUrl,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    const commands = '''
# Pull the latest images
docker compose pull

# Stop and restart with new images
docker compose down
docker compose up -d''';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? AppTheme.darkSurface : AppTheme.lightSurface,
        border: Border(
          bottom: BorderSide(
            color: isDark ? AppTheme.darkBorder : AppTheme.lightBorder,
          ),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Update Instructions',
            style: TextStyle(
              color: isDark ? AppTheme.darkText : AppTheme.lightText,
              fontWeight: FontWeight.w600,
              fontSize: 14,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'Run these commands on your server:',
            style: TextStyle(
              color: isDark
                  ? AppTheme.darkTextSecondary
                  : AppTheme.lightTextSecondary,
              fontSize: 13,
            ),
          ),
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1E1E1E) : const Color(0xFFF5F5F5),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: isDark ? AppTheme.darkBorder : AppTheme.lightBorder,
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: SelectableText(
                    commands,
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 13,
                      color: isDark ? AppTheme.darkText : AppTheme.lightText,
                    ),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.copy, size: 18),
                  onPressed: () {
                    Clipboard.setData(const ClipboardData(text: commands));
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Copied to clipboard'),
                        duration: Duration(seconds: 2),
                      ),
                    );
                  },
                  tooltip: 'Copy to clipboard',
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (releaseNotesUrl != null)
            InkWell(
              onTap: () {
                html.window.open(releaseNotesUrl!, '_blank');
              },
              child: const Text(
                'View release notes',
                style: TextStyle(
                  color: AppTheme.info,
                  fontSize: 13,
                  decoration: TextDecoration.underline,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
