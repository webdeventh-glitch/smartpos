import 'package:flutter/material.dart';
import '../../widgets/app_toast.dart';
import '../../models/models.dart';
import '../../services/app_logger.dart';
import '../../services/database_service.dart';
import '../../services/localization_service.dart';
import '../../utils/input_validators.dart';
import '../../widgets/smart_menu_dropdown.dart';

class QuickCustomerDialog extends StatefulWidget {
  final Function(Contact) onCustomerAdded;
  final Contact? customerToEdit;

  const QuickCustomerDialog({
    super.key,
    required this.onCustomerAdded,
    this.customerToEdit,
  });

  @override
  State<QuickCustomerDialog> createState() => _QuickCustomerDialogState();
}

class _QuickCustomerDialogState extends State<QuickCustomerDialog> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _emailController = TextEditingController();
  final _addressController = TextEditingController();
  final _creditLimitController = TextEditingController(text: '1000.00');
  final _openingBalanceController = TextEditingController(text: '0.00');
  List<CustomerGroup> _groups = [];
  int? _selectedGroupId;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    final edit = widget.customerToEdit;
    if (edit != null) {
      _nameController.text = edit.name;
      _phoneController.text = edit.phone;
      _emailController.text = edit.email;
      _addressController.text = edit.address;
      _creditLimitController.text = edit.creditLimit.toStringAsFixed(2);
      if (edit.openingBalance != 0.0) {
        _openingBalanceController.text = edit.openingBalance.toStringAsFixed(2);
      }
      _selectedGroupId = edit.customerGroupId;
    }
    _loadGroups();
  }

  Future<void> _loadGroups() async {
    try {
      final db = await DatabaseService.initialize();
      final list = await db.getCustomerGroups();
      if (mounted) {
        setState(() => _groups = list);
      }
    } catch (e, st) {
      // Keep base retail option selectable if groups fail to load.
      AppLogger.warning(
          'QuickCustomerDialog', 'Failed to load customer groups', e, st);
    }
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _isSaving = true);

    try {
      final db = await DatabaseService.initialize();
      final selectedGroup = _groups
          .where((g) => g.id == _selectedGroupId)
          .cast<CustomerGroup?>()
          .firstOrNull;
      final existing = widget.customerToEdit;

      final openingBal =
          InputValidators.parseAmount(_openingBalanceController.text);
      final parsedCreditLimit = _creditLimitController.text.trim().isEmpty
          ? 1000.0
          : InputValidators.parseAmount(_creditLimitController.text);
      final contact = Contact(
        id: existing?.id,
        type: existing?.type ?? 'customer',
        name: InputValidators.toTitleCase(_nameController.text.trim()),
        businessName: existing?.businessName,
        phone: _phoneController.text.trim(),
        email: _emailController.text.trim(),
        address: InputValidators.toTitleCase(_addressController.text.trim()),
        balance: existing != null ? existing.balance : openingBal,
        openingBalance: existing?.openingBalance ?? openingBal,
        openingBalanceDate: existing?.openingBalanceDate ??
            (openingBal != 0.0 ? DateTime.now().toIso8601String() : null),
        creditLimit: parsedCreditLimit < 0 ? 0.0 : parsedCreditLimit,
        loyaltyPoints: existing?.loyaltyPoints ?? 0.0,
        customerGroupId: _selectedGroupId,
        customerGroupName: selectedGroup?.name,
      );

      final int id;
      if (existing?.id != null) {
        await db.updateContact(contact);
        id = existing!.id!;
      } else {
        id = await db.addContact(contact);
      }
      final savedContact = Contact(
        id: id,
        type: contact.type,
        name: contact.name,
        businessName: contact.businessName,
        phone: contact.phone,
        email: contact.email,
        address: contact.address,
        balance: contact.balance,
        openingBalance: contact.openingBalance,
        openingBalanceDate: contact.openingBalanceDate,
        creditLimit: contact.creditLimit,
        loyaltyPoints: contact.loyaltyPoints,
        customerGroupId: contact.customerGroupId,
        customerGroupName: selectedGroup?.name ?? existing?.customerGroupName,
      );

      if (mounted) {
        widget.onCustomerAdded(savedContact);
        Navigator.of(context).pop();
      }
    } catch (e) {
      if (mounted) {
        AppToast.of(context).showSnackBar(
          SnackBar(
              content: Text('Error saving customer: $e'),
              backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _emailController.dispose();
    _addressController.dispose();
    _creditLimitController.dispose();
    _openingBalanceController.dispose();
    super.dispose();
  }

  Widget _fieldLabel(String label, bool isDark) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(
        PosLocalization.tr(label),
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: isDark ? const Color(0xFFCBD5E1) : const Color(0xFF334155),
        ),
      ),
    );
  }

  InputDecoration _inputDecoration({
    required String hintText,
    required IconData prefixIcon,
    required bool isDark,
  }) {
    return InputDecoration(
      hintText: hintText,
      hintStyle: TextStyle(
          fontSize: 13,
          color: isDark ? const Color(0xFF64748B) : const Color(0xFF94A3B8)),
      prefixIcon: Icon(prefixIcon,
          size: 18,
          color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B)),
      isDense: true,
      filled: true,
      fillColor: isDark ? const Color(0xFF0F172A) : Colors.white,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide(
            color: isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1)),
      ),
      focusedBorder: const OutlineInputBorder(
        borderRadius: BorderRadius.all(Radius.circular(8)),
        borderSide: BorderSide(color: Color(0xFF4F46E5), width: 1.5),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      elevation: 8,
      backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 480,
          maxHeight: MediaQuery.sizeOf(context).height * 0.9,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Form(
            key: _formKey,
            autovalidateMode: AutovalidateMode.onUserInteraction,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Header
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: isDark
                                ? const Color(0xFF312E81)
                                : const Color(0xFFEEF2FF),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(Icons.person_add_rounded,
                              color: isDark
                                  ? const Color(0xFFA5B4FC)
                                  : const Color(0xFF4F46E5),
                              size: 20),
                        ),
                        const SizedBox(width: 12),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              PosLocalization.tr('Add Quick Customer'),
                              style: TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.bold,
                                color: isDark
                                    ? Colors.white
                                    : const Color(0xFF0F172A),
                              ),
                            ),
                            Text(
                              PosLocalization.tr(
                                  'Create new customer and assign to current cart'),
                              style: TextStyle(
                                fontSize: 12,
                                color: isDark
                                    ? const Color(0xFF94A3B8)
                                    : const Color(0xFF64748B),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                    IconButton(
                      icon: Icon(Icons.close,
                          size: 20,
                          color: isDark
                              ? const Color(0xFF94A3B8)
                              : const Color(0xFF64748B)),
                      onPressed: () => Navigator.of(context).pop(),
                      splashRadius: 18,
                    ),
                  ],
                ),
                Divider(
                    height: 24,
                    color: isDark
                        ? const Color(0xFF334155)
                        : const Color(0xFFE2E8F0)),

                // Name
                _fieldLabel('Customer Name *', isDark),
                TextFormField(
                  controller: _nameController,
                  autofocus: true,
                  inputFormatters: InputValidators.titleCaseFormatters,
                  style: TextStyle(
                      fontSize: 13,
                      color: isDark ? Colors.white : const Color(0xFF0F172A)),
                  decoration: _inputDecoration(
                    hintText: PosLocalization.tr(
                        'e.g. Walk-in Customer / Al-Madina Medicos'),
                    prefixIcon: Icons.person_outline,
                    isDark: isDark,
                  ),
                  validator: (val) => InputValidators.personOrTitleName(
                    val,
                    label: 'Customer Name',
                  ),
                ),
                const SizedBox(height: 14),

                // Phone & Email
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _fieldLabel('Mobile Phone', isDark),
                          TextFormField(
                            controller: _phoneController,
                            keyboardType: TextInputType.phone,
                            inputFormatters: InputValidators.phoneFormatters,
                            style: TextStyle(
                                fontSize: 13,
                                color: isDark
                                    ? Colors.white
                                    : const Color(0xFF0F172A)),
                            decoration: _inputDecoration(
                              hintText: '0300 1234567 / +92 300 1234567',
                              prefixIcon: Icons.phone_outlined,
                              isDark: isDark,
                            ),
                            validator: (val) => InputValidators.phone(val),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _fieldLabel('Email Address', isDark),
                          TextFormField(
                            controller: _emailController,
                            keyboardType: TextInputType.emailAddress,
                            inputFormatters: InputValidators.emailFormatters,
                            style: TextStyle(
                                fontSize: 13,
                                color: isDark
                                    ? Colors.white
                                    : const Color(0xFF0F172A)),
                            decoration: _inputDecoration(
                              hintText: 'customer@example.com',
                              prefixIcon: Icons.email_outlined,
                              isDark: isDark,
                            ),
                            validator: (val) => InputValidators.email(val),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),

                // Credit Limit & Opening Balance (Khata)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _fieldLabel('Credit Limit', isDark),
                          TextFormField(
                            controller: _creditLimitController,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            inputFormatters:
                                InputValidators.currencyInputFormatters,
                            style: TextStyle(
                                fontSize: 13,
                                color: isDark
                                    ? Colors.white
                                    : const Color(0xFF0F172A)),
                            decoration: _inputDecoration(
                              hintText: '1000.00',
                              prefixIcon: Icons.credit_card_outlined,
                              isDark: isDark,
                            ),
                            validator: (val) =>
                                InputValidators.nonNegativeDecimal(
                              val,
                              label: 'Credit Limit',
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _fieldLabel('Opening Balance (Khata)', isDark),
                          TextFormField(
                            controller: _openingBalanceController,
                            keyboardType: const TextInputType.numberWithOptions(
                                signed: true, decimal: true),
                            style: TextStyle(
                                fontSize: 13,
                                color: isDark
                                    ? Colors.white
                                    : const Color(0xFF0F172A)),
                            decoration: _inputDecoration(
                              hintText: '0.00',
                              prefixIcon: Icons.account_balance_wallet_outlined,
                              isDark: isDark,
                            ),
                            validator: (val) {
                              final raw = val?.trim() ?? '';
                              if (raw.isEmpty) return null;
                              final parsed =
                                  double.tryParse(raw.replaceAll(',', ''));
                              if (parsed == null || !parsed.isFinite) {
                                return PosLocalization.tr(
                                    'Enter a valid number');
                              }
                              return null;
                            },
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),

                // Address
                _fieldLabel('Address / Location', isDark),
                TextFormField(
                  controller: _addressController,
                  inputFormatters: InputValidators.titleCaseFormatters,
                  style: TextStyle(
                      fontSize: 13,
                      color: isDark ? Colors.white : const Color(0xFF0F172A)),
                  decoration: _inputDecoration(
                    hintText: PosLocalization.tr('Street address, City, State'),
                    prefixIcon: Icons.location_on_outlined,
                    isDark: isDark,
                  ),
                ),
                const SizedBox(height: 14),

                // Customer Group / Tiered Pricing
                _fieldLabel('Customer Group / Pricing Tier', isDark),
                SmartMenuDropdown<int?>(
                  value: _selectedGroupId != null &&
                          _groups.any((g) => g.id == _selectedGroupId)
                      ? _selectedGroupId
                      : null,
                  items: <int?>[
                    null,
                    ..._groups.map((g) => g.id),
                  ],
                  decoration: _inputDecoration(
                    hintText: PosLocalization.tr('Retail Base Price'),
                    prefixIcon: Icons.groups_outlined,
                    isDark: isDark,
                  ),
                  labelBuilder: (id) {
                    if (id == null) {
                      return PosLocalization.tr('Retail (Standard Base Price)');
                    }
                    final g = _groups.firstWhere((e) => e.id == id);
                    final signAmt = g.amount >= 0
                        ? '+${g.amount.toStringAsFixed(1)}%'
                        : '${g.amount.toStringAsFixed(1)}%';
                    return '${g.name} ($signAmt)';
                  },
                  onChanged: (val) => setState(() => _selectedGroupId = val),
                ),
                const SizedBox(height: 24),

                // Action Buttons
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: isDark
                            ? const Color(0xFF94A3B8)
                            : const Color(0xFF64748B),
                        side: BorderSide(
                            color: isDark
                                ? const Color(0xFF334155)
                                : const Color(0xFFCBD5E1)),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 18, vertical: 12),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8)),
                      ),
                      onPressed: () => Navigator.of(context).pop(),
                      child: Text(PosLocalization.tr('Cancel'),
                          style: const TextStyle(
                              fontWeight: FontWeight.w600, fontSize: 13)),
                    ),
                    const SizedBox(width: 12),
                    ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF4F46E5),
                        foregroundColor: Colors.white,
                        elevation: 0,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 22, vertical: 12),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8)),
                      ),
                      onPressed: _isSaving ? null : _save,
                      child: _isSaving
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                  strokeWidth: 2, color: Colors.white))
                          : Text(PosLocalization.tr('Save & Select'),
                              style: const TextStyle(
                                  fontWeight: FontWeight.bold, fontSize: 13)),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
