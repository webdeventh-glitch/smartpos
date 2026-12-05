import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import '../widgets/app_toast.dart';
import 'package:intl/intl.dart';
import '../models/models.dart';
import '../navigation/app_routes.dart';
import '../services/auth_service.dart';
import '../services/database_service.dart';
import '../services/localization_service.dart';
import '../services/theme_service.dart';
import '../services/cloud_sync_service.dart';
import '../services/urdu_keyboard_service.dart';
import '../utils/currency_formatter.dart';
import 'calculator_dialog.dart';
import 'ai_assistant_chat_dialog.dart';
import 'about_developer_dialog.dart';
import 'smart_menu_dropdown.dart';

class SmartAppBar extends StatefulWidget implements PreferredSizeWidget {
  final VoidCallback onOpenPos;
  final FutureOr<void> Function() onOpenRegisterDetails;
  final VoidCallback onToggleSidebar;
  final BusinessSettings settings;
  final String? activeLocationName;
  final Function(String)? onLocationChanged;
  final VoidCallback? onOpenSettings;
  final VoidCallback? onOpenQuickSearch;

  const SmartAppBar({
    super.key,
    required this.onOpenPos,
    required this.onOpenRegisterDetails,
    required this.onToggleSidebar,
    required this.settings,
    this.activeLocationName,
    this.onLocationChanged,
    this.onOpenSettings,
    this.onOpenQuickSearch,
  });

  @override
  Size get preferredSize => const Size.fromHeight(60);

  @override
  State<SmartAppBar> createState() => _SmartAppBarState();
}

class _SmartAppBarState extends State<SmartAppBar> {
  Timer? _clockTimer;
  DateTime _currentTime = DateTime.now();
  CashRegister? _activeRegister;
  List<BusinessLocation> _locations = [];
  String _currentLocation = 'Main Branch HQ';

