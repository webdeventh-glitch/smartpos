import 'package:flutter/services.dart';
import '../services/localization_service.dart';

/// Shared input formatters and localized form validators for numeric, contact,
/// network, date, and auth fields across SmartPOS.
class InputValidators {
  InputValidators._();

  static final RegExp _decimalPattern = RegExp(r'^\d*\.?\d*$');
  static final RegExp _emailPattern =
      RegExp(r'^[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}$');
  static final RegExp _usernamePattern = RegExp(r'^[A-Za-z0-9_.\-]{3,32}$');
  static final RegExp _hostPattern = RegExp(r'^[A-Za-z0-9.\-:_]+$');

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

  /// Validates a required text field with optional minimum length.
  static String? requiredText(
    String? val, {
    String label = 'Field',
    int minLength = 1,
  }) {
    final trimmed = val?.trim() ?? '';
    if (trimmed.isEmpty) {
      return PosLocalization.trParams(
          '{label} is required', {'label': PosLocalization.tr(label)});
    }
    if (trimmed.length < minLength) {
      return PosLocalization.trParams(
        '{label} must be at least {min} characters',
        {'label': PosLocalization.tr(label), 'min': '$minLength'},
      );
    }
    return null;
  }

  /// Validates an optional or required non-negative decimal number.
  static String? nonNegativeDecimal(
    String? val, {
    bool required = false,
    String label = 'Value',
  }) {
    final trimmed = val?.trim() ?? '';
    if (trimmed.isEmpty) {
      return required
          ? PosLocalization.trParams(
              '{label} is required', {'label': PosLocalization.tr(label)})
          : null;
    }
    final parsed = double.tryParse(trimmed);
    if (parsed == null || parsed.isNaN || parsed.isInfinite || parsed < 0) {
      return PosLocalization.tr('Must be a valid number >= 0');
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
      return PosLocalization.trParams(
          '{label} is required', {'label': PosLocalization.tr(label)});
    }
    final parsed = double.tryParse(trimmed);
    if (parsed == null || parsed.isNaN || parsed.isInfinite || parsed <= 0) {
      return PosLocalization.tr('Must be > 0');
    }
    return null;
  }

  /// Validates a strictly positive monetary amount (> 0) with optional upper bound.
  static String? positiveMoney(
    String? val, {
    String label = 'Amount',
    double? max,
  }) {
    final baseErr = positiveDecimal(val, label: label);
    if (baseErr != null) return baseErr;
    final parsed = double.parse(val!.trim());
    if (max != null && parsed > max + 0.005) {
      return PosLocalization.trParams(
        '{label} cannot exceed {max}',
        {
          'label': PosLocalization.tr(label),
          'max': max.toStringAsFixed(2),
        },
      );
    }
    return null;
  }

  /// Validates a percentage in `[0, 100]`.
  static String? percentage(
    String? val, {
    bool required = false,
    String label = 'Percentage',
  }) {
    final trimmed = val?.trim() ?? '';
    if (trimmed.isEmpty) {
      return required
          ? PosLocalization.trParams(
              '{label} is required', {'label': PosLocalization.tr(label)})
          : null;
    }
    final parsed = double.tryParse(trimmed);
    if (parsed == null ||
        parsed.isNaN ||
        parsed.isInfinite ||
        parsed < 0 ||
        parsed > 100) {
      return PosLocalization.tr('Percentage must be between 0 and 100');
    }
    return null;
  }

  /// Validates non-negative stock quantity (`>= 0`).
  static String? nonNegativeStock(
    String? val, {
    bool required = false,
    String label = 'Stock',
  }) {
    return nonNegativeDecimal(val, required: required, label: label);
  }

