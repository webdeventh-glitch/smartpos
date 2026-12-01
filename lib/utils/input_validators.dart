import 'package:flutter/services.dart';

/// Shared input formatters and form validators for numeric, contact, and auth fields.
class InputValidators {
  InputValidators._();

  static final RegExp _decimalPattern = RegExp(r'^\d*\.?\d*$');
  static final RegExp _emailPattern =
      RegExp(r'^[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}$');
  static final RegExp _usernamePattern = RegExp(r'^[A-Za-z0-9_.\-]{3,32}$');

  /// Allows only non-negative decimal numbers with at most one decimal point.
  static final TextInputFormatter decimalFormatter =
      TextInputFormatter.withFunction((oldValue, newValue) {
    final text = newValue.text;
    if (text.isEmpty || _decimalPattern.hasMatch(text)) {
      return newValue;
    }
    return oldValue;
  });

  /// Allows only digits (0-9).
  static final TextInputFormatter integerFormatter =
      FilteringTextInputFormatter.digitsOnly;

  /// Allows valid phone characters only: digits, +, -, space, parentheses.
  static final TextInputFormatter phoneFormatter =
      FilteringTextInputFormatter.allow(RegExp(r'[0-9+\-\s()]'));

  /// Disallows whitespace in email addresses.
  static final TextInputFormatter noWhitespaceFormatter =
      FilteringTextInputFormatter.deny(RegExp(r'\s'));

  /// Allows valid username characters only (no spaces).
  static final TextInputFormatter usernameFormatter =
      FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9_.\-]'));

  static List<TextInputFormatter> get decimalFormatters => [decimalFormatter];

  static List<TextInputFormatter> get integerFormatters => [integerFormatter];

  static List<TextInputFormatter> get phoneFormatters => [phoneFormatter];

  static List<TextInputFormatter> get emailFormatters =>
      [noWhitespaceFormatter];

  static List<TextInputFormatter> get usernameFormatters => [usernameFormatter];

  /// Validates an optional or required non-negative decimal number.
  static String? nonNegativeDecimal(
    String? val, {
    bool required = false,
    String label = 'Value',
  }) {
    final trimmed = val?.trim() ?? '';
    if (trimmed.isEmpty) {
      return required ? '$label is required' : null;
    }
    final parsed = double.tryParse(trimmed);
    if (parsed == null || parsed < 0) {
      return 'Must be a valid number >= 0';
    }
    return null;
  }

  /// Validates a required strictly positive decimal number (> 0).
  static String? positiveDecimal(
    String? val, {
    String label = 'Value',
  }) {
    final trimmed = val?.trim() ?? '';
    if (trimmed.isEmpty) {
      return '$label is required';
    }
    final parsed = double.tryParse(trimmed);
    if (parsed == null || parsed <= 0) {
      return 'Must be > 0';
    }
    return null;
  }

  /// Validates an email address (blocks spaces and malformed domains).
  static String? email(
    String? val, {
    bool required = false,
  }) {
    final trimmed = val?.trim() ?? '';
    if (trimmed.isEmpty) {
      return required ? 'Email address is required' : null;
    }
    if (trimmed.contains(RegExp(r'\s')) || !_emailPattern.hasMatch(trimmed)) {
      return 'Enter a valid email (e.g. name@domain.com)';
    }
    return null;
  }

  /// Validates a phone / mobile number (digits only with optional + - spaces; 7-15 digits).
  static String? phone(
    String? val, {
    bool required = false,
  }) {
    final trimmed = val?.trim() ?? '';
    if (trimmed.isEmpty) {
      return required ? 'Phone number is required' : null;
    }
    if (RegExp(r'[^0-9+\-\s()]').hasMatch(trimmed)) {
      return 'Phone number can only contain digits and + - ( )';
    }
    final digits = trimmed.replaceAll(RegExp(r'\D'), '');
    if (digits.length < 7 || digits.length > 15) {
      return 'Enter a valid phone number (7-15 digits)';
    }
    return null;
  }

  /// Validates a login username (3-32 chars, no spaces).
  static String? username(String? val) {
    final trimmed = val?.trim() ?? '';
    if (trimmed.isEmpty) return 'Username is required';
    if (!_usernamePattern.hasMatch(trimmed)) {
      return '3-32 chars (letters, numbers, . _ - only)';
    }
    return null;
  }
}