  @override
  void initState() {
    super.initState();
    _currentLocation = widget.activeLocationName ?? widget.settings.branchName;
    if (!Platform.environment.containsKey('FLUTTER_TEST')) {
      _clockTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
        if (mounted) {
          setState(() => _currentTime = DateTime.now());
        }
      });
    }
    _loadRegisterAndLocations();
  }

  @override
  void didUpdateWidget(covariant SmartAppBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nextLoc = widget.activeLocationName ?? widget.settings.branchName;
    if (widget.activeLocationName != oldWidget.activeLocationName ||
        widget.settings.branchName != oldWidget.settings.branchName) {
      if (_currentLocation != nextLoc) {
        _currentLocation = nextLoc;
      }
    }
  }

  List<Product> _alertProducts = [];
  List<Product> _expiringProducts = [];

  Future<void> _loadRegisterAndLocations() async {
    final db = await DatabaseService.initialize();
    final reg = await db.getActiveRegister();
    final locs = await db.getBusinessLocations();
    final lowStock = await db.getLowStockProducts();
    final expiring = await db.getExpiringProducts(monthsAhead: 6);
    if (mounted) {
      final activeLocs = locs.where((l) => l.isActive).toList();
      final baseLocs = activeLocs.isNotEmpty ? activeLocs : locs;
      final scopedLocs = AuthService.filterAccessibleLocations(
          AuthService.currentUser, baseLocs);
      String? forcedLocation;
      setState(() {
        _activeRegister = reg;
        _locations = scopedLocs;
        _alertProducts = lowStock;
        _expiringProducts = expiring;
        if (_locations.isNotEmpty &&
            !_locations.any((l) => l.name == _currentLocation)) {
          _currentLocation = _locations.first.name;
          forcedLocation = _currentLocation;
        }
      });
      if (forcedLocation != null && widget.onLocationChanged != null) {
        widget.onLocationChanged!(forcedLocation!);
      }
    }
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    super.dispose();
  }

  Future<void> _showSelfChangePasswordDialog() async {
    final currentCtrl = TextEditingController();
    final newCtrl = TextEditingController();
    final confirmCtrl = TextEditingController();
    String? errorMsg;
    bool isSaving = false;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          title: Row(
            children: [
              const Icon(Icons.lock_reset_rounded,
                  color: Color(0xFF4F46E5), size: 22),
              const SizedBox(width: 10),
              Flexible(
                child: Text(
                  PosLocalization.tr('Change Password',
                      settings: widget.settings),
                  style: const TextStyle(
                      fontWeight: FontWeight.bold, fontSize: 16),
                ),
              ),
            ],
          ),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (errorMsg != null) ...[
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      margin: const EdgeInsets.only(bottom: 12),
                      decoration: BoxDecoration(
                        color: Colors.red.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                            color: Colors.red.withValues(alpha: 0.4)),
                      ),
                      child: Text(errorMsg!,
                          style:
                              const TextStyle(color: Colors.red, fontSize: 12)),
                    ),
                  ],
                  TextField(
                    controller: currentCtrl,
                    obscureText: true,
                    decoration: InputDecoration(
                      labelText: PosLocalization.tr('Current Password',
                          settings: widget.settings),
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: newCtrl,
                    obscureText: true,
                    decoration: InputDecoration(
                      labelText: PosLocalization.tr(
                          'New Password (min 8 chars, letters + numbers)',
                          settings: widget.settings),
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: confirmCtrl,
                    obscureText: true,
                    decoration: InputDecoration(
                      labelText: PosLocalization.tr('Confirm New Password',
                          settings: widget.settings),
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: isSaving ? null : () => Navigator.pop(ctx),
              child:
                  Text(PosLocalization.tr('Cancel', settings: widget.settings)),
            ),
            ElevatedButton(
              onPressed: isSaving
                  ? null
                  : () async {
                      final cur = currentCtrl.text.trim();
                      final next = newCtrl.text.trim();
                      final conf = confirmCtrl.text.trim();
                      if (next != conf) {
                        setDlgState(() => errorMsg = 'Passwords do not match.');
                        return;
                      }
                      final strength = AuthService.validatePasswordStrength(
                        next,
                        oldPassword: cur,
                        username: AuthService.currentUser?.username,
                      );
                      if (strength != null) {
                        setDlgState(() => errorMsg = strength);
                        return;
                      }
                      setDlgState(() {
                        isSaving = true;
                        errorMsg = null;
                      });
                      final res = await AuthService.changePassword(
                        currentPassword: cur,
                        newPassword: next,
                      );
                      if (!ctx.mounted) return;
                      if (res.success) {
                        Navigator.pop(ctx);
                        if (mounted) {
                          AppToast.of(context).showSnackBar(
                            SnackBar(
                              content: Text(PosLocalization.tr(
                                  'Password updated successfully!',
                                  settings: widget.settings)),
                              backgroundColor: const Color(0xFF10B981),
                            ),
                          );
                        }
                      } else {
                        setDlgState(() {
                          isSaving = false;
                          errorMsg =
                              res.errorMessage ?? 'Could not update password.';
                        });
                      }
                    },
              child: Text(isSaving ? 'Updating...' : 'Update Password'),
            ),
          ],
        ),
      ),
    );
  }

  void _showInventoryAlertsDialog() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF2F2),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(Icons.notifications_active_rounded,
                  color: Color(0xFFDC2626), size: 20),
            ),
            const SizedBox(width: 10),
            Flexible(
              child: Text(
                  PosLocalization.tr('Inventory Critical Alerts',
                      settings: widget.settings),
                  style: const TextStyle(
                      fontWeight: FontWeight.w800, fontSize: 17)),
            ),
          ],
        ),
        content: SizedBox(
          width: 480,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * 0.72,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (_alertProducts.isNotEmpty) ...[
                    Row(
                      children: [
                        const Icon(Icons.warning_amber_rounded,
                            size: 16, color: Color(0xFFD97706)),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            PosLocalization.trParams(
                              'Low Stock / Shortage Items ({count})',
                              {'count': '${_alertProducts.length}'},
                              settings: widget.settings,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                                color: Color(0xFFD97706)),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Container(
                      constraints: const BoxConstraints(maxHeight: 160),
                      decoration: BoxDecoration(
                        color: Theme.of(context).brightness == Brightness.dark
                            ? const Color(0xFF78350F).withValues(alpha: 0.25)
                            : const Color(0xFFFFFBEB),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: Theme.of(context).brightness == Brightness.dark
                              ? const Color(0xFF92400E)
                              : const Color(0xFFFDE68A),
                        ),
                      ),
                      child: SingleChildScrollView(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            for (var idx = 0;
                                idx < _alertProducts.length;
                                idx++) ...[
                              if (idx > 0)
                                Divider(
                                  height: 1,
                                  color: Theme.of(context).brightness ==
                                          Brightness.dark
                                      ? const Color(0xFF92400E)
                                      : const Color(0xFFFDE68A),
                                ),
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 12, vertical: 8),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        _alertProducts[idx].name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                            fontWeight: FontWeight.w600,
                                            fontSize: 12),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      PosLocalization.trParams(
                                        '{stock} left (Alert: {alert})',
                                        {
                                          'stock':
                                              '${_alertProducts[idx].stockQuantity.toInt()}',
                                          'alert':
                                              '${_alertProducts[idx].alertQuantity.toInt()}',
                                        },
                                        settings: widget.settings,
                                      ),
                                      style: const TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 12,
                                          color: Color(0xFFDC2626)),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],
                  if (_expiringProducts.isNotEmpty) ...[
                    Row(
                      children: [
                        const Icon(Icons.event_busy_rounded,
                            size: 16, color: Color(0xFFDC2626)),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            PosLocalization.trParams(
                              'Impending Expiry Items (Within 6 Months) ({count})',
                              {'count': '${_expiringProducts.length}'},
                              settings: widget.settings,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                                color: Color(0xFFEF4444)),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Container(
                      constraints: const BoxConstraints(maxHeight: 160),
                      decoration: BoxDecoration(
                        color: Theme.of(context).brightness == Brightness.dark
                            ? const Color(0xFF7F1D1D).withValues(alpha: 0.25)
                            : const Color(0xFFFEF2F2),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: Theme.of(context).brightness == Brightness.dark
                              ? const Color(0xFF991B1B)
                              : const Color(0xFFFECACA),
                        ),
                      ),
                      child: SingleChildScrollView(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            for (var idx = 0;
                                idx < _expiringProducts.length;
                                idx++) ...[
                              if (idx > 0)
                                Divider(
                                  height: 1,
                                  color: Theme.of(context).brightness ==
                                          Brightness.dark
                                      ? const Color(0xFF991B1B)
                                      : const Color(0xFFFECACA),
                                ),
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 12, vertical: 8),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            _expiringProducts[idx].name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                                fontWeight: FontWeight.w600,
                                                fontSize: 12),
                                          ),
                                          if (_expiringProducts[idx]
                                                  .batchNumber !=
                                              null)
                                            Text(
                                              PosLocalization.trParams(
                                                'Batch: {batch}',
                                                {
                                                  'batch':
                                                      '${_expiringProducts[idx].batchNumber}'
                                                },
                                                settings: widget.settings,
                                              ),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                  fontSize: 10,
                                                  color: Color(0xFF64748B)),
                                            ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 6, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: Theme.of(context)
                                            .colorScheme
                                            .surface,
                                        borderRadius: BorderRadius.circular(4),
                                        border: Border.all(
                                            color: const Color(0xFFFCA5A5)),
                                      ),
                                      child: Text(
                                        PosLocalization.trParams(
                                          'Exp: {date}',
                                          {
                                            'date':
                                                '${_expiringProducts[idx].expiryDate}'
                                          },
                                          settings: widget.settings,
                                        ),
                                        style: const TextStyle(
                                            fontWeight: FontWeight.bold,
                                            fontSize: 11,
                                            color: Color(0xFFDC2626)),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ],
                  if (_alertProducts.isEmpty && _expiringProducts.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(20),
                      child: Center(
                        child: Text(PosLocalization.tr(
                            'All inventory is optimal! No items low on stock or expiring soon.',
                            settings: widget.settings)),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        actions: [
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF4F46E5),
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx),
            child: Text(
                PosLocalization.tr('Acknowledge', settings: widget.settings)),
          ),
        ],
      ),
    );
  }

  Widget _squareBtn(
      {required Widget icon, required VoidCallback onTap, String? tooltip}) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Tooltip(
        message: tooltip ?? '',
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(8),
            child: Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color:
                    isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                    color: isDark
                        ? const Color(0xFF334155)
                        : const Color(0xFFE2E8F0)),
              ),
              child: Center(child: icon),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final dateStr = DateFormat('dd MMM yyyy').format(_currentTime);
    final timeStr = DateFormat('hh:mm a').format(_currentTime);
    final isRegisterOpen = _activeRegister != null;
    final inHand = isRegisterOpen ? _activeRegister!.totalCashInRegister : 0.0;
    final currency = widget.settings.currencySymbol;

    return Container(
      height: 60,
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        border: Border(
            bottom: BorderSide(
                color:
                    isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                width: 1)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x06000000),
            blurRadius: 6,
            offset: Offset(0, 2),
          ),
        ],
      ),
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isCompact = constraints.maxWidth < 1450;
          final isNarrow = constraints.maxWidth < 1120;
          final showSyncLabel = constraints.maxWidth >= 1490;
          final user = AuthService.currentUser;

          return Row(
            children: [
              // Sidebar Toggle Button [ ◫ ]
              _squareBtn(
                icon: const Icon(Icons.menu_open_rounded,
                    color: Color(0xFF475569), size: 19),
                onTap: widget.onToggleSidebar,
                tooltip: PosLocalization.tr('Toggle Navigation',
                    settings: widget.settings),
              ),
              const SizedBox(width: 8),

              // Brand Logo Badge + Business Name
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: isNarrow ? 190 : (isCompact ? 220 : 260),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 32,
                      height: 32,
                      padding: const EdgeInsets.all(2),
                      decoration: BoxDecoration(
                        color: isDark ? const Color(0xFF1E293B) : Colors.white,
                        borderRadius: BorderRadius.circular(8),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x224F46E5),
                            blurRadius: 6,
                            offset: Offset(0, 2),
                          ),
                        ],
                        border: Border.all(
                            color: const Color(0xFF4F46E5)
                                .withValues(alpha: 0.25)),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: () {
                          final customLogoPath =
                              widget.settings.logoPath.trim();
                          if (customLogoPath.isNotEmpty &&
                              File(customLogoPath).existsSync()) {
                            return Image.file(
                              File(customLogoPath),
                              fit: BoxFit.contain,
                              errorBuilder: (_, __, ___) => Image.asset(
                                'assets/images/smartpos_icon.png',
                                fit: BoxFit.contain,
                              ),
                            );
                          }
                          return Image.asset(
                            'assets/images/smartpos_icon.png',
                            fit: BoxFit.contain,
                          );
                        }(),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Flexible(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.max,
                            children: [
                              Flexible(
                                flex: 3,
                                child: Text(
                                  widget.settings.businessName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: isDark
                                        ? Colors.white
                                        : const Color(0xFF0F172A),
                                    fontWeight: FontWeight.w800,
                                    fontSize: 15,
                                    letterSpacing: -0.2,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Flexible(
                                flex: 2,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: isDark
                                        ? const Color(0xFF064E3B)
                                            .withValues(alpha: 0.4)
                                        : const Color(0xFFECFDF5),
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                        color: isDark
                                            ? const Color(0xFF059669)
                                            : const Color(0xFFA7F3D0)),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const CircleAvatar(
                                          radius: 3,
                                          backgroundColor: Color(0xFF10B981)),
                                      const SizedBox(width: 4),
                                      Flexible(
                                        child: Text(
                                          PosLocalization.tr('Live',
                                              settings: widget.settings),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.bold,
                                            color: isDark
                                                ? const Color(0xFF34D399)
                                                : const Color(0xFF059669),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                          Text(
                            widget.settings.branchName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              color: isDark
                                  ? const Color(0xFF94A3B8)
                                  : const Color(0xFF64748B),
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),

              // Right-Aligned Action Strip (scales cleanly without clipping Branch pill)
              Expanded(
                child: Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerEnd,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // Business Location Selector (Branch / Warehouse Pill)
                        if (_locations.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: (AuthService.canSwitchBranches(user) &&
                                    _locations.length > 1)
                                ? SmartPopupMenu<String>(
                                    tooltip: PosLocalization.tr(
                                        'Switch Active Branch',
                                        settings: widget.settings),
                                    minWidth: 190,
                                    onSelected: (locName) {
                                      setState(
                                          () => _currentLocation = locName);
                                      if (widget.onLocationChanged != null) {
                                        widget.onLocationChanged!(locName);
                                      }
                                      AppToast.of(context).showSnackBar(
                                        SnackBar(
                                          content:
                                              Text(PosLocalization.trParams(
                                            'Switched active branch to {branch}',
                                            {'branch': locName},
                                            settings: widget.settings,
                                          )),
                                          duration: const Duration(seconds: 1),
                                          backgroundColor:
                                              const Color(0xFF1E293B),
                                          behavior: SnackBarBehavior.floating,
                                        ),
                                      );
                                    },
                                    items: _locations
                                        .map(
                                          (loc) => SmartPopupMenuItem<String>(
                                            value: loc.name,
                                            icon: loc.name == _currentLocation
                                                ? Icons.check_circle_rounded
                                                : Icons.store_outlined,
                                            label: loc.name,
                                            isSelected:
                                                loc.name == _currentLocation,
                                          ),
                                        )
                                        .toList(),
                                    child: Container(
                                      height: 34,
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 10),
                                      decoration: BoxDecoration(
                                        color: isDark
                                            ? const Color(0xFF0F172A)
                                            : const Color(0xFFF8FAFC),
                                        borderRadius: BorderRadius.circular(8),
                                        border: Border.all(
                                            color: isDark
                                                ? const Color(0xFF334155)
                                                : const Color(0xFFE2E8F0)),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          const Icon(Icons.location_on_outlined,
                                              color: Color(0xFF4F46E5),
                                              size: 14),
                                          const SizedBox(width: 6),
                                          Text(
                                            _currentLocation,
                                            style: TextStyle(
                                              color: isDark
                                                  ? Colors.white
                                                  : const Color(0xFF1E293B),
                                              fontWeight: FontWeight.w600,
                                              fontSize: 12,
                                            ),
                                          ),
                                          const SizedBox(width: 4),
                                          Icon(Icons.keyboard_arrow_down,
                                              color: isDark
                                                  ? const Color(0xFF94A3B8)
                                                  : const Color(0xFF64748B),
                                              size: 16),
                                        ],
                                      ),
                                    ),
                                  )
                                : Tooltip(
                                    message: PosLocalization.tr(
                                        'Assigned Branch',
                                        settings: widget.settings),
                                    child: Container(
                                      height: 34,
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 10),
                                      decoration: BoxDecoration(
                                        color: isDark
                                            ? const Color(0xFF0F172A)
                                            : const Color(0xFFF8FAFC),
                                        borderRadius: BorderRadius.circular(8),
                                        border: Border.all(
                                            color: isDark
                                                ? const Color(0xFF334155)
                                                : const Color(0xFFE2E8F0)),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          const Icon(Icons.location_on_outlined,
                                              color: Color(0xFF4F46E5),
                                              size: 14),
                                          const SizedBox(width: 6),
                                          Text(
                                            _currentLocation,
                                            style: TextStyle(
                                              color: isDark
                                                  ? Colors.white
                                                  : const Color(0xFF1E293B),
                                              fontWeight: FontWeight.w600,
                                              fontSize: 12,
                                            ),
                                          ),
                                          if (!AuthService.canSwitchBranches(
                                              user)) ...[
                                            const SizedBox(width: 4),
                                            Icon(Icons.lock_outline_rounded,
                                                color: isDark
                                                    ? const Color(0xFF94A3B8)
                                                    : const Color(0xFF64748B),
                                                size: 13),
                                          ],
                                        ],
                                      ),
                                    ),
                                  ),
                          ),

                        // Global Quick Search (Ctrl+K) Pill
                        if (widget.onOpenQuickSearch != null)
                          Tooltip(
                            message: PosLocalization.tr(
                                'Quick Search Screens, Products & Customers (Ctrl+K)',
                                settings: widget.settings),
                            child: InkWell(
                              onTap: widget.onOpenQuickSearch,
                              borderRadius: BorderRadius.circular(8),
                              child: Container(
                                height: 36,
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 10),
                                margin: const EdgeInsets.only(right: 8),
                                decoration: BoxDecoration(
                                  color: isDark
                                      ? const Color(0xFF0F172A)
                                      : const Color(0xFFF8FAFC),
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                      color: isDark
                                          ? const Color(0xFF334155)
                                          : const Color(0xFFE2E8F0)),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.search_rounded,
                                        size: 16,
                                        color: isDark
                                            ? const Color(0xFF94A3B8)
                                            : const Color(0xFF4F46E5)),
                                    if (!isCompact) ...[
                                      const SizedBox(width: 6),
                                      Text(
                                        PosLocalization.tr('Quick Search',
                                            settings: widget.settings),
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                          color: isDark
                                              ? const Color(0xFFCBD5E1)
                                              : const Color(0xFF475569),
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 5, vertical: 1),
                                        decoration: BoxDecoration(
                                          color: isDark
                                              ? const Color(0xFF1E293B)
                                              : const Color(0xFFE2E8F0),
                                          borderRadius:
                                              BorderRadius.circular(4),
                                        ),
                                        child: Text(
                                          'Ctrl+K',
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.bold,
                                            color: isDark
                                                ? const Color(0xFF94A3B8)
                                                : const Color(0xFF64748B),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          ),

                        // Cash Register Drawer Status Pill
                        if (RoutePermissions.canAccess(
                              user,
                              AppRoute.posTerminal,
                              settings: widget.settings,
                            ) ||
                            RoutePermissions.hasPerm(user, 'pos.register'))
                          InkWell(
                            onTap: () async {
                              await widget.onOpenRegisterDetails();
                              await _loadRegisterAndLocations();
                            },
                            borderRadius: BorderRadius.circular(8),
                            child: Container(
                              height: 36,
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 10),
                              margin: const EdgeInsets.only(right: 8),
                              decoration: BoxDecoration(
                                color: isRegisterOpen
                                    ? (isDark
                                        ? const Color(0xFF064E3B)
                                            .withValues(alpha: 0.35)
                                        : const Color(0xFFF0FDF4))
                                    : (isDark
                                        ? const Color(0xFF78350F)
                                            .withValues(alpha: 0.35)
                                        : const Color(0xFFFEF3C7)),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: isRegisterOpen
                                      ? (isDark
                                          ? const Color(0xFF059669)
                                          : const Color(0xFFBBF7D0))
                                      : (isDark
                                          ? const Color(0xFFD97706)
                                          : const Color(0xFFFDE68A)),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    isRegisterOpen
                                        ? Icons.savings_outlined
                                        : Icons.lock_clock_outlined,
                                    color: isRegisterOpen
                                        ? const Color(0xFF10B981)
                                        : const Color(0xFFD97706),
                                    size: 15,
                                  ),
                                  const SizedBox(width: 5),
                                  Text(
                                    isRegisterOpen
                                        ? '${PosLocalization.tr('Cash', settings: widget.settings)}: ${CurrencyFormatter.exact(inHand, currency: '$currency ')}'
                                        : PosLocalization.tr('Register Closed',
                                            settings: widget.settings),
                                    style: TextStyle(
                                      color: isRegisterOpen
                                          ? (isDark
                                              ? const Color(0xFF34D399)
                                              : const Color(0xFF15803D))
                                          : (isDark
                                              ? const Color(0xFFFBBF24)
                                              : const Color(0xFFB45309)),
                                      fontWeight: FontWeight.w700,
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),

                        // Date & Time Pill (adapts to screen width)
                        if (!isCompact)
                          Container(
                            height: 36,
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            margin: const EdgeInsets.only(right: 8),
                            decoration: BoxDecoration(
                              color: isDark
                                  ? const Color(0xFF0F172A)
                                  : const Color(0xFFF8FAFC),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                  color: isDark
                                      ? const Color(0xFF334155)
                                      : const Color(0xFFE2E8F0)),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.schedule_rounded,
                                    color: isDark
                                        ? const Color(0xFF94A3B8)
                                        : const Color(0xFF64748B),
                                    size: 14),
                                const SizedBox(width: 6),
                                Text(
                                  constraints.maxWidth > 1460
                                      ? '$dateStr • $timeStr'
                                      : timeStr,
                                  style: TextStyle(
                                    color: isDark
                                        ? const Color(0xFFCBD5E1)
                                        : const Color(0xFF334155),
                                    fontWeight: FontWeight.w600,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),

                        // Calculator Shortcut
                        if (!isNarrow)
                          _squareBtn(
                            icon: const Icon(Icons.calculate_outlined,
                                color: Color(0xFF475569), size: 18),
                            onTap: () {
                              showDialog(
                                context: context,
                                builder: (_) => const CalculatorDialog(),
                              );
                            },
                            tooltip: PosLocalization.tr('Quick Calculator',
                                settings: widget.settings),
                          ),

                        // Smart AI Business Assistant Shortcut
                        _squareBtn(
                          icon: const Icon(Icons.auto_awesome_rounded,
                              color: Color(0xFF7C3AED), size: 18),
                          onTap: () {
                            showDialog(
                              context: context,
                              builder: (_) => AiAssistantChatDialog(
                                  settings: widget.settings),
                            );
                          },
                          tooltip: PosLocalization.tr(
                              'Smart AI Business Assistant',
                              settings: widget.settings),
                        ),

                        // Touch-Friendly Mode Toggle Button
                        ValueListenableBuilder<bool>(
                          valueListenable: ThemeService.touchFriendlyNotifier,
                          builder: (context, touchOn, _) {
                            return _squareBtn(
                              icon: Icon(
                                Icons.touch_app_rounded,
                                color: touchOn
                                    ? const Color(0xFF4F46E5)
                                    : const Color(0xFF64748B),
                                size: 18,
                              ),
                              onTap: () => ThemeService.toggleTouchFriendly(),
                              tooltip: touchOn
                                  ? PosLocalization.tr(
                                      'Touch-Friendly Mode: ON (Click for Standard Density)',
                                      settings: widget.settings)
                                  : PosLocalization.tr(
                                      'Touch-Friendly Mode: OFF (Click for Larger Touch Targets)',
                                      settings: widget.settings),
                            );
                          },
                        ),

                        // Dark / Light Mode Toggle Button
                        ValueListenableBuilder<ThemeMode>(
                          valueListenable: ThemeService.themeModeNotifier,
                          builder: (context, mode, _) {
                            final isDark = mode == ThemeMode.dark;
                            return _squareBtn(
                              icon: Icon(
                                isDark
                                    ? Icons.light_mode_rounded
                                    : Icons.dark_mode_rounded,
                                color: isDark
                                    ? Colors.amberAccent
                                    : const Color(0xFF4F46E5),
                                size: 18,
                              ),
                              onTap: () => ThemeService.toggleTheme(),
                              tooltip: isDark
                                  ? PosLocalization.tr('Switch to Light Mode',
                                      settings: widget.settings)
                                  : PosLocalization.tr('Switch to Dark Mode',
                                      settings: widget.settings),
                            );
                          },
                        ),

                        // Developer & Support Info Button
                        _squareBtn(
                          icon: const Icon(
                            Icons.help_outline_rounded,
                            color: Color(0xFF4F46E5),
                            size: 18,
                          ),
                          onTap: () => AboutDeveloperDialog.show(
                            context,
                            settings: widget.settings,
                          ),
                          tooltip: PosLocalization.tr(
                              'About Developer & Support (Webpixels)',
                              settings: widget.settings),
                        ),

                        // Online / Offline & Pending Sync Queue Pill (Only when Cloud Sync module is enabled)
                        if (widget.settings
                            .isModuleEnabled(BusinessSettings.moduleCloudSync))
                          ValueListenableBuilder<SyncStatusInfo>(
                            valueListenable: CloudSyncService.syncNotifier,
                            builder: (context, syncInfo, _) {
                              final isOffline = widget.settings.isOfflineOnly;
                              final isSyncing =
                                  syncInfo.state == SyncState.syncing;
                              final isError = syncInfo.state == SyncState.error;

                              IconData iconData;
                              Color statusColor;
                              String statusLabel;
                              String tooltipText;

                              if (isOffline) {
                                iconData = Icons.cloud_off_rounded;
                                statusColor = const Color(0xFF64748B);
                                statusLabel = PosLocalization.tr('Offline',
                                    settings: widget.settings);
                                tooltipText = PosLocalization.tr(
                                    'Offline-First Mode: Local SQLite database active',
                                    settings: widget.settings);
                              } else if (isSyncing) {
                                iconData = Icons.sync_rounded;
                                statusColor = const Color(0xFF6366F1);
                                statusLabel = PosLocalization.tr('Syncing',
                                    settings: widget.settings);
                                tooltipText = PosLocalization.tr(
                                    'Synchronizing pending changes...',
                                    settings: widget.settings);
                              } else if (syncInfo.pendingCount > 0 || isError) {
                                iconData = Icons.cloud_upload_rounded;
                                statusColor = const Color(0xFFD97706);
                                statusLabel = PosLocalization.trParams(
                                  '{count} Pending',
                                  {'count': '${syncInfo.pendingCount}'},
                                  settings: widget.settings,
                                );
                                tooltipText = isError
                                    ? PosLocalization.trParams(
                                        'Sync Offline/Error: {count} pending changes queued (Click to Retry)',
                                        {'count': '${syncInfo.pendingCount}'},
                                        settings: widget.settings,
                                      )
                                    : PosLocalization.trParams(
                                        'Pending Sync Queue: {count} item(s) waiting (Click to Sync)',
                                        {'count': '${syncInfo.pendingCount}'},
                                        settings: widget.settings,
                                      );
                              } else {
                                iconData = Icons.cloud_done_rounded;
                                statusColor = const Color(0xFF10B981);
                                statusLabel = PosLocalization.tr('Online',
                                    settings: widget.settings);
                                tooltipText = PosLocalization.tr(
                                    'Online & Synchronized (Click to Verify)',
                                    settings: widget.settings);
                              }

                              return Padding(
                                padding: const EdgeInsets.only(right: 6),
                                child: Tooltip(
                                  message: tooltipText,
                                  child: InkWell(
                                    onTap: () async {
                                      if (isOffline) {
                                        AppToast.of(context).showSnackBar(
                                          SnackBar(
                                            content: Text(PosLocalization.tr(
                                                'Offline SQLite Database active. All sales & stock changes are safely queued locally.',
                                                settings: widget.settings)),
                                            duration:
                                                const Duration(seconds: 2),
                                            behavior: SnackBarBehavior.floating,
                                          ),
                                        );
                                      } else {
                                        AppToast.of(context).showSnackBar(
                                          SnackBar(
                                            content: Text(PosLocalization.tr(
                                                'Starting synchronization with Cloud/MySQL...',
                                                settings: widget.settings)),
                                            duration:
                                                const Duration(seconds: 1),
                                            behavior: SnackBarBehavior.floating,
                                          ),
                                        );
                                        await CloudSyncService.syncNow(
                                            widget.settings);
                                      }
                                    },
                                    borderRadius: BorderRadius.circular(8),
                                    child: Container(
                                      height: 36,
                                      padding: EdgeInsets.symmetric(
                                          horizontal: showSyncLabel ? 10 : 8),
                                      decoration: BoxDecoration(
                                        color:
                                            statusColor.withValues(alpha: 0.12),
                                        borderRadius: BorderRadius.circular(8),
                                        border: Border.all(
                                            color: statusColor.withValues(
                                                alpha: 0.45)),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(iconData,
                                              color: statusColor, size: 16),
                                          if (showSyncLabel) ...[
                                            const SizedBox(width: 6),
                                            Text(
                                              statusLabel,
                                              style: TextStyle(
                                                color: statusColor,
                                                fontWeight: FontWeight.w800,
                                                fontSize: 11.5,
                                              ),
                                            ),
                                          ] else if (syncInfo.pendingCount >
                                              0) ...[
                                            const SizedBox(width: 4),
                                            Text(
                                              '${syncInfo.pendingCount}',
                                              style: TextStyle(
                                                color: statusColor,
                                                fontWeight: FontWeight.w900,
                                                fontSize: 10.5,
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),

                        // Stock Shortage & Expiry Alert Notification Bell
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: Tooltip(
                            message: PosLocalization.trParams(
                              'Inventory Alerts: {low} low stock, {exp} expiring',
                              {
                                'low': '${_alertProducts.length}',
                                'exp': '${_expiringProducts.length}',
                              },
                              settings: widget.settings,
                            ),
                            child: InkWell(
                              onTap: _showInventoryAlertsDialog,
                              borderRadius: BorderRadius.circular(8),
                              child: Container(
                                width: 36,
                                height: 36,
                                decoration: BoxDecoration(
                                  color: (_alertProducts.isNotEmpty ||
                                          _expiringProducts.isNotEmpty)
                                      ? (isDark
                                          ? const Color(0xFF7F1D1D)
                                              .withValues(alpha: 0.4)
                                          : const Color(0xFFFEF2F2))
                                      : (isDark
                                          ? const Color(0xFF1E293B)
                                          : const Color(0xFFF8FAFC)),
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color: (_alertProducts.isNotEmpty ||
                                            _expiringProducts.isNotEmpty)
                                        ? (isDark
                                            ? const Color(0xFF991B1B)
                                            : const Color(0xFFFECACA))
                                        : (isDark
                                            ? const Color(0xFF334155)
                                            : const Color(0xFFE2E8F0)),
                                  ),
                                ),
                                child: Stack(
                                  alignment: Alignment.center,
                                  children: [
                                    Icon(
                                      Icons.notifications_active_outlined,
                                      size: 19,
                                      color: (_alertProducts.isNotEmpty ||
                                              _expiringProducts.isNotEmpty)
                                          ? (isDark
                                              ? const Color(0xFFFCA5A5)
                                              : const Color(0xFFDC2626))
                                          : (isDark
                                              ? const Color(0xFF94A3B8)
                                              : const Color(0xFF475569)),
                                    ),
                                    if (_alertProducts.isNotEmpty ||
                                        _expiringProducts.isNotEmpty)
                                      Positioned(
                                        top: 5,
                                        right: 5,
                                        child: Container(
                                          width: 8,
                                          height: 8,
                                          decoration: const BoxDecoration(
                                            color: Color(0xFFDC2626),
                                            shape: BoxShape.circle,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),

                        // One-click Urdu/English Keyboard Toggle Pill (when Primary Urdu + Auto Urdu Keyboard active)
                        if (widget.settings.activePrimaryLanguage == 'ur' &&
                            widget.settings.autoUrduKeyboard)
                          ValueListenableBuilder<bool>(
                            valueListenable: UrduKeyboardService
                                .phoneticModeOverrideNotifier,
                            builder: (context, phoneticOn, _) {
                              UrduKeyboardService.ensureOsLayoutSyncListener();
                              return Padding(
                                padding: const EdgeInsets.only(right: 8),
                                child: Tooltip(
                                  message: PosLocalization.tr(
                                    'Toggle Urdu / English Typing Mode (Win + Space)',
                                    settings: widget.settings,
                                  ),
                                  child: InkWell(
                                    onTap: () {
                                      UrduKeyboardService.toggleWithWinSpace(
                                          widget.settings);
                                    },
                                    borderRadius: BorderRadius.circular(8),
                                    child: Container(
                                      height: 36,
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 10),
                                      decoration: BoxDecoration(
                                        color: phoneticOn
                                            ? const Color(0xFF059669)
                                                .withValues(alpha: 0.14)
                                            : (isDark
                                                ? const Color(0xFF1E293B)
                                                : const Color(0xFFF8FAFC)),
                                        borderRadius: BorderRadius.circular(8),
                                        border: Border.all(
                                          color: phoneticOn
                                              ? const Color(0xFF10B981)
                                              : (isDark
                                                  ? const Color(0xFF334155)
                                                  : const Color(0xFFE2E8F0)),
                                        ),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            Icons.keyboard_rounded,
                                            size: 16,
                                            color: phoneticOn
                                                ? const Color(0xFF10B981)
                                                : (isDark
                                                    ? const Color(0xFF94A3B8)
                                                    : const Color(0xFF64748B)),
                                          ),
                                          const SizedBox(width: 5),
                                          Text(
                                            phoneticOn ? 'اردو' : 'EN',
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w800,
                                              color: phoneticOn
                                                  ? const Color(0xFF10B981)
                                                  : (isDark
                                                      ? Colors.white
                                                      : const Color(
                                                          0xFF334155)),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),

                        // Prominent POS Button
                        if (RoutePermissions.canAccess(
                          user,
                          AppRoute.posTerminal,
                          settings: widget.settings,
                        ))
                          Padding(
                            padding: const EdgeInsets.only(right: 12),
                            child: Material(
                              color: Colors.transparent,
                              child: InkWell(
                                onTap: widget.onOpenPos,
                                borderRadius: BorderRadius.circular(8),
                                child: Container(
                                  height: 38,
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 16),
                                  decoration: BoxDecoration(
                                    gradient: const LinearGradient(
                                      colors: [
                                        Color(0xFF4F46E5),
                                        Color(0xFF4338CA)
                                      ],
                                    ),
                                    borderRadius: BorderRadius.circular(8),
                                    boxShadow: const [
                                      BoxShadow(
                                        color: Color(0x334F46E5),
                                        blurRadius: 6,
                                        offset: Offset(0, 2),
                                      ),
                                    ],
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        widget.settings.isRestaurant
                                            ? Icons.table_restaurant_rounded
                                            : widget.settings.isRepair
                                                ? Icons.build_circle_outlined
                                                : widget.settings.isHotel
                                                    ? Icons.hotel_rounded
                                                    : widget.settings.isGym
                                                        ? Icons
                                                            .fitness_center_rounded
                                                        : Icons.bolt_rounded,
                                        color: Colors.amber,
                                        size: 17,
                                      ),
                                      const SizedBox(width: 6),
                                      Text(
                                        PosLocalization.tr(
                                          widget.settings.isRestaurant
                                              ? 'Tables (POS)'
                                              : widget.settings.isRepair
                                                  ? 'Jobs (POS)'
                                                  : widget.settings.isHotel
                                                      ? 'Rooms (POS)'
                                                      : widget.settings.isGym
                                                          ? 'Gym (POS)'
                                                          : 'POS',
                                          settings: widget.settings,
                                        ),
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontWeight: FontWeight.w700,
                                          fontSize: 13,
                                          letterSpacing: 0.2,
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      const Text(
                                        'F1',
                                        style: TextStyle(
                                          color: Colors.white60,
                                          fontWeight: FontWeight.w600,
                                          fontSize: 11,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),

                        // Dynamic Profile Pill & Logout Menu
                        ValueListenableBuilder<User?>(
                          valueListenable: AuthService.currentUserNotifier,
                          builder: (context, user, _) {
                            final displayName =
                                (user != null && user.name.isNotEmpty)
                                    ? user.name
                                    : 'System Operator';
                            final roleName =
                                (user?.role ?? 'operator').toUpperCase();
                            final initials = displayName
                                .split(' ')
                                .map((w) => w.isNotEmpty ? w[0] : '')
                                .take(2)
                                .join();

                            return SmartPopupMenu<String>(
                              tooltip: PosLocalization.tr(
                                  'Account & Session Options',
                                  settings: widget.settings),
                              minWidth: 230,
                              onSelected: (val) async {
                                if (val == 'business_settings') {
                                  widget.onOpenSettings?.call();
                                  return;
                                }
                                if (val == 'profile') {
                                  showDialog(
                                    context: context,
                                    builder: (ctx) => AlertDialog(
                                      shape: RoundedRectangleBorder(
                                          borderRadius:
                                              BorderRadius.circular(14)),
                                      title: Row(
                                        children: [
                                          CircleAvatar(
                                            radius: 18,
                                            backgroundColor:
                                                const Color(0xFF4F46E5),
                                            child: Text(
                                              initials.isNotEmpty
                                                  ? initials
                                                  : 'OP',
                                              style: const TextStyle(
                                                  color: Colors.white,
                                                  fontWeight: FontWeight.bold),
                                            ),
                                          ),
                                          const SizedBox(width: 10),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(displayName,
                                                    style: const TextStyle(
                                                        fontSize: 15,
                                                        fontWeight:
                                                            FontWeight.bold)),
                                                Text(
                                                    PosLocalization.trParams(
                                                      'Role: {role}',
                                                      {
                                                        'role':
                                                            PosLocalization.tr(
                                                                roleName,
                                                                settings: widget
                                                                    .settings),
                                                      },
                                                      settings: widget.settings,
                                                    ),
                                                    style: const TextStyle(
                                                        fontSize: 11,
                                                        color:
                                                            Color(0xFF64748B))),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                      content: SizedBox(
                                        width: 420,
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                                PosLocalization.trParams(
                                                  'Username: @{username}',
                                                  {
                                                    'username':
                                                        user?.username ??
                                                            'operator',
                                                  },
                                                  settings: widget.settings,
                                                ),
                                                style: const TextStyle(
                                                    fontSize: 13)),
                                            if (user != null &&
                                                user.email.isNotEmpty)
                                              Text(
                                                  PosLocalization.trParams(
                                                    'Email: {email}',
                                                    {'email': user.email},
                                                    settings: widget.settings,
                                                  ),
                                                  style: const TextStyle(
                                                      fontSize: 13)),
                                            const SizedBox(height: 12),
                                            Text(
                                                PosLocalization.tr(
                                                    'Active Role Capabilities:',
                                                    settings: widget.settings),
                                                style: const TextStyle(
                                                    fontWeight: FontWeight.bold,
                                                    fontSize: 12)),
                                            const SizedBox(height: 6),
                                            Wrap(
                                              spacing: 6,
                                              runSpacing: 6,
                                              children: [
                                                'pos.sell',
                                                'sale.delete',
                                                'product.create',
                                                'purchase.create',
                                                'expense.add',
                                                'report.view',
                                                'user.manage',
                                                'settings.manage',
                                              ]
                                                  .where((perm) =>
                                                      user != null &&
                                                      user.hasPermission(perm))
                                                  .map((perm) => Chip(
                                                        visualDensity:
                                                            VisualDensity
                                                                .compact,
                                                        label: Text(perm,
                                                            style:
                                                                const TextStyle(
                                                                    fontSize:
                                                                        11)),
                                                      ))
                                                  .toList(),
                                            ),
                                          ],
                                        ),
                                      ),
                                      actions: [
                                        if (user != null)
                                          TextButton.icon(
                                            icon: const Icon(
                                                Icons.lock_reset_rounded,
                                                size: 16),
                                            onPressed: () {
                                              Navigator.pop(ctx);
                                              _showSelfChangePasswordDialog();
                                            },
                                            label: Text(PosLocalization.tr(
                                                'Change Password',
                                                settings: widget.settings)),
                                          ),
                                        if (RoutePermissions.canAccess(
                                          user,
                                          AppRoute.settings,
                                          settings: widget.settings,
                                        ))
                                          TextButton(
                                            onPressed: () {
                                              Navigator.pop(ctx);
                                              widget.onOpenSettings?.call();
                                            },
                                            child: Text(PosLocalization.tr(
                                                'Business Settings',
                                                settings: widget.settings)),
                                          ),
                                        ElevatedButton(
                                          onPressed: () => Navigator.pop(ctx),
                                          child: Text(PosLocalization.tr(
                                              'Close',
                                              settings: widget.settings)),
                                        ),
                                      ],
                                    ),
                                  );
                                  return;
                                }
                                if (val == 'logout') {
                                  final confirm = await showDialog<bool>(
                                    context: context,
                                    builder: (ctx) => AlertDialog(
                                      title: Row(
                                        children: [
                                          const Icon(Icons.logout_rounded,
                                              color: Colors.red),
                                          const SizedBox(width: 8),
                                          Text(PosLocalization.tr(
                                              'Confirm Logout',
                                              settings: widget.settings)),
                                        ],
                                      ),
                                      content: Text(PosLocalization.tr(
                                          'Are you sure you want to end your current terminal session?',
                                          settings: widget.settings)),
                                      actions: [
                                        TextButton(
                                            onPressed: () =>
                                                Navigator.pop(ctx, false),
                                            child: Text(PosLocalization.tr(
                                                'Cancel',
                                                settings: widget.settings))),
                                        ElevatedButton(
                                          style: ElevatedButton.styleFrom(
                                              backgroundColor: Colors.red,
                                              foregroundColor: Colors.white),
                                          onPressed: () =>
                                              Navigator.pop(ctx, true),
                                          child: Text(PosLocalization.tr(
                                              'Logout',
                                              settings: widget.settings)),
                                        ),
                                      ],
                                    ),
                                  );
                                  if (confirm == true) {
                                    await AuthService.logout();
                                  }
                                }
                              },
                              items: [
                                SmartPopupMenuHeader<String>(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        displayName,
                                        style: TextStyle(
                                            fontWeight: FontWeight.bold,
                                            fontSize: 14,
                                            color: isDark
                                                ? Colors.white
                                                : const Color(0xFF0F172A)),
                                      ),
                                      Text(
                                        '${(user != null && user.email.isNotEmpty) ? user.email : '@${user?.username ?? 'operator'}'} • $roleName',
                                        style: const TextStyle(
                                            fontSize: 11,
                                            color: Color(0xFF94A3B8)),
                                      ),
                                    ],
                                  ),
                                ),
                                const SmartPopupMenuDivider<String>(),
                                SmartPopupMenuItem<String>(
                                  value: 'business_settings',
                                  icon: Icons.storefront_outlined,
                                  label: PosLocalization.trParams(
                                    'Business: {name}',
                                    {
                                      'name': PosLocalization.tr(
                                        widget.settings.businessTypeDisplayName
                                            .split('/')
                                            .first
                                            .trim(),
                                        settings: widget.settings,
                                      )
                                    },
                                    settings: widget.settings,
                                  ),
                                  fontWeight: FontWeight.w600,
                                ),
                                SmartPopupMenuItem<String>(
                                  value: 'profile',
                                  icon: Icons.person_outline,
                                  label: PosLocalization.tr(
                                      'My Profile & Roles',
                                      settings: widget.settings),
                                ),
                                SmartPopupMenuItem<String>(
                                  value: 'logout',
                                  icon: Icons.logout_rounded,
                                  label: PosLocalization.tr(
                                      'Log Out / Exit Session',
                                      settings: widget.settings),
                                  color: Colors.red,
                                  fontWeight: FontWeight.bold,
                                ),
                              ],
                              child: Container(
                                constraints:
                                    const BoxConstraints(minHeight: 38),
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 10, vertical: 3),
                                decoration: BoxDecoration(
                                  color: isDark
                                      ? const Color(0xFF1E293B)
                                      : const Color(0xFFF8FAFC),
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                      color: isDark
                                          ? const Color(0xFF334155)
                                          : const Color(0xFFE2E8F0)),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    CircleAvatar(
                                      radius: 12,
                                      backgroundColor: const Color(0xFFEEF2FF),
                                      child: Text(
                                        initials.isNotEmpty ? initials : 'AD',
                                        style: const TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.bold,
                                          color: Color(0xFF4F46E5),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Column(
                                      mainAxisSize: MainAxisSize.min,
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          displayName,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: isDark
                                                ? Colors.white
                                                : const Color(0xFF0F172A),
                                            fontWeight: FontWeight.bold,
                                            fontSize: 12,
                                            height: 1.15,
                                          ),
                                        ),
                                        Text(
                                          PosLocalization.tr(roleName,
                                              settings: widget.settings),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            color: Color(0xFF94A3B8),
                                            fontWeight: FontWeight.w500,
                                            fontSize: 10,
                                            height: 1.15,
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(width: 4),
                                    const Icon(
                                        Icons.keyboard_arrow_down_rounded,
                                        color: Color(0xFF94A3B8),
                                        size: 16),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
