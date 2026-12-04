import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import '../services/localization_service.dart';
import '../services/urdu_keyboard_service.dart';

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

  /// Converts English/Latin words to Title Case (Word Case) while preserving
  /// uppercase acronyms (e.g. `VIP`, `PKR`) and leaving Urdu/Arabic untouched.
  static String toTitleCase(String input) {
    if (input.isEmpty) return input;
    final buf = StringBuffer();
    bool capitalizeNext = true;
    for (int i = 0; i < input.length; i++) {
      final ch = input[i];
      final code = ch.codeUnitAt(0);
      final isLowerAscii = code >= 97 && code <= 122;
      final isUpperAscii = code >= 65 && code <= 90;
      if (isLowerAscii || isUpperAscii) {
        if (capitalizeNext) {
          buf.write(ch.toUpperCase());
          capitalizeNext = false;
        } else {
          buf.write(ch);
        }
      } else {
        buf.write(ch);
        if (ch == ' ' ||
            ch == '-' ||
            ch == '/' ||
            ch == '(' ||
            ch == '.' ||
            ch == '\t') {
          capitalizeNext = true;
        }
      }
    }
    return buf.toString();
  }

  /// Live phonetic Urdu formatter used when Primary Language is Urdu and
  /// Automatic Urdu Typing Keyboard is enabled.
  static final TextInputFormatter urduPhoneticFormatter =
      UrduPhoneticInputFormatter(
    settingsProvider: () => PosLocalization.currentSettings,
  );

  static List<TextInputFormatter> get urduPhoneticFormatters =>
      [urduPhoneticFormatter];

  /// Live input formatter that automatically formats Names & Titles in Word Case
  /// (or types live Phonetic Urdu when Auto Urdu Keyboard is active).
  static final TextInputFormatter titleCaseFormatter =
      TextInputFormatter.withFunction((oldValue, newValue) {
    if (UrduKeyboardService.shouldAutoTypeUrdu(
        PosLocalization.currentSettings)) {
      return urduPhoneticFormatter.formatEditUpdate(oldValue, newValue);
    }
    final formatted = toTitleCase(newValue.text);
    if (formatted == newValue.text) return newValue;
    return newValue.copyWith(
      text: formatted,
      selection: newValue.selection,
      composing: TextRange.empty,
    );
  });

  static List<TextInputFormatter> get titleCaseFormatters =>
      [titleCaseFormatter];

  static List<TextInputFormatter> get decimalFormatters => [decimalFormatter];

  static final NumberFormat _editableIntFmt = NumberFormat('#,##0', 'en_US');
  static final NumberFormat _editableDecFmt = NumberFormat('#,##0.00', 'en_US');

  /// Parses a currency or decimal input string that may contain commas/spaces.
  static double parseAmount(String? raw) {
    if (raw == null) return 0.0;
    final cleaned = raw.replaceAll(',', '').trim();
    final parsed = double.tryParse(cleaned);
    if (parsed == null || !parsed.isFinite) return 0.0;
    return parsed;
  }

  /// Formats a numeric amount with commas for pre-filling editable money inputs.
  static String formatEditableAmount(double amount) {
    if (!amount.isFinite || amount == 0) return '0.00';
    return _editableDecFmt.format(amount);
  }

  /// Live input formatter that inserts thousand-separator commas while typing
  /// (e.g. `5000000` -> `5,000,000`, `5000000.5` -> `5,000,000.5`) while
  /// preserving cursor position accurately.
  static final TextInputFormatter currencyInputFormatter =
      TextInputFormatter.withFunction((oldValue, newValue) {
    final raw = newValue.text;
    if (raw.isEmpty) return newValue;

    // Strip commas and validate allowed decimal characters
    final stripped = raw.replaceAll(',', '');
    if (!RegExp(r'^\d*\.?\d{0,2}$').hasMatch(stripped)) {
      return oldValue;
    }

    // Count how many non-comma digits/dots existed before the cursor
    final cursorPos = newValue.selection.baseOffset.clamp(0, raw.length);
    int nonCommaBeforeCursor = 0;
    for (int i = 0; i < cursorPos; i++) {
      if (raw[i] != ',') nonCommaBeforeCursor++;
    }

    final dotIdx = stripped.indexOf('.');
    final intPart = dotIdx == -1 ? stripped : stripped.substring(0, dotIdx);
    final decPart = dotIdx == -1 ? '' : stripped.substring(dotIdx);

    String formattedInt;
    if (intPart.isEmpty) {
      formattedInt = dotIdx == -1 ? '' : '0';
      if (dotIdx == 0 && cursorPos > 0) {
        // Account for the prepended leading '0' before '.' so typing ".5" produces "0.5"
        nonCommaBeforeCursor++;
      }
    } else {
      final parsedInt = int.tryParse(intPart);
      formattedInt =
          parsedInt != null ? _editableIntFmt.format(parsedInt) : intPart;
    }

    final formatted = '$formattedInt$decPart';

    // Map cursor back to the matching position in the formatted string
    int newCursor = formatted.length;
    int seen = 0;
    for (int i = 0; i < formatted.length; i++) {
      if (seen == nonCommaBeforeCursor) {
        newCursor = i;
        break;
      }
      if (formatted[i] != ',') seen++;
    }
    if (seen < nonCommaBeforeCursor) {
      newCursor = formatted.length;
    }

    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(
        offset: newCursor.clamp(0, formatted.length),
      ),
    );
  });

  static List<TextInputFormatter> get currencyInputFormatters =>
      [currencyInputFormatter];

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
    final trimmed = (val ?? '').replaceAll(',', '').trim();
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
    final trimmed = (val ?? '').replaceAll(',', '').trim();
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
    final parsed = double.parse(val!.replaceAll(',', '').trim());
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

  /// Validates a person, customer, supplier, product, or title name.
  /// Enforces minimum length and requires at least one letter (Latin or Urdu/Arabic).
  static String? personOrTitleName(
    String? val, {
    bool required = true,
    String label = 'Name',
    int minLength = 2,
  }) {
    final trimmed = val?.trim() ?? '';
    if (trimmed.isEmpty) {
      return required
          ? PosLocalization.trParams(
              '{label} is required', {'label': PosLocalization.tr(label)})
          : null;
    }
    if (trimmed.length < minLength) {
      return PosLocalization.trParams(
        '{label} must be at least {min} characters',
        {'label': PosLocalization.tr(label), 'min': '$minLength'},
      );
    }
    if (!RegExp(r'[\p{L}]', unicode: true).hasMatch(trimmed)) {
      return PosLocalization.trParams(
        '{label} must contain letters',
        {'label': PosLocalization.tr(label)},
      );
    }
    return null;
  }

  /// Validates a phone / mobile number (digits only with optional + - spaces; 10-15 digits by default).
  static String? phone(
    String? val, {
    bool required = false,
    int minDigits = 10,
    int maxDigits = 15,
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
    if (digits.length < minDigits || digits.length > maxDigits) {
      return PosLocalization.trParams(
        'Enter a valid phone number ({min}-{max} digits)',
        {'min': '$minDigits', 'max': '$maxDigits'},
      );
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
