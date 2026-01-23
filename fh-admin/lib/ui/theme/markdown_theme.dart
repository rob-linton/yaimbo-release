import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:google_fonts/google_fonts.dart';

import 'app_theme.dart';

/// Markdown styling configuration for light and dark themes.
class MarkdownTheme {
  /// Build markdown stylesheet for the given theme brightness.
  static MarkdownStyleSheet buildStyleSheet(BuildContext context, bool isDark) {
    final textColor = isDark ? AppTheme.darkText : AppTheme.lightText;
    final secondaryColor =
        isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary;
    final codeBackgroundColor =
        isDark ? const Color(0xFF1E1E1E) : const Color(0xFFF5F5F5);
    final codeBorderColor = isDark ? AppTheme.darkBorder : AppTheme.lightBorder;
    final linkColor = Theme.of(context).colorScheme.primary;
    final blockquoteColor = isDark ? AppTheme.darkBorder : AppTheme.lightBorder;

    return MarkdownStyleSheet(
      // Paragraph text
      p: GoogleFonts.inter(
        fontSize: 14,
        color: textColor,
        height: 1.6,
      ),

      // Headers
      h1: GoogleFonts.inter(
        fontSize: 24,
        fontWeight: FontWeight.bold,
        color: textColor,
        height: 1.4,
      ),
      h2: GoogleFonts.inter(
        fontSize: 20,
        fontWeight: FontWeight.bold,
        color: textColor,
        height: 1.4,
      ),
      h3: GoogleFonts.inter(
        fontSize: 18,
        fontWeight: FontWeight.w600,
        color: textColor,
        height: 1.4,
      ),
      h4: GoogleFonts.inter(
        fontSize: 16,
        fontWeight: FontWeight.w600,
        color: textColor,
        height: 1.4,
      ),
      h5: GoogleFonts.inter(
        fontSize: 14,
        fontWeight: FontWeight.w600,
        color: textColor,
        height: 1.4,
      ),
      h6: GoogleFonts.inter(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: secondaryColor,
        height: 1.4,
      ),

      // Emphasis
      em: const TextStyle(fontStyle: FontStyle.italic),
      strong: const TextStyle(fontWeight: FontWeight.bold),
      del: const TextStyle(decoration: TextDecoration.lineThrough),

      // Links
      a: TextStyle(
        color: linkColor,
        decoration: TextDecoration.underline,
      ),

      // Inline code
      code: GoogleFonts.jetBrainsMono(
        fontSize: 13,
        color: textColor,
        backgroundColor: codeBackgroundColor,
      ),

      // Code blocks
      codeblockDecoration: BoxDecoration(
        color: codeBackgroundColor,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: codeBorderColor),
      ),
      codeblockPadding: const EdgeInsets.all(12),

      // Blockquotes
      blockquote: GoogleFonts.inter(
        fontSize: 14,
        color: secondaryColor,
        fontStyle: FontStyle.italic,
        height: 1.6,
      ),
      blockquoteDecoration: BoxDecoration(
        border: Border(
          left: BorderSide(
            color: blockquoteColor,
            width: 4,
          ),
        ),
      ),
      blockquotePadding: const EdgeInsets.only(left: 16),

      // Lists
      listBullet: GoogleFonts.inter(
        fontSize: 14,
        color: textColor,
      ),
      listIndent: 24,

      // Horizontal rule
      horizontalRuleDecoration: BoxDecoration(
        border: Border(
          top: BorderSide(
            color: isDark ? AppTheme.darkBorder : AppTheme.lightBorder,
            width: 1,
          ),
        ),
      ),

      // Tables
      tableHead: GoogleFonts.inter(
        fontWeight: FontWeight.bold,
        color: textColor,
      ),
      tableBody: GoogleFonts.inter(
        color: textColor,
      ),
      tableBorder: TableBorder.all(
        color: isDark ? AppTheme.darkBorder : AppTheme.lightBorder,
        width: 1,
      ),
      tableColumnWidth: const IntrinsicColumnWidth(),
      tableCellsPadding: const EdgeInsets.all(8),
    );
  }

  /// Build stylesheet variant for user messages (white text on primary bg).
  static MarkdownStyleSheet buildUserStyleSheet(BuildContext context) {
    const textColor = Colors.white;
    final codeBackgroundColor = Colors.white.withAlpha(30);

    return MarkdownStyleSheet(
      p: GoogleFonts.inter(
        fontSize: 14,
        color: textColor,
        height: 1.6,
      ),
      h1: GoogleFonts.inter(
          fontSize: 24, fontWeight: FontWeight.bold, color: textColor),
      h2: GoogleFonts.inter(
          fontSize: 20, fontWeight: FontWeight.bold, color: textColor),
      h3: GoogleFonts.inter(
          fontSize: 18, fontWeight: FontWeight.w600, color: textColor),
      h4: GoogleFonts.inter(
          fontSize: 16, fontWeight: FontWeight.w600, color: textColor),
      h5: GoogleFonts.inter(
          fontSize: 14, fontWeight: FontWeight.w600, color: textColor),
      h6: GoogleFonts.inter(
          fontSize: 12, fontWeight: FontWeight.w600, color: textColor),
      em: const TextStyle(fontStyle: FontStyle.italic, color: textColor),
      strong: const TextStyle(fontWeight: FontWeight.bold, color: textColor),
      a: const TextStyle(color: Colors.white, decoration: TextDecoration.underline),
      code: GoogleFonts.jetBrainsMono(
        fontSize: 13,
        color: textColor,
        backgroundColor: codeBackgroundColor,
      ),
      codeblockDecoration: BoxDecoration(
        color: codeBackgroundColor,
        borderRadius: BorderRadius.circular(8),
      ),
      codeblockPadding: const EdgeInsets.all(12),
      blockquote: GoogleFonts.inter(
        fontSize: 14,
        color: Colors.white.withAlpha(200),
        fontStyle: FontStyle.italic,
      ),
      blockquoteDecoration: BoxDecoration(
        border:
            Border(left: BorderSide(color: Colors.white.withAlpha(100), width: 4)),
      ),
      listBullet: GoogleFonts.inter(fontSize: 14, color: textColor),
    );
  }
}
