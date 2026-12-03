import 'dart:convert';

/// Business Location (Branch / Warehouse) in Smart POS
class BusinessLocation {
  final int? id;
  final String name;
  final String locationId;
  final String landmark;
  final String city;
  final String state;
  final String country;
  final String zipCode;
  final String mobile;
  final String email;
  final String invoiceScheme;
  final bool isActive;

  /// Ultimate POS-style mapping of payment method -> default PaymentAccount id
  /// e.g. {'cash': 1, 'bank_transfer': 2, 'card': 2, 'cheque': 2}
  final Map<String, int?> defaultPaymentAccounts;

  BusinessLocation({
    this.id,
    required this.name,
    this.locationId = 'BL0001',
    this.landmark = '',
    this.city = 'Lahore',
    this.state = 'Punjab',
    this.country = 'Pakistan',
    this.zipCode = '54000',
    this.mobile = '+92 300 0000000',
    this.email = 'branch@smartpos.com',
    this.invoiceScheme = 'INV-',
    this.isActive = true,
    this.defaultPaymentAccounts = const {},
  });

  /// Returns the configured default PaymentAccount ID for [method], or null if unset.
  int? defaultAccountIdForMethod(String method) {
    final key = method.trim().toLowerCase();
    final direct = defaultPaymentAccounts[key];
    if (direct != null && direct > 0) return direct;
    if (key == 'bank') {
      final b = defaultPaymentAccounts['bank_transfer'];
      if (b != null && b > 0) return b;
    }
    return null;
  }

  static Map<String, int?> parseDefaultPaymentAccounts(dynamic raw) {
    if (raw == null) return const {};
    Map<String, dynamic>? decoded;
    if (raw is Map) {
      decoded = Map<String, dynamic>.from(raw);
    } else if (raw is String && raw.trim().isNotEmpty) {
      try {
        final p = jsonDecode(raw);
        if (p is Map) decoded = Map<String, dynamic>.from(p);
      } catch (_) {}
    }
    if (decoded == null || decoded.isEmpty) return const {};
    final out = <String, int?>{};
    decoded.forEach((k, v) {
      final method = k.trim().toLowerCase();
      if (method.isEmpty) return;
      if (v is num) {
        out[method] = v.toInt() > 0 ? v.toInt() : null;
      } else if (v is Map) {
        final acc = v['account'] ?? v['account_id'];
        final isEnabled = v['is_enabled'] != false && v['is_enabled'] != 0;
        if (isEnabled && acc is num && acc.toInt() > 0) {
          out[method] = acc.toInt();
        } else if (isEnabled && acc is String) {
          final parsed = int.tryParse(acc.trim());
          if (parsed != null && parsed > 0) out[method] = parsed;
        }
      } else if (v is String) {
        final parsed = int.tryParse(v.trim());
        if (parsed != null && parsed > 0) out[method] = parsed;
      }
    });
    return out;
  }

  static String encodeDefaultPaymentAccounts(Map<String, int?> map) {
    final payload = <String, dynamic>{};
    map.forEach((method, accountId) {
      final clean = method.trim().toLowerCase();
      if (clean.isEmpty) return;
      if (accountId != null && accountId > 0) {
        payload[clean] = {'is_enabled': true, 'account': accountId};
      }
    });
    return jsonEncode(payload);
  }

  Map<String, dynamic> toMap() => {
        if (id != null) 'id': id,
        'name': name,
        'location_id': locationId,
        'landmark': landmark,
        'city': city,
        'state': state,
        'country': country,
        'zip_code': zipCode,
        'mobile': mobile,
        'email': email,
        'invoice_scheme': invoiceScheme,
        'is_active': isActive ? 1 : 0,
        'default_payment_accounts':
            encodeDefaultPaymentAccounts(defaultPaymentAccounts),
      };

  factory BusinessLocation.fromMap(Map<String, dynamic> map) =>
      BusinessLocation(
        id: map['id'] as int?,
        name: map['name'] as String,
        locationId: map['location_id'] as String? ?? 'BL0001',
        landmark: map['landmark'] as String? ?? '',
        city: map['city'] as String? ?? '',
        state: map['state'] as String? ?? '',
        country: map['country'] as String? ?? '',
        zipCode: map['zip_code'] as String? ?? '',
        mobile: map['mobile'] as String? ?? '',
        email: map['email'] as String? ?? '',
        invoiceScheme: map['invoice_scheme'] as String? ?? 'INV-',
        isActive: (map['is_active'] as int? ?? 1) == 1,
        defaultPaymentAccounts:
            parseDefaultPaymentAccounts(map['default_payment_accounts']),
      );

  BusinessLocation copyWith({
    int? id,
    String? name,
    String? locationId,
    String? landmark,
    String? city,
    String? state,
    String? country,
    String? zipCode,
    String? mobile,
    String? email,
    String? invoiceScheme,
    bool? isActive,
    Map<String, int?>? defaultPaymentAccounts,
  }) {
    return BusinessLocation(
      id: id ?? this.id,
      name: name ?? this.name,
      locationId: locationId ?? this.locationId,
      landmark: landmark ?? this.landmark,
      city: city ?? this.city,
      state: state ?? this.state,
      country: country ?? this.country,
      zipCode: zipCode ?? this.zipCode,
      mobile: mobile ?? this.mobile,
      email: email ?? this.email,
      invoiceScheme: invoiceScheme ?? this.invoiceScheme,
      isActive: isActive ?? this.isActive,
      defaultPaymentAccounts:
          defaultPaymentAccounts ?? this.defaultPaymentAccounts,
    );
  }
}
