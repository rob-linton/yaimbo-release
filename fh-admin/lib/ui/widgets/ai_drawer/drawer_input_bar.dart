import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../providers/ai_assistant_provider.dart';
import '../../../providers/screen_context_provider.dart';
import '../../theme/app_theme.dart';

/// Input bar for sending messages to the AI assistant in the drawer.
class DrawerInputBar extends ConsumerStatefulWidget {
  final String tenantId;
  final ScreenContext? screenContext;
  final bool isDark;

  const DrawerInputBar({
    super.key,
    required this.tenantId,
    this.screenContext,
    required this.isDark,
  });

  @override
  ConsumerState<DrawerInputBar> createState() => _DrawerInputBarState();
}

class _DrawerInputBarState extends ConsumerState<DrawerInputBar> {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  bool _isComposing = false;

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _sendMessage() {
    final text = _controller.text.trim();
    if (text.isEmpty) return;

    // Pass screen context for focused AI analysis
    final contextJson = widget.screenContext?.toJson();

    ref
        .read(aiAssistantProvider(widget.tenantId).notifier)
        .sendMessage(text, screenContext: contextJson);

    _controller.clear();
    setState(() => _isComposing = false);
  }

  @override
  Widget build(BuildContext context) {
    final aiState = ref.watch(aiAssistantProvider(widget.tenantId));

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: widget.isDark ? AppTheme.darkCard : AppTheme.lightCard,
        border: Border(
          top: BorderSide(
            color: widget.isDark ? AppTheme.darkBorder : AppTheme.lightBorder,
          ),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Context indicator (if context is available)
          if (widget.screenContext != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  Icon(
                    Icons.link,
                    size: 12,
                    color: widget.isDark
                        ? AppTheme.darkTextSecondary
                        : AppTheme.lightTextSecondary,
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      'Context: ${widget.screenContext!.displayString}',
                      style: TextStyle(
                        fontSize: 11,
                        color: widget.isDark
                            ? AppTheme.darkTextSecondary
                            : AppTheme.lightTextSecondary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),

          // Input row
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              // Model selector (compact)
              _ModelSelector(
                tenantId: widget.tenantId,
                isDark: widget.isDark,
              ),
              const SizedBox(width: 8),

              // Text input
              Expanded(
                child: KeyboardListener(
                  focusNode: FocusNode(),
                  onKeyEvent: (event) {
                    // Submit on Enter (without shift)
                    if (event is KeyDownEvent &&
                        event.logicalKey == LogicalKeyboardKey.enter &&
                        !HardwareKeyboard.instance.isShiftPressed) {
                      _sendMessage();
                    }
                  },
                  child: TextField(
                    controller: _controller,
                    focusNode: _focusNode,
                    minLines: 1,
                    maxLines: 4,
                    enabled: !aiState.isLoading,
                    decoration: InputDecoration(
                      hintText: 'Ask AI for help...',
                      hintStyle: TextStyle(
                        color: widget.isDark
                            ? AppTheme.darkTextSecondary
                            : AppTheme.lightTextSecondary,
                        fontSize: 14,
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      filled: true,
                      fillColor: widget.isDark
                          ? AppTheme.darkBg
                          : AppTheme.lightBg,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                        borderSide: BorderSide(
                          color: widget.isDark
                              ? AppTheme.darkBorder
                              : AppTheme.lightBorder,
                        ),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                        borderSide: BorderSide(
                          color: widget.isDark
                              ? AppTheme.darkBorder
                              : AppTheme.lightBorder,
                        ),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                        borderSide: BorderSide(
                          color: Theme.of(context).colorScheme.primary,
                        ),
                      ),
                    ),
                    style: TextStyle(
                      fontSize: 14,
                      color: widget.isDark
                          ? AppTheme.darkText
                          : AppTheme.lightText,
                    ),
                    onChanged: (text) {
                      setState(() => _isComposing = text.trim().isNotEmpty);
                    },
                  ),
                ),
              ),
              const SizedBox(width: 8),

              // Send button
              IconButton(
                onPressed: (_isComposing && !aiState.isLoading)
                    ? _sendMessage
                    : null,
                icon: aiState.isLoading
                    ? SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                      )
                    : const Icon(Icons.send),
                tooltip: 'Send',
                style: IconButton.styleFrom(
                  backgroundColor: _isComposing
                      ? Theme.of(context).colorScheme.primary
                      : null,
                  foregroundColor: _isComposing
                      ? Colors.white
                      : (widget.isDark
                          ? AppTheme.darkTextSecondary
                          : AppTheme.lightTextSecondary),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Compact model selector dropdown.
class _ModelSelector extends ConsumerWidget {
  final String tenantId;
  final bool isDark;

  const _ModelSelector({
    required this.tenantId,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final aiState = ref.watch(aiAssistantProvider(tenantId));

    return PopupMenuButton<AiModel>(
      tooltip: 'Select model',
      onSelected: (model) {
        ref.read(aiAssistantProvider(tenantId).notifier).setModel(model);
      },
      offset: const Offset(0, -100),
      itemBuilder: (context) => AiModel.availableModels.map((model) {
        final isSelected = model.id == aiState.selectedModel.id;
        return PopupMenuItem<AiModel>(
          value: model,
          child: Row(
            children: [
              Icon(
                isSelected ? Icons.check : Icons.auto_awesome,
                size: 16,
                color: isSelected
                    ? Theme.of(context).colorScheme.primary
                    : null,
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    model.displayName,
                    style: TextStyle(
                      fontWeight:
                          isSelected ? FontWeight.w600 : FontWeight.normal,
                    ),
                  ),
                  Text(
                    model.description,
                    style: TextStyle(
                      fontSize: 11,
                      color: isDark
                          ? AppTheme.darkTextSecondary
                          : AppTheme.lightTextSecondary,
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      }).toList(),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        decoration: BoxDecoration(
          color: isDark ? AppTheme.darkBg : AppTheme.lightBg,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
            color: isDark ? AppTheme.darkBorder : AppTheme.lightBorder,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.auto_awesome,
              size: 14,
              color: isDark
                  ? AppTheme.darkTextSecondary
                  : AppTheme.lightTextSecondary,
            ),
            const SizedBox(width: 4),
            Icon(
              Icons.arrow_drop_down,
              size: 16,
              color: isDark
                  ? AppTheme.darkTextSecondary
                  : AppTheme.lightTextSecondary,
            ),
          ],
        ),
      ),
    );
  }
}
