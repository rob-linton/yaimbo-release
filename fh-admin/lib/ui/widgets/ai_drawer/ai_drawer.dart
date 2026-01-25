import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../providers/ai_drawer_provider.dart';
import '../../../providers/screen_context_provider.dart';
import '../../../providers/auth_provider.dart';
import '../../theme/app_theme.dart';
import 'drawer_chat_area.dart';
import 'drawer_actions_panel.dart';
import 'drawer_input_bar.dart';
import 'drawer_context_bar.dart';

/// Right-side AI Assistant drawer that provides context-aware help.
/// Accessible from any screen via the FAB button.
class AiDrawer extends ConsumerStatefulWidget {
  const AiDrawer({super.key});

  @override
  ConsumerState<AiDrawer> createState() => _AiDrawerState();
}

class _AiDrawerState extends ConsumerState<AiDrawer>
    with SingleTickerProviderStateMixin {
  late AnimationController _animationController;
  late Animation<double> _slideAnimation;
  late Animation<double> _fadeAnimation;

  @override
  void initState() {
    super.initState();
    _animationController = AnimationController(
      duration: const Duration(milliseconds: 250),
      vsync: this,
    );

    _slideAnimation = Tween<double>(
      begin: 1.0,
      end: 0.0,
    ).animate(CurvedAnimation(
      parent: _animationController,
      curve: Curves.easeOutCubic,
    ));

    _fadeAnimation = Tween<double>(
      begin: 0.0,
      end: 1.0,
    ).animate(CurvedAnimation(
      parent: _animationController,
      curve: Curves.easeOut,
    ));
  }

  @override
  void dispose() {
    _animationController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final drawerState = ref.watch(aiDrawerProvider);
    final screenContext = ref.watch(screenContextProvider);
    final authState = ref.watch(authProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    // Animate based on drawer state
    if (drawerState.isOpen) {
      _animationController.forward().then((_) {
        ref.read(aiDrawerProvider.notifier).animationComplete();
      });
    } else {
      _animationController.reverse().then((_) {
        ref.read(aiDrawerProvider.notifier).animationComplete();
      });
    }

    // Don't render anything if closed and animation complete
    if (!drawerState.isOpen && !drawerState.isAnimating && _animationController.value == 0) {
      return const SizedBox.shrink();
    }

    // Determine which tenant to use for AI operations
    final tenantId = screenContext?.tenantId ??
                     (authState.isSuperAdmin ? null : authState.tenantId);

    return AnimatedBuilder(
      animation: _animationController,
      builder: (context, child) {
        return Transform.translate(
          offset: Offset(drawerState.width * _slideAnimation.value, 0),
          child: Opacity(
            opacity: _fadeAnimation.value,
            child: child,
          ),
        );
      },
      child: Container(
        width: drawerState.width,
        decoration: BoxDecoration(
          color: isDark ? AppTheme.darkSurface : AppTheme.lightSurface,
          border: Border(
            left: BorderSide(
              color: isDark ? AppTheme.darkBorder : AppTheme.lightBorder,
            ),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withAlpha(30),
              blurRadius: 16,
              offset: const Offset(-4, 0),
            ),
          ],
        ),
        child: Column(
          children: [
            // Header
            _buildHeader(context, isDark),

            // Context bar (shows current screen context)
            if (screenContext != null)
              DrawerContextBar(context: screenContext, isDark: isDark),

            // Chat area (scrollable messages)
            Expanded(
              child: tenantId != null
                  ? DrawerChatArea(tenantId: tenantId, isDark: isDark)
                  : _buildNoTenantMessage(isDark),
            ),

            // Actions panel (between chat and input)
            if (tenantId != null)
              DrawerActionsPanel(tenantId: tenantId, isDark: isDark),

            // Input bar
            if (tenantId != null)
              DrawerInputBar(
                tenantId: tenantId,
                screenContext: screenContext,
                isDark: isDark,
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context, bool isDark) {
    return Container(
      height: 56,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: isDark ? AppTheme.darkCard : AppTheme.lightCard,
        border: Border(
          bottom: BorderSide(
            color: isDark ? AppTheme.darkBorder : AppTheme.lightBorder,
          ),
        ),
      ),
      child: Row(
        children: [
          Icon(
            Icons.auto_awesome,
            color: Theme.of(context).colorScheme.primary,
            size: 24,
          ),
          const SizedBox(width: 12),
          Text(
            'AI Assistant',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: isDark ? AppTheme.darkText : AppTheme.lightText,
            ),
          ),
          const Spacer(),
          IconButton(
            icon: const Icon(Icons.close, size: 20),
            onPressed: () {
              ref.read(aiDrawerProvider.notifier).close();
            },
            tooltip: 'Close',
            style: IconButton.styleFrom(
              foregroundColor: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildNoTenantMessage(bool isDark) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.info_outline,
              size: 48,
              color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
            ),
            const SizedBox(height: 16),
            Text(
              'Select a Tenant',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w500,
                color: isDark ? AppTheme.darkText : AppTheme.lightText,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Navigate to a tenant-specific page or select a tenant from the dropdown to use the AI Assistant.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
