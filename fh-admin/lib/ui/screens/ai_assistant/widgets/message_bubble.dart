import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../providers/ai_assistant_provider.dart';
import '../../../theme/app_theme.dart';
import '../../../widgets/markdown/selectable_markdown.dart';

/// Chat message bubble widget for displaying user and assistant messages.
class MessageBubble extends StatefulWidget {
  final ChatMessage message;
  final bool isDark;

  const MessageBubble({
    super.key,
    required this.message,
    required this.isDark,
  });

  @override
  State<MessageBubble> createState() => _MessageBubbleState();
}

class _MessageBubbleState extends State<MessageBubble> {
  bool _isHovered = false;

  void _copyToClipboard(BuildContext context) {
    Clipboard.setData(ClipboardData(text: widget.message.content));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Copied to clipboard'),
        duration: Duration(seconds: 1),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isUser = widget.message.role == 'user';

    return MouseRegion(
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: Stack(
        children: [
          // Main bubble content
          Align(
            alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: MediaQuery.of(context).size.width * 0.7,
              ),
              child: Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: isUser
                      ? Theme.of(context).colorScheme.primary
                      : (widget.isDark ? AppTheme.darkCard : AppTheme.lightCard),
                  borderRadius: BorderRadius.only(
                    topLeft: const Radius.circular(16),
                    topRight: const Radius.circular(16),
                    bottomLeft: Radius.circular(isUser ? 16 : 4),
                    bottomRight: Radius.circular(isUser ? 4 : 16),
                  ),
                  border: isUser
                      ? null
                      : Border.all(
                          color: widget.isDark
                              ? AppTheme.darkBorder
                              : AppTheme.lightBorder,
                        ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Role indicator and copy button row for assistant messages
                    if (!isUser) ...[
                      Row(
                        children: [
                          Icon(
                            Icons.auto_awesome,
                            size: 16,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            'AI Assistant',
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.primary,
                              fontWeight: FontWeight.w600,
                              fontSize: 12,
                            ),
                          ),
                          const Spacer(),
                          // Copy button for assistant messages
                          if (_isHovered)
                            _buildCopyButton(context, isUser),
                        ],
                      ),
                      const SizedBox(height: 8),
                    ],

                    // Copy button for user messages (top right)
                    if (isUser && _isHovered)
                      Align(
                        alignment: Alignment.topRight,
                        child: _buildCopyButton(context, isUser),
                      ),

                    // Message content with markdown rendering
                    SelectableMarkdown(
                      data: widget.message.content,
                      isDark: widget.isDark,
                      isUserMessage: isUser,
                    ),

                    // Timestamp
                    const SizedBox(height: 8),
                    Text(
                      _formatTimestamp(widget.message.timestamp),
                      style: TextStyle(
                        color: isUser
                            ? Colors.white.withAlpha(180)
                            : (widget.isDark
                                ? AppTheme.darkTextSecondary
                                : AppTheme.lightTextSecondary),
                        fontSize: 11,
                      ),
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

  Widget _buildCopyButton(BuildContext context, bool isUser) {
    return InkWell(
      onTap: () => _copyToClipboard(context),
      borderRadius: BorderRadius.circular(4),
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Icon(
          Icons.copy,
          size: 14,
          color: isUser
              ? Colors.white.withAlpha(200)
              : (widget.isDark
                  ? AppTheme.darkTextSecondary
                  : AppTheme.lightTextSecondary),
        ),
      ),
    );
  }

  String _formatTimestamp(DateTime timestamp) {
    final now = DateTime.now();
    final diff = now.difference(timestamp);

    if (diff.inSeconds < 60) {
      return 'just now';
    } else if (diff.inMinutes < 60) {
      return '${diff.inMinutes}m ago';
    } else if (diff.inHours < 24) {
      return '${diff.inHours}h ago';
    } else {
      return '${timestamp.month}/${timestamp.day} ${timestamp.hour}:${timestamp.minute.toString().padLeft(2, '0')}';
    }
  }
}
