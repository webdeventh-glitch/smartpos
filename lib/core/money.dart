/// Decimal-safe money helpers. Storage Comparisons and rounding use integer minor units (paisa/cents).
class Money {
  static const maxUnitPrice = 9999999999;
  static const maxTotal = 9000000000000000;
  static const double epsilon = 0.005;

  /// Converts a floating-point monetary value into integer minor units (scale 100)
  /// using deterministic half-up rounding (`+1e-9` nudge to avoid IEEE-754 `.49999999999999` truncation).
  static int toPaisa(double value) {
    if (!value.isFinite) return 0;
    final scaled = value * 100.0;
    return scaled >= 0 ? (scaled + 1e-9).round() : (scaled - 1e-9).round();
  }

  /// Converts integer minor units (paisa/cents) back into a 2-decimal `double`.
  static double fromPaisa(int paisa) => paisa / 100.0;

  /// Half-up rounds [value] to 2 decimal places via integer minor units.
  static double round2(double value) => fromPaisa(toPaisa(value));

  /// Clamps [value] at `0.00` using minor-unit precision (eliminates `-0.00` and sub-cent dust).
  static double clampNonNegative(double value) {
    final p = toPaisa(value);
    return p <= 0 ? 0.0 : fromPaisa(p);
  }

  static int sub(int a, int b) => a - b;

  static int compare(double a, double b) => toPaisa(a).compareTo(toPaisa(b));
  static bool equals(double a, double b) => toPaisa(a) == toPaisa(b);
  static bool isZero(double a) => toPaisa(a) == 0;
  static bool gt(double a, double b) => toPaisa(a) > toPaisa(b);
  static bool gte(double a, double b) => toPaisa(a) >= toPaisa(b);
  static bool lt(double a, double b) => toPaisa(a) < toPaisa(b);
  static bool lte(double a, double b) => toPaisa(a) <= toPaisa(b);

  /// Splits [total] into two exact minor-unit halves whose sum equals `round2(total)`.
  static (double, double) splitHalf(double total) {
    final totalPaisa = toPaisa(total);
    final firstHalf = (totalPaisa + 1) ~/ 2;
    final secondHalf = totalPaisa - firstHalf;
    return (fromPaisa(firstHalf), fromPaisa(secondHalf));
  }

  static int parse(String value) {
    if (!RegExp(r'^\d{1,8}(\.\d{1,2})?$').hasMatch(value)) {
      throw const FormatException('Enter a price with up to 2 decimal places.');
    }
    final parts = value.split('.');
    return int.parse(parts.first) * 100 +
        (parts.length == 1 ? 0 : int.parse(parts.last.padRight(2, '0')));
  }

  static String decimal(int value) {
    final absolute = value.abs();
    return '${value < 0 ? '-' : ''}${absolute ~/ 100}.${(absolute % 100).toString().padLeft(2, '0')}';
  }

  static String format(int value) => 'Rs ${decimal(value)}';

  static int lineTotal(int price, int quantity) {
    if (price < 0 ||
        price > maxUnitPrice ||
        quantity < 1 ||
        quantity > 100000000 ||
        (price != 0 && quantity > maxTotal ~/ price)) {
      throw ArgumentError('Price or quantity exceeds the supported limit.');
    }
    return price * quantity;
  }

  static int add(int total, int amount) {
    if (total < 0 ||
        amount < 0 ||
        amount > maxTotal ||
        total > maxTotal - amount) {
      throw ArgumentError('Document total exceeds the supported limit.');
    }
    return total + amount;
  }
}
