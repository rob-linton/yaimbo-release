import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../theme/markdown_theme.dart';
import 'code_block_builder.dart';

/// A markdown widget that supports text selection where possible.
///
/// Note: flutter_markdown doesn't support full text selection across
/// all elements. This widget wraps content in SelectionArea for
/// partial selection support on compatible widgets.
class SelectableMarkdown extends StatelessWidget {
  final String data;
  final bool isDark;
  final bool isUserMessage;
  final bool shrinkWrap;

  const SelectableMarkdown({
    super.key,
    required this.data,
    required this.isDark,
    this.isUserMessage = false,
    this.shrinkWrap = true,
  });

  @override
  Widget build(BuildContext context) {
    final styleSheet = isUserMessage
        ? MarkdownTheme.buildUserStyleSheet(context)
        : MarkdownTheme.buildStyleSheet(context, isDark);

    return SelectionArea(
      child: MarkdownBody(
        data: data,
        styleSheet: styleSheet,
        shrinkWrap: shrinkWrap,
        selectable: true,
        onTapLink: (text, href, title) => _handleLinkTap(href),
        builders: {
          'code': CodeBlockBuilder(
            isDark: isDark,
            isUserMessage: isUserMessage,
          ),
        },
      ),
    );
  }

  void _handleLinkTap(String? href) async {
    if (href == null) return;
    final uri = Uri.tryParse(href);
    if (uri != null && await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }
}
