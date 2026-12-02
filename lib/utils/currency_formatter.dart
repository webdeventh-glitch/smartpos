import 'package:intl/intl.dart';
import '../models/business_settings.dart';
import '../services/localization_service.dart';
import 'amount_in_words.dart';

/// Utility for formatting currency and large numeric values with comma separators
/// and human-readable localized words (no Lakh/Million abbreviations).
class CurrencyFormatter {
  static final NumberFormat _commaDecimalFmt =
      NumberFormat('#,##0.00', 'en_US');
  static final NumberFormat _commaIntFmt = NumberFormat('#,##0', 'en_US');

  /// Formats an amount with standard thousand separators, honoring active
  /// [BusinessSettings.currencyPrecision] and [BusinessSettings.currencyPlacement]
  /// when available (e.g. `Rs 1,100,000.00` or `1,100.000 OMR`).
  static String exact(
    double amount, {
    String currency = '',
    BusinessSettings? settings,
  }) {
    final active = settings ?? PosLocalization.currentSettings;
    final prec = (active?.currencyPrecision ?? 2).clamp(0, 4);
    final placement =
        (active?.currencyPlacement ?? 'before').trim().toLowerCase();
    final sign = amount < 0 ? '-' : '';
    final abs = amount.abs();
    final String formatted;
    if (prec == 2) {
      formatted = _commaDecimalFmt.format(abs);
    } else if (prec == 0) {
      formatted = _commaIntFmt.format(abs);
    } else {
      formatted = NumberFormat('#,##0.${'0' * prec}', 'en_US').format(abs);
    }
    if (currency.isEmpty) return '$sign$formatted';
    if (placement == 'after') {
      return '$sign$formatted ${currency.trim()}';
    }
    final needsSpace = !currency.endsWith(' ') &&
        currency.length > 1 &&
        !const {'\$', '€', '£', '¥', '₹', '₨'}.contains(currency);
    final prefix = needsSpace ? '$currency ' : currency;
    return '$sign$prefix$formatted';
  }

  /// Formats any numeric value with thousand separators and fixed decimals
  /// (e.g. `1,250.50`).
  static String number(num value, {int decimals = 2}) {
    final d = decimals.clamp(0, 4);
    if (d == 0) return _commaIntFmt.format(value);
    if (d == 2) return _commaDecimalFmt.format(value);
    return NumberFormat('#,##0.${'0' * d}', 'en_US').format(value);
  }

  /// Formats an integer/quantity with commas (e.g. `1,250`).
  static String count(num value) {
    return _commaIntFmt.format(value);
  }

  /// Formats amounts with clear comma separators (e.g. `Rs 5,610,000.00`)
  /// instead of abbreviated Lakh/Million labels.
  static String compact(
    double amount, {
    String currency = '',
    BusinessSettings? settings,
  }) {
    return exact(amount, currency: currency, settings: settings);
  }

  /// Formats as exact comma-separated currency.
  static String withCompactHint(
    double amount, {
    String currency = '',
    BusinessSettings? settings,
  }) {
    return exact(amount, currency: currency, settings: settings);
  }

  /// Converts [amount] into words in [languageCode] (e.g. `Ten Thousand` or `دس ہزار`).
  static String inWords(double amount, {String languageCode = 'en'}) {
    return AmountInWords.convert(amount, languageCode: languageCode);
  }

  /// Converts [amount] into words using the secondary language when enabled,
  /// otherwise the primary language.
  static String inActiveWords(double amount, {BusinessSettings? settings}) {
    final active = settings ?? PosLocalization.currentSettings;
    final lang = (active != null && active.hasEffectiveSecondaryLanguage)
        ? active.secondaryLanguage
        : (active?.activePrimaryLanguage ?? 'en');
    return AmountInWords.convert(amount, languageCode: lang);
  }
}
