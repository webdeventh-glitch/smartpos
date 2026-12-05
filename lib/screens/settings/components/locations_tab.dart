import 'package:flutter/material.dart';
import '../../../widgets/app_toast.dart';
import '../../../models/models.dart';
import '../../../services/database_service.dart';
import '../../../services/localization_service.dart';
import '../../../utils/input_validators.dart';

/// Business locations and branches management tab (Tab 1 in SettingsScreen).
class LocationsTab extends StatelessWidget {
  final List<BusinessLocation> locations;
  final bool isLoading;
  final VoidCallback onLocationsChanged;

  const LocationsTab({
    super.key,
    required this.locations,
    required this.isLoading,
    required this.onLocationsChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Expanded(
                child: Text(
                  'Business Branches & Warehouses',
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
              ),
              const SizedBox(width: 12),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF0038B8),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                icon: const Icon(Icons.add_business, size: 18),
                label: const Text('Add Location'),
                onPressed: () => _showLocationFormDialog(context),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: isLoading
                ? const Center(child: CircularProgressIndicator())
                : ListView.separated(
                    itemCount: locations.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 12),
                    itemBuilder: (ctx, i) =>
                        _buildLocationCard(context, locations[i]),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildLocationCard(BuildContext context, BusinessLocation loc) {
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: const BorderSide(color: Color(0xFFE2E8F0)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: const Color(0xFFEFF6FF),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(
                Icons.store,
                color: Color(0xFF0038B8),
                size: 24,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        loc.name,
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF1F5F9),
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(color: const Color(0xFFCBD5E1)),
                        ),
                        child: Text(
                          loc.locationId,
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF475569),
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFEDE9FE),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          'Prefix: ${loc.invoiceScheme}',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF6D28D9),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    [
                      if (loc.landmark.isNotEmpty) loc.landmark,
                      if (loc.city.isNotEmpty) loc.city,
                      if (loc.state.isNotEmpty) loc.state,
                      if (loc.country.isNotEmpty) loc.country,
                      if (loc.zipCode.isNotEmpty) 'Zip: ${loc.zipCode}',
                    ].join(' • '),
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFF64748B),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Phone: ${loc.mobile.isNotEmpty ? loc.mobile : "N/A"} • Email: ${loc.email.isNotEmpty ? loc.email : "N/A"}',
                    style: const TextStyle(
                      fontSize: 11,
                      color: Color(0xFF94A3B8),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            // Active Status Toggle Pill
            InkWell(
              onTap: () => _toggleLocationActive(context, loc),
              borderRadius: BorderRadius.circular(12),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: loc.isActive
                      ? const Color(0xFFDCFCE7)
                      : const Color(0xFFFEE2E2),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      loc.isActive
                          ? Icons.check_circle_rounded
                          : Icons.cancel_rounded,
                      size: 14,
                      color: loc.isActive
                          ? const Color(0xFF16A34A)
                          : const Color(0xFFDC2626),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      loc.isActive ? 'Active' : 'Inactive',
                      style: TextStyle(
                        color: loc.isActive
                            ? const Color(0xFF16A34A)
                            : const Color(0xFFDC2626),
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 8),
            IconButton(
              icon: const Icon(
                Icons.edit_outlined,
                size: 20,
                color: Color(0xFF0284C7),
              ),
              tooltip: PosLocalization.tr('Edit Location'),
              onPressed: () => _showLocationFormDialog(context, existing: loc),
            ),
            IconButton(
              icon: const Icon(
                Icons.delete_outline,
                size: 20,
                color: Color(0xFFEF4444),
              ),
              tooltip: PosLocalization.tr('Delete Location'),
              onPressed: () => _deleteLocation(context, loc),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showLocationFormDialog(
    BuildContext context, {
    BusinessLocation? existing,
  }) async {
    final isEdit = existing != null;
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final locIdCtrl = TextEditingController(
      text: existing?.locationId ?? 'BL000${locations.length + 1}',
    );
    final landmarkCtrl = TextEditingController(text: existing?.landmark ?? '');
    final cityCtrl = TextEditingController(text: existing?.city ?? '');
    final stateCtrl = TextEditingController(text: existing?.state ?? '');
    final countryCtrl = TextEditingController(
      text: existing?.country ?? 'Pakistan',
    );
    final zipCtrl = TextEditingController(text: existing?.zipCode ?? '');
    final mobileCtrl = TextEditingController(text: existing?.mobile ?? '');
    final emailCtrl = TextEditingController(text: existing?.email ?? '');
    final schemeCtrl = TextEditingController(
      text: existing?.invoiceScheme ?? 'INV-',
    );
    bool isActive = existing?.isActive ?? true;
    final defaultMap =
        Map<String, int?>.from(existing?.defaultPaymentAccounts ?? const {});
    final dbInit = await DatabaseService.initialize();
    final paymentAccounts = await dbInit.getPaymentAccounts(activeOnly: true);
    if (!context.mounted) return;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          title: Row(
            children: [
              Icon(
                isEdit
                    ? Icons.edit_location_alt_rounded
                    : Icons.add_business_rounded,
                color: const Color(0xFF0038B8),
              ),
              const SizedBox(width: 10),
              Text(
                isEdit
                    ? 'Edit Location: ${existing.name}'
                    : 'Add Business Location / Branch',
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 18,
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: 580,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Expanded(
                        flex: 2,
                        child: TextField(
                          controller: nameCtrl,
                          inputFormatters: InputValidators.titleCaseFormatters,
                          decoration: const InputDecoration(
                            labelText: 'Location / Branch Name *',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        flex: 1,
                        child: TextField(
                          controller: locIdCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Location ID *',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: landmarkCtrl,
                          inputFormatters: InputValidators.titleCaseFormatters,
                          decoration: const InputDecoration(
                            labelText: 'Landmark / Area / Street',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: cityCtrl,
                          inputFormatters: InputValidators.titleCaseFormatters,
                          decoration: const InputDecoration(
                            labelText: 'City *',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: stateCtrl,
                          decoration: const InputDecoration(
                            labelText: 'State / Province',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: countryCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Country',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: zipCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Zip / Postal Code',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: mobileCtrl,
                          keyboardType: TextInputType.phone,
                          inputFormatters: InputValidators.phoneFormatters,
                          decoration: const InputDecoration(
                            labelText: 'Contact Mobile / Phone',
                            hintText: '0300 1234567 / +92 3...',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: emailCtrl,
                          keyboardType: TextInputType.emailAddress,
                          inputFormatters: InputValidators.emailFormatters,
                          decoration: const InputDecoration(
                            labelText: 'Email Address',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: schemeCtrl,
                          decoration: const InputDecoration(
                            labelText:
                                'Invoice Scheme / Prefix (e.g. INV-, BL1-)',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 16),
                      Row(
                        children: [
                          const Text(
                            'Active Status:',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 13,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Switch(
                            value: isActive,
                            activeThumbColor: const Color(0xFF0038B8),
                            onChanged: (val) =>
                                setDlgState(() => isActive = val),
                          ),
                          Text(
                            isActive ? 'Active' : 'Inactive',
                            style: TextStyle(
                              color: isActive ? Colors.green : Colors.red,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  if (paymentAccounts.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    const Divider(),
                    const SizedBox(height: 8),
                    const Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        'Default Payment Accounts (Ultimate POS)',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    const Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        'Auto-selects the default Payment Account on Purchase & Payment forms for each payment method.',
                        style:
                            TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                      ),
                    ),
                    const SizedBox(height: 10),
                    for (final entry in const [
                      ('cash', 'Cash Default Account'),
                      ('bank_transfer', 'Bank Transfer Default Account'),
                      ('card', 'Card / Online Default Account'),
                      ('cheque', 'Cheque Default Account'),
                    ]) ...[
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: DropdownButtonFormField<int?>(
                          initialValue: paymentAccounts
                                  .any((a) => a.id == defaultMap[entry.$1])
                              ? defaultMap[entry.$1]
                              : null,
                          decoration: InputDecoration(
                            labelText: entry.$2,
                            isDense: true,
                            border: const OutlineInputBorder(),
                          ),
                          items: [
                            const DropdownMenuItem<int?>(
                              value: null,
                              child: Text('Auto / Method Default'),
                            ),
                            ...paymentAccounts.map(
                              (a) => DropdownMenuItem<int?>(
                                value: a.id,
                                child: Text(
                                    '${a.name} (${a.accountType.toUpperCase()})'),
                              ),
                            ),
                          ],
                          onChanged: (val) =>
                              setDlgState(() => defaultMap[entry.$1] = val),
                        ),
                      ),
                    ],
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF0038B8),
                foregroundColor: Colors.white,
              ),
              onPressed: () async {
                final name = InputValidators.toTitleCase(nameCtrl.text);
                final nameErr = InputValidators.personOrTitleName(
                  name,
                  label: 'Location / Branch Name',
                );
                final phoneErr = InputValidators.phone(mobileCtrl.text);
                final emailErr = InputValidators.email(emailCtrl.text);
                final firstErr = nameErr ?? phoneErr ?? emailErr;
                if (firstErr != null) {
                  AppToast.of(context).showSnackBar(
                    SnackBar(
                      content: Text(firstErr),
                      backgroundColor: Colors.red,
                    ),
                  );
                  return;
                }
                final landmark = InputValidators.toTitleCase(landmarkCtrl.text);
                final city = InputValidators.toTitleCase(cityCtrl.text);
                final state = InputValidators.toTitleCase(stateCtrl.text);
                final country = InputValidators.toTitleCase(countryCtrl.text);
                final db = await DatabaseService.initialize();
                if (isEdit) {
                  final updated = existing.copyWith(
                    name: name,
                    locationId: locIdCtrl.text.trim().isEmpty
                        ? existing.locationId
                        : locIdCtrl.text.trim(),
                    landmark: landmark,
                    city: city,
                    state: state,
                    country: country,
                    zipCode: zipCtrl.text.trim(),
                    mobile: mobileCtrl.text.trim(),
                    email: emailCtrl.text.trim(),
                    invoiceScheme: schemeCtrl.text.trim().isEmpty
                        ? 'INV-'
                        : schemeCtrl.text.trim(),
                    isActive: isActive,
                    defaultPaymentAccounts: defaultMap,
                  );
                  await db.updateBusinessLocation(updated);
                } else {
                  final loc = BusinessLocation(
                    name: name,
                    locationId: locIdCtrl.text.trim().isEmpty
                        ? 'BL0001'
                        : locIdCtrl.text.trim(),
                    landmark: landmark,
                    city: city,
                    state: state,
                    country: country,
                    zipCode: zipCtrl.text.trim(),
                    mobile: mobileCtrl.text.trim(),
                    email: emailCtrl.text.trim(),
                    invoiceScheme: schemeCtrl.text.trim().isEmpty
                        ? 'INV-'
                        : schemeCtrl.text.trim(),
                    isActive: isActive,
                    defaultPaymentAccounts: defaultMap,
                  );
                  await db.addBusinessLocation(loc);
                }
                if (ctx.mounted) Navigator.pop(ctx);
                onLocationsChanged();
                if (context.mounted) {
                  AppToast.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        isEdit
                            ? 'Location "$name" updated successfully.'
                            : 'Business location "$name" added successfully.',
                      ),
                      backgroundColor: const Color(0xFF10B981),
                    ),
                  );
                }
              },
              child: Text(isEdit ? 'Save Changes' : 'Add Location'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _toggleLocationActive(
    BuildContext context,
    BusinessLocation loc,
  ) async {
    if (loc.isActive) {
      final activeCount = locations.where((l) => l.isActive).length;
      if (activeCount <= 1) {
        AppToast.of(context).showSnackBar(
          const SnackBar(
            content:
                Text('Cannot deactivate the only active business location.'),
            backgroundColor: Color(0xFFEF4444),
          ),
        );
        return;
      }
    }
    try {
      final db = await DatabaseService.initialize();
      final updated = loc.copyWith(isActive: !loc.isActive);
      await db.updateBusinessLocation(updated);
      onLocationsChanged();
      if (context.mounted) {
        AppToast.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Location "${loc.name}" is now ${updated.isActive ? "Active" : "Inactive"}.',
            ),
            backgroundColor:
                updated.isActive ? const Color(0xFF10B981) : Colors.orange,
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        AppToast.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to update location: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  Future<void> _deleteLocation(
    BuildContext context,
    BusinessLocation loc,
  ) async {
    if (locations.length <= 1) {
      AppToast.of(context).showSnackBar(
        const SnackBar(
          content: Text('Cannot delete the primary/only business location.'),
          backgroundColor: Color(0xFFEF4444),
        ),
      );
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete Location "${loc.name}"?'),
        content: Text(
          'Are you sure you want to delete "${loc.name}" (ID: ${loc.locationId})?\n\n'
          'Past transactions associated with this location will retain their history, but new transactions cannot be assigned to this branch.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFEF4444),
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete Location'),
          ),
        ],
      ),
    );

    if (confirmed == true && loc.id != null) {
      try {
        final db = await DatabaseService.initialize();
        await db.deleteBusinessLocation(loc.id!);
        onLocationsChanged();
        if (context.mounted) {
          AppToast.of(context).showSnackBar(
            SnackBar(
              content: Text('Location "${loc.name}" deleted.'),
              backgroundColor: const Color(0xFF10B981),
            ),
          );
        }
      } catch (e) {
        if (context.mounted) {
          AppToast.of(context).showSnackBar(
            SnackBar(
              content: Text('Cannot delete location: $e'),
              backgroundColor: Colors.red,
            ),
          );
        }
      }
    }
  }
}
