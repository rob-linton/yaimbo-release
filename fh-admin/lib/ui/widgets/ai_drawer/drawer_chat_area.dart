import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../providers/ai_assistant_provider.dart';
import '../../theme/app_theme.dart';
import '../../screens/ai_assistant/widgets/message_bubble.dart';
import '../../screens/ai_assistant/widgets/thinking_indicator.dart';

/// Scrollable chat message area for the AI drawer.
class DrawerChatArea extends ConsumerStatefulWidget {
  final String tenantId;
  final bool isDark;

  const DrawerChatArea({
    super.key,
    required this.tenantId,
    required this.isDark,
  });

  @override
  ConsumerState<DrawerChatArea> createState() => _DrawerChatAreaState();
}

class _DrawerChatAreaState extends ConsumerState<DrawerChatArea> {
  final ScrollController _scrollController = ScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    if (_scrollController.hasClients) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final aiState = ref.watch(aiAssistantProvider(widget.tenantId));

    // Auto-scroll when new messages arrive
    ref.listen(aiAssistantProvider(widget.tenantId), (previous, next) {
      if (previous != null && next.messages.length > previous.messages.length) {
        _scrollToBottom();
      }
    });

    if (aiState.messages.isEmpty && !aiState.isLoading) {
      return _buildEmptyState();
    }

    return ListView.builder(
      controller: _scrollController,
      padding: const EdgeInsets.all(16),
      itemCount: aiState.messages.length + (aiState.isLoading ? 1 : 0),
      itemBuilder: (context, index) {
        if (index == aiState.messages.length && aiState.isLoading) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: ThinkingIndicator(),
          );
        }

        final message = aiState.messages[index];
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: MessageBubble(
            message: message,
            isDark: widget.isDark,
          ),
        );
      },
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: AppTheme.primary.withAlpha(20),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Icon(
                Icons.auto_awesome,
                size: 32,
                color: AppTheme.primary,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Ask AI for Help',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w500,
                color: widget.isDark ? AppTheme.darkText : AppTheme.lightText,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Ask questions about your WAF configuration, get recommendations for reducing false positives, or request changes.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                color: widget.isDark
                    ? AppTheme.darkTextSecondary
                    : AppTheme.lightTextSecondary,
              ),
            ),
            const SizedBox(height: 16),
            _buildSuggestionChips(),
          ],
        ),
      ),
    );
  }

  Widget _buildSuggestionChips() {
    final suggestions = [
      'Analyze my configuration',
      'Check for false positives',
      'What rules are blocking traffic?',
    ];

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      alignment: WrapAlignment.center,
      children: suggestions.map((suggestion) {
        return ActionChip(
          label: Text(
            suggestion,
            style: const TextStyle(fontSize: 12),
          ),
          onPressed: () {
            ref
                .read(aiAssistantProvider(widget.tenantId).notifier)
                .sendMessage(suggestion);
          },
          backgroundColor: widget.isDark
              ? AppTheme.darkCard
              : AppTheme.lightCard,
        );
      }).toList(),
    );
  }
}
