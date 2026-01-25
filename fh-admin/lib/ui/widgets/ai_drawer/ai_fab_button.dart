import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../providers/ai_drawer_provider.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/license_provider.dart';

/// Floating action button to toggle the AI drawer.
/// Only shown for Professional+ tier licenses.
class AiFabButton extends ConsumerWidget {
  const AiFabButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final drawerState = ref.watch(aiDrawerProvider);
    final authState = ref.watch(authProvider);
    final licenseState = ref.watch(licenseProvider);

    // Only show for authenticated users with Professional+ tier
    if (!authState.isAuthenticated) {
      return const SizedBox.shrink();
    }

    // Check license tier (Professional, Business, Agency can use AI)
    final tier = licenseState.tier?.toLowerCase() ?? '';
    final hasAiAccess = tier == 'professional' ||
        tier == 'business' ||
        tier == 'agency';

    if (!hasAiAccess) {
      return const SizedBox.shrink();
    }

    return Positioned(
      right: drawerState.isOpen ? drawerState.width + 16 : 16,
      bottom: 16,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOutCubic,
        child: FloatingActionButton(
          onPressed: () {
            ref.read(aiDrawerProvider.notifier).toggle();
          },
          tooltip: drawerState.isOpen ? 'Close AI Assistant' : 'Open AI Assistant',
          backgroundColor: Theme.of(context).colorScheme.primary,
          foregroundColor: Colors.white,
          elevation: 4,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            child: Icon(
              drawerState.isOpen ? Icons.close : Icons.auto_awesome,
              key: ValueKey(drawerState.isOpen),
            ),
          ),
        ),
      ),
    );
  }
}

/// Alternative: Inline FAB that can be placed in the MainShell layout.
/// Use this if you want to position the FAB relative to the content area.
class AiFabButtonInline extends ConsumerWidget {
  const AiFabButtonInline({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final drawerState = ref.watch(aiDrawerProvider);
    final authState = ref.watch(authProvider);
    final licenseState = ref.watch(licenseProvider);

    // Only show for authenticated users with Professional+ tier
    if (!authState.isAuthenticated) {
      return const SizedBox.shrink();
    }

    // Check license tier (Professional, Business, Agency can use AI)
    final tier = licenseState.tier?.toLowerCase() ?? '';
    final hasAiAccess = tier == 'professional' ||
        tier == 'business' ||
        tier == 'agency';

    if (!hasAiAccess) {
      return const SizedBox.shrink();
    }

    return FloatingActionButton(
      onPressed: () {
        ref.read(aiDrawerProvider.notifier).toggle();
      },
      tooltip: drawerState.isOpen ? 'Close AI Assistant' : 'Open AI Assistant',
      backgroundColor: Theme.of(context).colorScheme.primary,
      foregroundColor: Colors.white,
      elevation: 4,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 200),
        child: Icon(
          drawerState.isOpen ? Icons.close : Icons.auto_awesome,
          key: ValueKey(drawerState.isOpen),
        ),
      ),
    );
  }
}
