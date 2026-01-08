import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// A text form field with Material Design floating labels.
///
/// This widget consolidates the redundant Text + TextFormField pattern
/// into a single widget with proper floating label behavior.
class FloatingLabelField extends StatelessWidget {
  const FloatingLabelField({
    super.key,
    required this.label,
    this.controller,
    this.initialValue,
    this.helperText,
    this.hintText,
    this.prefixIcon,
    this.suffixIcon,
    this.suffix,
    this.obscureText = false,
    this.enabled = true,
    this.readOnly = false,
    this.keyboardType,
    this.textInputAction,
    this.validator,
    this.onChanged,
    this.onFieldSubmitted,
    this.textAlign = TextAlign.start,
    this.autofocus = false,
    this.maxLines = 1,
    this.inputFormatters,
  });

  /// The floating label text (floats when focused/filled)
  final String label;

  /// Optional controller
  final TextEditingController? controller;

  /// Initial value (mutually exclusive with controller)
  final String? initialValue;

  /// Helper text shown below the field
  final String? helperText;

  /// Placeholder text shown when empty
  final String? hintText;

  /// Icon shown at start of field
  final IconData? prefixIcon;

  /// Widget shown at end of field
  final Widget? suffixIcon;

  /// Text shown at end of input (e.g., unit like "seconds")
  final String? suffix;

  /// Whether to obscure text (for passwords)
  final bool obscureText;

  /// Whether the field is enabled
  final bool enabled;

  /// Whether the field is read-only
  final bool readOnly;

  /// Keyboard type for the field
  final TextInputType? keyboardType;

  /// Text input action (e.g., next, done)
  final TextInputAction? textInputAction;

  /// Validator function
  final FormFieldValidator<String>? validator;

  /// Callback when text changes
  final ValueChanged<String>? onChanged;

  /// Callback when field is submitted
  final ValueChanged<String>? onFieldSubmitted;

  /// Text alignment within the field
  final TextAlign textAlign;

  /// Whether to autofocus
  final bool autofocus;

  /// Maximum lines
  final int maxLines;

  /// Input formatters
  final List<TextInputFormatter>? inputFormatters;

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: controller,
      initialValue: initialValue,
      decoration: InputDecoration(
        labelText: label,
        helperText: helperText,
        helperMaxLines: 2,
        hintText: hintText,
        prefixIcon: prefixIcon != null ? Icon(prefixIcon) : null,
        suffixIcon: suffixIcon,
        suffixText: suffix,
      ),
      obscureText: obscureText,
      enabled: enabled,
      readOnly: readOnly,
      keyboardType: keyboardType,
      textInputAction: textInputAction,
      validator: validator,
      onChanged: onChanged,
      onFieldSubmitted: onFieldSubmitted,
      textAlign: textAlign,
      autofocus: autofocus,
      maxLines: maxLines,
      inputFormatters: inputFormatters,
    );
  }
}

/// A settings field with floating label, designed for configuration screens.
///
/// Replaces the Row(Icon + Column(title, subtitle) + TextFormField) pattern
/// with a cleaner floating label approach.
class SettingsField extends StatelessWidget {
  const SettingsField({
    super.key,
    required this.label,
    this.helperText,
    this.icon,
    this.controller,
    this.initialValue,
    this.onChanged,
    this.onFieldSubmitted,
    this.suffix,
    this.keyboardType = TextInputType.number,
    this.textAlign = TextAlign.end,
    this.enabled = true,
    this.validator,
    this.inputFormatters,
  });

  /// The floating label text
  final String label;

  /// Helper text shown below the field (replaces subtitle pattern)
  final String? helperText;

  /// Optional icon shown at start of field
  final IconData? icon;

  /// Optional controller
  final TextEditingController? controller;

  /// Initial value (mutually exclusive with controller)
  final String? initialValue;

  /// Callback when text changes
  final ValueChanged<String>? onChanged;

  /// Callback when field is submitted
  final ValueChanged<String>? onFieldSubmitted;

  /// Suffix text (e.g., "seconds", "requests/sec")
  final String? suffix;

  /// Keyboard type (defaults to number)
  final TextInputType keyboardType;

  /// Text alignment (defaults to end for numbers)
  final TextAlign textAlign;

  /// Whether the field is enabled
  final bool enabled;

  /// Validator function
  final FormFieldValidator<String>? validator;

  /// Input formatters
  final List<TextInputFormatter>? inputFormatters;

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: controller,
      initialValue: initialValue,
      decoration: InputDecoration(
        labelText: label,
        helperText: helperText,
        helperMaxLines: 2,
        prefixIcon: icon != null ? Icon(icon) : null,
        suffixText: suffix,
      ),
      keyboardType: keyboardType,
      textAlign: textAlign,
      enabled: enabled,
      onChanged: onChanged,
      onFieldSubmitted: onFieldSubmitted,
      validator: validator,
      inputFormatters: inputFormatters,
    );
  }
}
