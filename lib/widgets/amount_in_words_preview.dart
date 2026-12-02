import 'package:flutter/material.dart';
import '../models/business_settings.dart';
import '../services/localization_service.dart';
import '../services/number_to_words_service.dart';
import '../utils/currency_formatter.dart';

/// Displays the live human-readable "Amount in Words" preview beneath any
/// currency input field, along with an instant overpayment warning when the
/// entered amount exceeds [maxAmount].
class AmountInWordsPreview extends StatelessWidget {
  final double amount;
  final double? maxAmount;
  final BusinessSettings? settings;
  final String? currencySymbol;

  const AmountInWordsPreview({
    super.key,
    required this.amount,
    this.maxAmount,
    this.settings,
    this.currencySymbol,
  });

  @override
  Widget build(BuildContext context) {
    if (amount <= 0) return const SizedBox.shrink();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final active = settings ?? PosLocalization.currentSettings;
    final cur = currencySymbol ?? active?.currencySymbol ?? 'Rs';
    final code = active?.currencyCode ?? 'PKR';
    final lang = active?.activePrimaryLanguage ?? 'en';
    final isOverMax = maxAmount != null && amount > (maxAmount! + 0.005);
    final excess = isOverMax ? (amount - maxAmount!) : 0.0;

    final primaryWords = NumberToWordsService.convert(
      amount,
      language: lang,
      currencySymbol: cur,
      currencyCode: code,
    );
    final secondaryWords =
        (active != null && active.hasEffectiveSecondaryLanguage)
            ? NumberToWordsService.convert(
                amount,
                language: active.secondaryLanguage,
                currencySymbol: cur,
                currencyCode: code,
              )
            : '';

    final bgColor = isOverMax
        ? (isDark
            ? const Color(0xFF7F1D1D).withValues(alpha: 0.35)
            : const Color(0xFFFEF2F2))
        : (isDark
            ? const Color(0xFF1E3A8A).withValues(alpha: 0.25)
            : const Color(0xFFEEF2FF));
    final borderColor = isOverMax
        ? const Color(0xFFEF4444).withValues(alpha: 0.65)
        : (isDark
            ? const Color(0xFF3B82F6).withValues(alpha: 0.35)
            : const Color(0xFFC7D2FE));
    final textColor = isOverMax
        ? (isDark ? const Color(0xFFFCA5A5) : const Color(0xFFB91C1C))
        : (isDark ? const Color(0xFFBFDBFE) : const Color(0xFF3730A3));

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: borderColor),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            isOverMax ? Icons.warning_amber_rounded : Icons.spellcheck_rounded,
            size: 16,
            color: textColor,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${CurrencyFormatter.exact(amount, currency: cur, settings: active)} — $primaryWords',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: textColor,
                  ),
                ),
                if (secondaryWords.isNotEmpty &&
                    secondaryWords != primaryWords) ...[
                  const SizedBox(height: 2),
                  Text(
                    secondaryWords,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: textColor.withValues(alpha: 0.9),
                    ),
                  ),
                ],
                if (isOverMax) ...[
                  const SizedBox(height: 3),
                  Text(
                    'Overpayment Warning: Exceeds due (${CurrencyFormatter.exact(maxAmount!, currency: cur, settings: active)}) by ${CurrencyFormatter.exact(excess, currency: cur, settings: active)}!',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: isDark
                          ? const Color(0xFFF87171)
                          : const Color(0xFFDC2626),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