  /// Validates an integer within `[min, max]`.
  static String? integerInRange(
    String? val, {
    required int min,
    required int max,
    bool required = true,
    String label = 'Value',
  }) {
    final trimmed = val?.trim() ?? '';
    if (trimmed.isEmpty) {
      return required
          ? PosLocalization.trParams(
              '{label} is required', {'label': PosLocalization.tr(label)})
          : null;
    }
    final parsed = int.tryParse(trimmed);
    if (parsed == null || parsed < min || parsed > max) {
      return PosLocalization.trParams(
        '{label} must be between {min} and {max}',
        {
          'label': PosLocalization.tr(label),
          'min': '$min',
          'max': '$max',
        },
      );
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
      return required ? PosLocalization.tr('Email address is required') : null;
    }
    if (trimmed.contains(RegExp(r'\s')) || !_emailPattern.hasMatch(trimmed)) {
      return PosLocalization.tr('Enter a valid email (e.g. name@domain.com)');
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
      return required ? PosLocalization.tr('Phone number is required') : null;
    }
    if (RegExp(r'[^0-9+\-\s()]').hasMatch(trimmed)) {
      return PosLocalization.tr(
          'Phone number can only contain digits and + - ( )');
    }
    final digits = trimmed.replaceAll(RegExp(r'\D'), '');
    if (digits.length < 7 || digits.length > 15) {
      return PosLocalization.tr('Enter a valid phone number (7-15 digits)');
    }
    return null;
  }

  /// Validates a login username (3-32 chars, no spaces).
  static String? username(String? val) {
    final trimmed = val?.trim() ?? '';
    if (trimmed.isEmpty) return PosLocalization.tr('Username is required');
    if (!_usernamePattern.hasMatch(trimmed)) {
      return PosLocalization.tr('3-32 chars (letters, numbers, . _ - only)');
    }
    return null;
  }

  /// Validates a hostname or IPv4/IPv6 address.
  static String? hostOrIp(String? val, {bool required = true}) {
    final trimmed = val?.trim() ?? '';
    if (trimmed.isEmpty) {
      return required ? PosLocalization.tr('Host / IP is required') : null;
    }
    if (!_hostPattern.hasMatch(trimmed)) {
      return PosLocalization.tr('Enter a valid host or IP address');
    }
    return null;
  }

  /// Validates a TCP port number (`1..65535`).
  static String? portNumber(String? val, {bool required = true}) {
    return integerInRange(
      val,
      min: 1,
      max: 65535,
      required: required,
      label: 'Port',
    );
  }

  /// Validates an HTTP/HTTPS URL.
  static String? url(String? val, {bool required = false}) {
    final trimmed = val?.trim() ?? '';
    if (trimmed.isEmpty) {
      return required ? PosLocalization.tr('URL is required') : null;
    }
    final parsed = Uri.tryParse(trimmed);
    if (parsed == null ||
        !parsed.hasScheme ||
        (parsed.scheme != 'http' && parsed.scheme != 'https') ||
        parsed.host.isEmpty) {
      return PosLocalization.tr('Enter a valid http:// or https:// URL');
    }
    return null;
  }

  /// Validates that [start] is on or before [end].
  static String? dateRange(DateTime? start, DateTime? end) {
    if (start == null || end == null) return null;
    if (start.isAfter(end)) {
      return PosLocalization.tr('Start date must be on or before end date');
    }
    return null;
  }

  /// Validates required cheque metadata when payment method is `'cheque'`.
  static String? chequeDetails({
    required String chequeNumber,
    required String bankName,
    String? dueDate,
  }) {
    if (chequeNumber.trim().isEmpty) {
      return PosLocalization.tr('Cheque number is required');
    }
    if (bankName.trim().isEmpty) {
      return PosLocalization.tr('Bank name is required for cheque payments');
    }
    if (dueDate != null && dueDate.trim().isNotEmpty) {
      if (DateTime.tryParse(dueDate.trim()) == null) {
        return PosLocalization.tr('Enter a valid cheque due date (YYYY-MM-DD)');
      }
    }
    return null;
  }
}
