import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:markdown/markdown.dart' as md;

import '../../theme/app_theme.dart';

/// Custom code block builder with copy button.
class CodeBlockBuilder extends MarkdownElementBuilder {
  final bool isDark;
  final bool isUserMessage;

  CodeBlockBuilder({
    required this.isDark,
    this.isUserMessage = false,
  });

  @override
  Widget? visitElementAfter(md.Element element, TextStyle? preferredStyle) {
    // Extract language from info string (e.g., ```dart)
    String? language;
    final className = element.attributes['class'];
    if (className != null && className.startsWith('language-')) {
      language = className.substring(9);
    }

    final code = element.textContent.trimRight();

    return _CodeBlockWidget(
      code: code,
      language: language,
      isDark: isDark,
      isUserMessage: isUserMessage,
    );
  }
}

class _CodeBlockWidget extends StatefulWidget {
  final String code;
  final String? language;
  final bool isDark;
  final bool isUserMessage;

  const _CodeBlockWidget({
    required this.code,
    this.language,
    required this.isDark,
    required this.isUserMessage,
  });

  @override
  State<_CodeBlockWidget> createState() => _CodeBlockWidgetState();
}

class _CodeBlockWidgetState extends State<_CodeBlockWidget> {
  bool _copied = false;

  void _copyToClipboard() {
    Clipboard.setData(ClipboardData(text: widget.code));
    setState(() => _copied = true);
    Future.delayed(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final backgroundColor = widget.isUserMessage
        ? Colors.white.withAlpha(30)
        : (widget.isDark ? const Color(0xFF1E1E1E) : const Color(0xFFF5F5F5));
    final borderColor = widget.isUserMessage
        ? Colors.white.withAlpha(50)
        : (widget.isDark ? AppTheme.darkBorder : AppTheme.lightBorder);
    final headerColor = widget.isUserMessage
        ? Colors.white.withAlpha(20)
        : (widget.isDark ? const Color(0xFF2D2D2D) : const Color(0xFFE8E8E8));
    final textColor = widget.isUserMessage
        ? Colors.white
        : (widget.isDark ? AppTheme.darkText : AppTheme.lightText);
    final secondaryTextColor = widget.isUserMessage
        ? Colors.white.withAlpha(180)
        : (widget.isDark
            ? AppTheme.darkTextSecondary
            : AppTheme.lightTextSecondary);

    // Determine if code is too long (needs scroll)
    final lines = widget.code.split('\n');
    final needsScroll = lines.length > 20;

    return Container(
      margin: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header with language label and copy button
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: headerColor,
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(7)),
            ),
            child: Row(
              children: [
                if (widget.language != null) ...[
                  Text(
                    widget.language!,
                    style: GoogleFonts.jetBrainsMono(
                      fontSize: 12,
                      color: secondaryTextColor,
                    ),
                  ),
                ],
                const Spacer(),
                InkWell(
                  onTap: _copyToClipboard,
                  borderRadius: BorderRadius.circular(4),
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          _copied ? Icons.check : Icons.copy,
                          size: 14,
                          color: _copied ? AppTheme.success : secondaryTextColor,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          _copied ? 'Copied!' : 'Copy',
                          style: TextStyle(
                            fontSize: 12,
                            color:
                                _copied ? AppTheme.success : secondaryTextColor,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          // Code content
          ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: needsScroll ? 400 : double.infinity,
            ),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(12),
              child: SelectableText(
                widget.code,
                style: GoogleFonts.jetBrainsMono(
                  fontSize: 13,
                  color: textColor,
                  height: 1.5,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
