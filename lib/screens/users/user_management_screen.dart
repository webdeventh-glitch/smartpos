import 'package:flutter/material.dart';
import '../../widgets/app_toast.dart';
import '../../models/models.dart';
import '../../services/app_logger.dart';
import '../../services/auth_service.dart';
import '../../services/database_service.dart';
import '../../services/localization_service.dart';
import '../../utils/input_validators.dart';
import '../../widgets/smart_menu_dropdown.dart';

class UserManagementScreen extends StatefulWidget {
  final BusinessSettings settings;

  const UserManagementScreen({super.key, required this.settings});

  @override
  State<UserManagementScreen> createState() => _UserManagementScreenState();
}

class _UserManagementScreenState extends State<UserManagementScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  List<User> _users = [];
  List<AppRole> _roles = [];
  List<BusinessLocation> _locations = [];
  bool _loading = true;
  String _searchQuery = '';
  String _selectedRoleFilter = 'All';

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _loadUsers();
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _loadUsers() async {
    setState(() => _loading = true);
    try {
      final db = await DatabaseService.initialize();
      final list = await db.getUsers();
      final roles = await db.getRoles();
      final locs = await db.getBusinessLocations();
      if (mounted) {
        setState(() {
          _users = list;
          _roles = roles;
          _locations = locs;
          _loading = false;
        });
      }
    } catch (e, st) {
      AppLogger.error('UserManagementScreen', 'Failed to load users', e, st);
      if (mounted) setState(() => _loading = false);
    }
  }

  List<User> get _filteredUsers {
    return _users.where((u) {
      if (_selectedRoleFilter != 'All' &&
          u.role.toLowerCase() != _selectedRoleFilter.toLowerCase()) {
        return false;
      }
      if (_searchQuery.isNotEmpty) {
        final q = _searchQuery.toLowerCase();
        final matchesName = u.name.toLowerCase().contains(q);
        final matchesUsername = u.username.toLowerCase().contains(q);
        final matchesEmail = u.email.toLowerCase().contains(q);
        final matchesPhone = u.phone.toLowerCase().contains(q);
        final matchesRole = u.role.toLowerCase().contains(q);
        if (!matchesName &&
            !matchesUsername &&
            !matchesEmail &&
            !matchesPhone &&
            !matchesRole) {
          return false;
        }
      }
      return true;
    }).toList();
  }

  bool get _actorIsSuperAdmin => AuthService.currentUser?.isSuperAdmin == true;

  static bool _isPrivilegedRole(String role) {
    final r = role.trim().toLowerCase();
    return r == 'superadmin' || r == 'owner' || r == 'admin';
  }

  // =========================================================================
  // 1. ADD NEW USER
  // =========================================================================
  void _showAddUserDialog() {
    if (AuthService.currentUser == null) {
      AppToast.of(context).showSnackBar(
        const SnackBar(
          content: Text('Permission denied: Authentication required.'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }
    final actorIsSuperAdmin = _actorIsSuperAdmin;
    final allowedRoles = _roles
        .where((r) => actorIsSuperAdmin || !_isPrivilegedRole(r.name))
        .toList();
    final nameCtrl = TextEditingController();
    final usernameCtrl = TextEditingController();
    final passwordCtrl = TextEditingController();
    final emailCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final salaryCtrl = TextEditingController(text: '35000');
    bool includeInPayroll = true;
    bool mustChangePassword = true;
    String role = 'salesman';
    String branch = widget.settings.branchName.isNotEmpty
        ? widget.settings.branchName
        : 'Main Branch HQ';

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          title: Row(
            children: [
              const ContainerIcon(
                  icon: Icons.person_add_alt_1_rounded,
                  color: Color(0xFF4F46E5)),
              const SizedBox(width: 10),
              Text(PosLocalization.tr('Create New Staff / Salesman'),
                  style: const TextStyle(
                      fontWeight: FontWeight.bold, fontSize: 17)),
            ],
          ),
          content: SizedBox(
            width: 480,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: nameCtrl,
                    inputFormatters: InputValidators.titleCaseFormatters,
                    decoration: InputDecoration(
                        labelText:
                            PosLocalization.tr('Full Name * (e.g. Ali Raza)'),
                        isDense: true,
                        border: const OutlineInputBorder()),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: usernameCtrl,
                          inputFormatters: InputValidators.usernameFormatters,
                          decoration: InputDecoration(
                              labelText:
                                  PosLocalization.tr('Username (Login ID) *'),
                              isDense: true,
                              border: const OutlineInputBorder()),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: passwordCtrl,
                          obscureText: true,
                          decoration: InputDecoration(
                              labelText: PosLocalization.tr('Password *'),
                              isDense: true,
                              border: const OutlineInputBorder()),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: Builder(builder: (context) {
                          final roleMap = allowedRoles.isNotEmpty
                              ? {
                                  for (final r in allowedRoles)
                                    r.name: r.displayName
                                }
                              : <String, String>{
                                  'salesman': PosLocalization.tr(
                                      'Salesman (Counter / Field)'),
                                  'cashier': PosLocalization.tr(
                                      'Cashier (Front Desk)'),
                                  'manager': PosLocalization.tr(
                                      'Store Manager / Supervisor'),
                                  if (actorIsSuperAdmin)
                                    'admin': PosLocalization.tr(
                                        'Admin (Operations)'),
                                  if (actorIsSuperAdmin)
                                    'superadmin': PosLocalization.tr(
                                        'Owner / Super Admin'),
                                };
                          final currentRole = roleMap.containsKey(role)
                              ? role
                              : roleMap.keys.first;
                          return SmartMenuDropdown<String>(
                            value: currentRole,
                            items: roleMap.keys.toList(),
                            decoration: InputDecoration(
                                labelText:
                                    PosLocalization.tr('Role / Designation'),
                                isDense: true,
                                border: const OutlineInputBorder()),
                            labelBuilder: (k) => roleMap[k] ?? k,
                            onChanged: (val) => setDlgState(() => role = val),
                          );
                        }),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Builder(builder: (context) {
                          final branchItems = _locations.isNotEmpty
                              ? _locations.map((l) => l.name).toList()
                              : [branch];
                          final currentBranch = branchItems.contains(branch)
                              ? branch
                              : branchItems.first;
                          return SmartMenuDropdown<String>(
                            value: currentBranch,
                            items: branchItems,
                            decoration: const InputDecoration(
                                labelText: 'Assigned Branch',
                                isDense: true,
                                border: OutlineInputBorder()),
                            labelBuilder: (val) => val,
                            onChanged: (val) => setDlgState(() => branch = val),
                          );
                        }),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: emailCtrl,
                          decoration: const InputDecoration(
                              labelText: 'Email Address',
                              isDense: true,
                              border: OutlineInputBorder()),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: phoneCtrl,
                          decoration: const InputDecoration(
                              labelText: 'Mobile Phone',
                              isDense: true,
                              border: OutlineInputBorder()),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    value: mustChangePassword,
                    onChanged: (v) =>
                        setDlgState(() => mustChangePassword = v ?? true),
                    title: Text(
                      PosLocalization.tr(
                          'Require password change on first login'),
                      style: const TextStyle(
                          fontSize: 12, fontWeight: FontWeight.w600),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFF059669).withValues(alpha: 0.06),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                          color:
                              const Color(0xFF059669).withValues(alpha: 0.28)),
                    ),
                    child: Column(
                      children: [
                        SwitchListTile.adaptive(
                          contentPadding: EdgeInsets.zero,
                          dense: true,
                          value: includeInPayroll,
                          activeThumbColor: const Color(0xFF059669),
                          onChanged: (v) =>
                              setDlgState(() => includeInPayroll = v),
                          title: Text(
                            PosLocalization.tr(
                                'Include in HR Attendance & Monthly Payroll'),
                            style: const TextStyle(
                                fontSize: 12, fontWeight: FontWeight.bold),
                          ),
                          subtitle: Text(
                            PosLocalization.tr(
                                'Automatically creates HR record & monthly salary entry.'),
                            style: const TextStyle(fontSize: 11),
                          ),
                        ),
                        if (includeInPayroll) ...[
                          const SizedBox(height: 8),
                          TextField(
                            controller: salaryCtrl,
                            keyboardType: TextInputType.number,
                            decoration: InputDecoration(
                              labelText:
                                  PosLocalization.tr('Monthly Basic Salary'),
                              isDense: true,
                              border: const OutlineInputBorder(),
                              prefixIcon:
                                  const Icon(Icons.payments_outlined, size: 18),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEEF2FF),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFFC7D2FE)),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.info_outline,
                            color: Color(0xFF4F46E5), size: 18),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            PosLocalization.tr(
                                'Permissions will be auto-configured based on the selected role. You can customize fine-grained authorizations at any time.'),
                            style: const TextStyle(
                                fontSize: 11,
                                color: Color(0xFF3730A3),
                                height: 1.3),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(PosLocalization.tr('Cancel'))),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF4F46E5),
                foregroundColor: Colors.white,
                padding:
                    const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8)),
              ),
              onPressed: () async {
                final name = InputValidators.toTitleCase(nameCtrl.text.trim());
                final username = usernameCtrl.text.trim();
                final pass = passwordCtrl.text.trim();
                final email = emailCtrl.text.trim();
                final phone = phoneCtrl.text.trim();

                final nameErr = InputValidators.personOrTitleName(
                  name,
                  label: 'Full Name',
                );
                if (nameErr != null) {
                  AppToast.of(context).showSnackBar(
                    SnackBar(
                        content: Text(nameErr), backgroundColor: Colors.red),
                  );
                  return;
                }
                final userErr = InputValidators.username(username);
                if (userErr != null) {
                  AppToast.of(context).showSnackBar(
                    SnackBar(
                        content: Text(userErr), backgroundColor: Colors.red),
                  );
                  return;
                }
                final phoneErr = InputValidators.phone(phone);
                if (phoneErr != null) {
                  AppToast.of(context).showSnackBar(
                    SnackBar(
                        content: Text(phoneErr), backgroundColor: Colors.red),
                  );
                  return;
                }
                final emailErr = InputValidators.email(email);
                if (emailErr != null) {
                  AppToast.of(context).showSnackBar(
                    SnackBar(
                        content: Text(emailErr), backgroundColor: Colors.red),
                  );
                  return;
                }

                final strengthErr = AuthService.validatePasswordStrength(
                  pass,
                  username: username,
                );
                if (strengthErr != null) {
                  AppToast.of(context).showSnackBar(
                    SnackBar(
                        content: Text(strengthErr),
                        backgroundColor: Colors.red),
                  );
                  return;
                }

                // Check for duplicate username
                if (_users.any((u) =>
                    u.username.toLowerCase() == username.toLowerCase())) {
                  AppToast.of(context).showSnackBar(
                    SnackBar(
                        content: Text(PosLocalization.tr(
                            'This username is already taken! Choose another.')),
                        backgroundColor: Colors.red),
                  );
                  return;
                }

                final isAdm = role == 'superadmin' || role == 'admin';
                final isMgr = role == 'manager';
                final matchedLoc =
                    _locations.where((l) => l.name == branch).firstOrNull;
                final matchedRole = _roles
                    .where((r) => r.name.toLowerCase() == role.toLowerCase())
                    .firstOrNull;

                final newUser = User(
                  name: name,
                  username: username,
                  password: AuthService.hashPassword(pass),
                  email: emailCtrl.text.trim(),
                  phone: phoneCtrl.text.trim(),
                  role: role,
                  roleId: matchedRole?.id,
                  status: 'active',
                  branchId: matchedLoc?.id ?? 1,
                  branchName: branch,
                  canEditPrice: isAdm || isMgr,
                  canGiveDiscount: true,
                  maxDiscountPercent: isAdm ? 100.0 : (isMgr ? 20.0 : 5.0),
                  canViewCostPrice: isAdm || isMgr,
                  canDeleteSale: isAdm || isMgr,
                  canProcessReturn: isAdm || isMgr,
                  canAccessKhata: true,
                  canAccessInventory: isAdm || isMgr,
                  canAccessReports: isAdm || isMgr,
                  canAccessSettings: isAdm,
                  canManageUsers: isAdm,
                  mustChangePassword: mustChangePassword,
                  passwordChangedAt: DateTime.now().toIso8601String(),
                );

                try {
                  final db = await DatabaseService.initialize();
                  final newUserId = await db.addUser(newUser);
                  if (includeInPayroll) {
                    final parsedSal =
                        double.tryParse(salaryCtrl.text.trim()) ?? 0.0;
                    await db.syncUserToHrmEmployee(
                      newUser.copyWith(id: newUserId),
                      includeInPayroll: true,
                      salary: parsedSal < 0 ? 0.0 : parsedSal,
                    );
                  }
                  if (ctx.mounted) Navigator.pop(ctx);
                  _loadUsers();

                  if (!mounted) return;
                  AppToast.of(context).showSnackBar(
                    SnackBar(
                      content: Text(PosLocalization.trParams(
                          'Staff account for "{name}" created successfully!',
                          {'name': name})),
                      backgroundColor: const Color(0xFF10B981),
                    ),
                  );
                } catch (e, st) {
                  AppLogger.error('UserManagement',
                      'Failed creating user "$username"', e, st);
                  if (mounted) {
                    await AppErrorHandler.showErrorDialog(
                      context,
                      title: 'Create User Failed',
                      message: 'Could not create user "$username".',
                      error: e,
                      stackTrace: st,
                      tag: 'UserManagement',
                    );
                  }
                }
              },
              child: Text(PosLocalization.tr('Save & Create Account'),
                  style: const TextStyle(fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      ),
    );
  }

  // =========================================================================
  // 2. EDIT USER DETAILS & RESET PASSWORD
  // =========================================================================
  Future<void> _showEditUserDialog(User user) async {
    final actor = AuthService.currentUser;
    if (actor == null) {
      AppToast.of(context).showSnackBar(
        const SnackBar(
          content: Text('Permission denied: Authentication required.'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }
    final actorIsSuperAdmin = _actorIsSuperAdmin;
    if (!actorIsSuperAdmin && _isPrivilegedRole(user.role)) {
      AppToast.of(context).showSnackBar(
        const SnackBar(
          content: Text(
              'Permission denied: Only SuperAdmin can edit or reset Admin/SuperAdmin accounts.'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }
    final isEditingSelf = actor.id == user.id ||
        actor.username.toLowerCase() == user.username.toLowerCase();
    final allowedRoles = _roles
        .where((r) =>
            actorIsSuperAdmin ||
            !_isPrivilegedRole(r.name) ||
            r.name.toLowerCase() == user.role.toLowerCase())
        .toList();

    final db = await DatabaseService.initialize();
    final linkedHrm = user.id != null
        ? await db.getHrmEmployeeForUser(user.id!, fallbackName: user.name)
        : null;
    if (!mounted) return;

    final nameCtrl = TextEditingController(text: user.name);
    final emailCtrl = TextEditingController(text: user.email);
    final phoneCtrl = TextEditingController(text: user.phone);
    final newPassCtrl = TextEditingController();
    final existingSal = (linkedHrm?['salary'] as num?)?.toDouble();
    final salaryCtrl = TextEditingController(
      text: existingSal != null ? existingSal.toStringAsFixed(0) : '35000',
    );
    bool includeInPayroll = linkedHrm != null;
    bool requireChangeOnReset = true;
    bool clearLockout = false;
    String role = user.role;
    String status = user.status;
    String branch = user.branchName.isNotEmpty
        ? user.branchName
        : (widget.settings.branchName.isNotEmpty
            ? widget.settings.branchName
            : 'Main Branch HQ');

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          title: Row(
            children: [
              const ContainerIcon(
                  icon: Icons.edit_note_rounded, color: Color(0xFF0284C7)),
              const SizedBox(width: 10),
              Text(
                  PosLocalization.trParams(
                      'Edit User: {name}', {'name': user.name}),
                  style: const TextStyle(
                      fontWeight: FontWeight.bold, fontSize: 17)),
            ],
          ),
          content: SizedBox(
            width: 480,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: nameCtrl,
                    decoration: InputDecoration(
                        labelText: PosLocalization.tr('Full Name *'),
                        isDense: true,
                        border: const OutlineInputBorder()),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: Builder(builder: (context) {
                          final roleMap = allowedRoles.isNotEmpty
                              ? {
                                  for (final r in allowedRoles)
                                    r.name: r.displayName
                                }
                              : <String, String>{
                                  'salesman': PosLocalization.tr('Salesman'),
                                  'cashier': PosLocalization.tr('Cashier'),
                                  'manager':
                                      PosLocalization.tr('Store Manager'),
                                  if (actorIsSuperAdmin)
                                    'admin': PosLocalization.tr('Admin'),
                                  if (actorIsSuperAdmin)
                                    'superadmin': PosLocalization.tr(
                                        'Owner / Superadmin'),
                                };
                          final currentRole = roleMap.containsKey(role)
                              ? role
                              : roleMap.keys.first;
                          return SmartMenuDropdown<String>(
                            value: currentRole,
                            items: roleMap.keys.toList(),
                            enabled: !(!actorIsSuperAdmin && isEditingSelf),
                            decoration: InputDecoration(
                                labelText: PosLocalization.tr('Role'),
                                isDense: true,
                                border: const OutlineInputBorder()),
                            labelBuilder: (k) => roleMap[k] ?? k,
                            onChanged: (!actorIsSuperAdmin && isEditingSelf)
                                ? null
                                : (val) => setDlgState(() => role = val),
                          );
                        }),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: SmartMenuDropdown<String>(
                          value: status,
                          items: const ['active', 'inactive'],
                          enabled: !isEditingSelf,
                          decoration: InputDecoration(
                              labelText: PosLocalization.tr('Account Status'),
                              isDense: true,
                              border: const OutlineInputBorder()),
                          labelBuilder: (val) => val == 'inactive'
                              ? PosLocalization.tr('Disabled / Suspended')
                              : PosLocalization.tr('Active (Can Login)'),
                          onChanged: isEditingSelf
                              ? null
                              : (val) => setDlgState(() => status = val),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Builder(builder: (context) {
                    final branchItems = _locations.isNotEmpty
                        ? _locations.map((l) => l.name).toList()
                        : [branch];
                    final currentBranch = branchItems.contains(branch)
                        ? branch
                        : branchItems.first;
                    return SmartMenuDropdown<String>(
                      value: currentBranch,
                      items: branchItems,
                      decoration: InputDecoration(
                          labelText:
                              PosLocalization.tr('Assigned Branch / Location'),
                          isDense: true,
                          border: const OutlineInputBorder()),
                      labelBuilder: (val) => val,
                      onChanged: (val) => setDlgState(() => branch = val),
                    );
                  }),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: phoneCtrl,
                          decoration: InputDecoration(
                              labelText: PosLocalization.tr('Mobile Phone'),
                              isDense: true,
                              border: const OutlineInputBorder()),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: emailCtrl,
                          decoration: InputDecoration(
                              labelText: PosLocalization.tr('Email Address'),
                              isDense: true,
                              border: const OutlineInputBorder()),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: newPassCtrl,
                    obscureText: true,
                    onChanged: (_) => setDlgState(() {}),
                    decoration: InputDecoration(
                      labelText: PosLocalization.tr(
                          'Reset Password (leave blank to keep current)'),
                      isDense: true,
                      border: const OutlineInputBorder(),
                      prefixIcon:
                          const Icon(Icons.lock_reset_rounded, size: 20),
                    ),
                  ),
                  if (newPassCtrl.text.trim().isNotEmpty)
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      value: requireChangeOnReset,
                      onChanged: (v) =>
                          setDlgState(() => requireChangeOnReset = v ?? true),
                      title: Text(
                        PosLocalization.tr(
                            'Require password change on next login'),
                        style: const TextStyle(
                            fontSize: 12, fontWeight: FontWeight.w600),
                      ),
                    ),
                  if (user.lockedUntil != null && user.lockedUntil!.isNotEmpty)
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      value: clearLockout,
                      onChanged: (v) =>
                          setDlgState(() => clearLockout = v ?? false),
                      title: Text(
                        PosLocalization.tr(
                            'Unlock account (clear brute-force lockout)'),
                        style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFFD97706)),
                      ),
                    ),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFF059669).withValues(alpha: 0.06),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                          color:
                              const Color(0xFF059669).withValues(alpha: 0.28)),
                    ),
                    child: Column(
                      children: [
                        SwitchListTile.adaptive(
                          contentPadding: EdgeInsets.zero,
                          dense: true,
                          value: includeInPayroll,
                          activeThumbColor: const Color(0xFF059669),
                          onChanged: (v) =>
                              setDlgState(() => includeInPayroll = v),
                          title: Text(
                            PosLocalization.tr(
                                'Include in HR Attendance & Monthly Payroll'),
                            style: const TextStyle(
                                fontSize: 12, fontWeight: FontWeight.bold),
                          ),
                          subtitle: Text(
                            linkedHrm != null
                                ? PosLocalization.trParams('Linked HR ID: {id}',
                                    {'id': '${linkedHrm['empId']}'})
                                : PosLocalization.tr(
                                    'Syncs account with HR & Monthly Payroll.'),
                            style: const TextStyle(fontSize: 11),
                          ),
                        ),
                        if (includeInPayroll) ...[
                          const SizedBox(height: 8),
                          TextField(
                            controller: salaryCtrl,
                            keyboardType: TextInputType.number,
                            decoration: InputDecoration(
                              labelText:
                                  PosLocalization.tr('Monthly Basic Salary'),
                              isDense: true,
                              border: const OutlineInputBorder(),
                              prefixIcon:
                                  const Icon(Icons.payments_outlined, size: 18),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(PosLocalization.tr('Cancel'))),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF0284C7),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8)),
              ),
              onPressed: () async {
                final cleanName =
                    InputValidators.toTitleCase(nameCtrl.text.trim());
                final nameErr = InputValidators.personOrTitleName(
                  cleanName,
                  label: 'Full Name',
                );
                if (nameErr != null) {
                  AppToast.of(context).showSnackBar(
                    SnackBar(
                        content: Text(nameErr), backgroundColor: Colors.red),
                  );
                  return;
                }
                final phoneErr = InputValidators.phone(phoneCtrl.text.trim());
                if (phoneErr != null) {
                  AppToast.of(context).showSnackBar(
                    SnackBar(
                        content: Text(phoneErr), backgroundColor: Colors.red),
                  );
                  return;
                }
                final emailErr = InputValidators.email(emailCtrl.text.trim());
                if (emailErr != null) {
                  AppToast.of(context).showSnackBar(
                    SnackBar(
                        content: Text(emailErr), backgroundColor: Colors.red),
                  );
                  return;
                }
                final resetPassText = newPassCtrl.text.trim();
                if (resetPassText.isNotEmpty) {
                  final strengthErr = AuthService.validatePasswordStrength(
                    resetPassText,
                    username: user.username,
                  );
                  if (strengthErr != null) {
                    AppToast.of(context).showSnackBar(
                      SnackBar(
                          content: Text(strengthErr),
                          backgroundColor: Colors.red),
                    );
                    return;
                  }
                }
                final updatedPass = resetPassText.isNotEmpty
                    ? AuthService.hashPassword(resetPassText)
                    : user.password;

                final matchedLoc =
                    _locations.where((l) => l.name == branch).firstOrNull;
                final matchedRole = _roles
                    .where((r) => r.name.toLowerCase() == role.toLowerCase())
                    .firstOrNull;

                final updated = user.copyWith(
                  name: cleanName,
                  role: role,
                  roleId: matchedRole?.id ?? user.roleId,
                  status: status,
                  phone: phoneCtrl.text.trim(),
                  email: emailCtrl.text.trim(),
                  password: updatedPass,
                  branchName: branch,
                  branchId: matchedLoc?.id ?? user.branchId,
                  mustChangePassword: resetPassText.isNotEmpty
                      ? requireChangeOnReset
                      : user.mustChangePassword,
                  failedLoginAttempts:
                      clearLockout ? 0 : user.failedLoginAttempts,
                  clearLockedUntil: clearLockout,
                  passwordChangedAt: resetPassText.isNotEmpty
                      ? DateTime.now().toIso8601String()
                      : user.passwordChangedAt,
                );

                try {
                  final db = await DatabaseService.initialize();
                  await db.updateUser(updated);
                  final parsedSal =
                      double.tryParse(salaryCtrl.text.trim()) ?? 0.0;
                  await db.syncUserToHrmEmployee(
                    updated,
                    includeInPayroll: includeInPayroll,
                    salary: parsedSal < 0 ? 0.0 : parsedSal,
                    existingHrmDbId: (linkedHrm?['_dbId'] as num?)?.toInt(),
                  );
                  if (ctx.mounted) Navigator.pop(ctx);
                  _loadUsers();

                  if (!mounted) return;
                  AppToast.of(context).showSnackBar(
                    SnackBar(
                        content: Text(PosLocalization.tr(
                            'User profile updated successfully!')),
                        backgroundColor: const Color(0xFF10B981)),
                  );
                } catch (e) {
                  if (mounted) {
                    AppToast.of(context).showSnackBar(
                      SnackBar(
                          content: Text('$e'), backgroundColor: Colors.red),
                    );
                  }
                }
              },
              child: Text(PosLocalization.tr('Save Changes')),
            ),
          ],
        ),
      ),
    );
  }

  // =========================================================================
  // 3. DELETE USER
  // =========================================================================
  void _confirmDeleteUser(User user) {
    final actor = AuthService.currentUser;
    if (actor == null) {
      AppToast.of(context).showSnackBar(
        const SnackBar(
          content: Text('Permission denied: Authentication required.'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }
    if (actor.id == user.id ||
        actor.username.toLowerCase() == user.username.toLowerCase()) {
      AppToast.of(context).showSnackBar(
        SnackBar(
            content: Text(PosLocalization.tr(
                'Cannot delete your own currently logged-in account!')),
            backgroundColor: Colors.red),
      );
      return;
    }
    if (user.isSuperAdmin ||
        (!_actorIsSuperAdmin && _isPrivilegedRole(user.role))) {
      AppToast.of(context).showSnackBar(
        SnackBar(
            content: Text(PosLocalization.tr(
                'Cannot delete Owner / Admin account without SuperAdmin privileges!')),
            backgroundColor: Colors.red),
      );
      return;
    }

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(PosLocalization.trParams(
            'Delete Account: {name}?', {'name': user.name})),
        content: Text(PosLocalization.trParams(
            'Are you sure you want to permanently remove "@{username}"? They will no longer be able to log in to this terminal.',
            {'username': user.username})),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(PosLocalization.tr('Cancel'))),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
                backgroundColor: Colors.red, foregroundColor: Colors.white),
            onPressed: () async {
              if (user.id != null) {
                try {
                  final db = await DatabaseService.initialize();
                  await db.deleteUser(user.id!);
                  if (ctx.mounted) Navigator.pop(ctx);
                  _loadUsers();
                  if (!mounted) return;
                  AppToast.of(context).showSnackBar(
                    SnackBar(
                        content: Text(PosLocalization.trParams(
                            'User {name} removed.', {'name': user.name})),
                        backgroundColor: Colors.red),
                  );
                } catch (e) {
                  if (ctx.mounted) Navigator.pop(ctx);
                  if (!mounted) return;
                  AppToast.of(context).showSnackBar(
                    SnackBar(content: Text('$e'), backgroundColor: Colors.red),
                  );
                }
              }
            },
            child: Text(PosLocalization.tr('Delete Permanently')),
          ),
        ],
      ),
    );
  }

  // =========================================================================
  // 4. KEY FEATURE: USER AUTHORIZATION & PERMISSIONS CONTROL CENTER
  // =========================================================================
  void _showPermissionsDialog(User user) {
    final actor = AuthService.currentUser;
    if (actor == null) {
      AppToast.of(context).showSnackBar(
        const SnackBar(
          content: Text('Permission denied: Authentication required.'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }
    final actorIsSuperAdmin = _actorIsSuperAdmin;
    if (!actorIsSuperAdmin && _isPrivilegedRole(user.role)) {
      AppToast.of(context).showSnackBar(
        SnackBar(
          content: Text(PosLocalization.tr(
              'Permission denied: Only SuperAdmin can modify Admin/SuperAdmin permissions.')),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }
    if (!actorIsSuperAdmin &&
        (actor.id == user.id ||
            actor.username.toLowerCase() == user.username.toLowerCase())) {
      AppToast.of(context).showSnackBar(
        SnackBar(
          content: Text(PosLocalization.tr(
              'Self-escalation blocked: Non-SuperAdmin users cannot elevate their own permissions.')),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }
    bool canEditPrice = user.canEditPrice;
    bool canGiveDiscount = user.canGiveDiscount;
    double maxDiscount = user.maxDiscountPercent;
    bool canViewCostPrice = user.canViewCostPrice;
    bool canDeleteSale = user.canDeleteSale;
    bool canProcessReturn = user.canProcessReturn;
    bool canAccessKhata = user.canAccessKhata;
    bool canAccessInventory = user.canAccessInventory;
    bool canAccessReports = user.canAccessReports;
    bool canAccessSettings = user.canAccessSettings;
    bool canManageUsers = user.canManageUsers;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) {
          final isDark = Theme.of(context).brightness == Brightness.dark;
          final cardBg = isDark ? const Color(0xFF1E293B) : Colors.white;

          return AlertDialog(
            backgroundColor: cardBg,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            titlePadding: const EdgeInsets.fromLTRB(24, 20, 24, 12),
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
            actionsPadding: const EdgeInsets.fromLTRB(24, 12, 24, 20),
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: const Color(0xFFEEF2FF),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(Icons.shield_rounded,
                              color: Color(0xFF4F46E5), size: 24),
                        ),
                        const SizedBox(width: 12),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              PosLocalization.tr(
                                  'Salesman & Staff Authorization Matrix'),
                              style: TextStyle(
                                fontWeight: FontWeight.w900,
                                fontSize: 18,
                                color: isDark
                                    ? Colors.white
                                    : const Color(0xFF0F172A),
                              ),
                            ),
                            Text(
                              PosLocalization.trParams(
                                'Owner Control: Grant or revoke specific permissions for {name} (@{username})',
                                {'name': user.name, 'username': user.username},
                              ),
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
                    _roleBadge(user.role),
                  ],
                ),
                const SizedBox(height: 12),
                // QUICK PRESETS
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: isDark
                        ? const Color(0xFF0F172A)
                        : const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                        color: isDark
                            ? const Color(0xFF334155)
                            : const Color(0xFFE2E8F0)),
                  ),
                  child: Row(
                    children: [
                      Text(PosLocalization.tr('Quick Role Presets:'),
                          style: const TextStyle(
                              fontSize: 12, fontWeight: FontWeight.bold)),
                      const SizedBox(width: 10),
                      Wrap(
                        spacing: 8,
                        children: [
                          if (actorIsSuperAdmin)
                            ActionChip(
                              avatar: const Icon(
                                  Icons.admin_panel_settings_rounded,
                                  size: 16,
                                  color: Color(0xFF4F46E5)),
                              label: Text(PosLocalization.tr('Full Owner'),
                                  style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold)),
                              backgroundColor: const Color(0xFFEEF2FF),
                              onPressed: () {
                                setDlgState(() {
                                  canEditPrice = true;
                                  canGiveDiscount = true;
                                  maxDiscount = 100.0;
                                  canViewCostPrice = true;
                                  canDeleteSale = true;
                                  canProcessReturn = true;
                                  canAccessKhata = true;
                                  canAccessInventory = true;
                                  canAccessReports = true;
                                  canAccessSettings = true;
                                  canManageUsers = true;
                                });
                              },
                            ),
                          ActionChip(
                            avatar: const Icon(Icons.shield_outlined,
                                size: 16, color: Color(0xFF059669)),
                            label: Text(PosLocalization.tr('Store Manager'),
                                style: const TextStyle(
                                    fontSize: 11, fontWeight: FontWeight.bold)),
                            backgroundColor: const Color(0xFFECFDF5),
                            onPressed: () {
                              setDlgState(() {
                                canEditPrice = true;
                                canGiveDiscount = true;
                                maxDiscount = 20.0;
                                canViewCostPrice = true;
                                canDeleteSale = true;
                                canProcessReturn = true;
                                canAccessKhata = true;
                                canAccessInventory = true;
                                canAccessReports = true;
                                canAccessSettings = false;
                                canManageUsers = false;
                              });
                            },
                          ),
                          ActionChip(
                            avatar: const Icon(Icons.point_of_sale_rounded,
                                size: 16, color: Color(0xFF2563EB)),
                            label: Text(PosLocalization.tr('Standard Salesman'),
                                style: const TextStyle(
                                    fontSize: 11, fontWeight: FontWeight.bold)),
                            backgroundColor: const Color(0xFFEFF6FF),
                            onPressed: () {
                              setDlgState(() {
                                canEditPrice = false;
                                canGiveDiscount = true;
                                maxDiscount = 5.0;
                                canViewCostPrice = false;
                                canDeleteSale = false;
                                canProcessReturn = false;
                                canAccessKhata = true;
                                canAccessInventory = false;
                                canAccessReports = false;
                                canAccessSettings = false;
                                canManageUsers = false;
                              });
                            },
                          ),
                          ActionChip(
                            avatar: const Icon(Icons.lock_outline_rounded,
                                size: 16, color: Color(0xFFDC2626)),
                            label: Text(
                                PosLocalization.tr('Restricted Cashier'),
                                style: const TextStyle(
                                    fontSize: 11, fontWeight: FontWeight.bold)),
                            backgroundColor: const Color(0xFFFEF2F2),
                            onPressed: () {
                              setDlgState(() {
                                canEditPrice = false;
                                canGiveDiscount = false;
                                maxDiscount = 0.0;
                                canViewCostPrice = false;
                                canDeleteSale = false;
                                canProcessReturn = false;
                                canAccessKhata = false;
                                canAccessInventory = false;
                                canAccessReports = false;
                                canAccessSettings = false;
                                canManageUsers = false;
                              });
                            },
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
            content: SizedBox(
              width: 720,
              height: 480,
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // SECTION 1: POS COUNTER & SALES CONTROLS
                    _sectionHeader(PosLocalization.tr(
                        '1. POS COUNTER & SALE CONTROLS',
                        settings: widget.settings)),
                    _permissionSwitch(
                      icon: Icons.price_change_outlined,
                      title: PosLocalization.tr(
                          'Allow Altering Unit Prices at Counter',
                          settings: widget.settings),
                      subtitle:
                          'When OFF, the salesman CANNOT change item retail prices on the counter.',
                      value: canEditPrice,
                      activeColor: Colors.orange,
                      onChanged: (v) => setDlgState(() => canEditPrice = v),
                    ),
                    _permissionSwitch(
                      icon: Icons.discount_outlined,
                      title: PosLocalization.tr('Allow Giving Discounts',
                          settings: widget.settings),
                      subtitle:
                          'Enable or disable invoice & item discounts for this salesman.',
                      value: canGiveDiscount,
                      activeColor: const Color(0xFF4F46E5),
                      onChanged: (v) => setDlgState(() => canGiveDiscount = v),
                    ),
                    if (canGiveDiscount)
                      Padding(
                        padding: const EdgeInsets.only(
                            left: 48, right: 16, bottom: 8),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 8),
                          decoration: BoxDecoration(
                            color: isDark
                                ? const Color(0xFF0F172A)
                                : const Color(0xFFF1F5F9),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.percent_rounded,
                                  size: 16, color: Color(0xFF4F46E5)),
                              const SizedBox(width: 8),
                              Text(
                                  PosLocalization.tr(
                                      'Max Allowed Discount Rate: '),
                                  style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold)),
                              Expanded(
                                child: Slider(
                                  value: maxDiscount.clamp(0.0, 100.0),
                                  min: 0,
                                  max: 100,
                                  divisions: 100,
                                  label: '${maxDiscount.toStringAsFixed(0)}%',
                                  onChanged: (val) =>
                                      setDlgState(() => maxDiscount = val),
                                ),
                              ),
                              Container(
                                width: 50,
                                alignment: Alignment.center,
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 4),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF4F46E5),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                    '${maxDiscount.toStringAsFixed(0)}%',
                                    style: const TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 12)),
                              ),
                            ],
                          ),
                        ),
                      ),
                    _permissionSwitch(
                      icon: Icons.delete_sweep_outlined,
                      title: PosLocalization.tr(
                          'Allow Voiding & Deleting Completed Sales',
                          settings: widget.settings),
                      subtitle:
                          'Prevents salesmen from voiding invoices or erasing records without owner authorization.',
                      value: canDeleteSale,
                      activeColor: Colors.red,
                      onChanged: (v) => setDlgState(() => canDeleteSale = v),
                    ),

                    const SizedBox(height: 12),
                    // SECTION 2: PROFIT & FINANCIAL CONFIDENTIALITY
                    _sectionHeader(PosLocalization.tr(
                        '2. PROFIT & FINANCIAL CONFIDENTIALITY',
                        settings: widget.settings)),
                    _permissionSwitch(
                      icon: Icons.visibility_off_outlined,
                      title: PosLocalization.tr(
                          'View Purchase / Cost Price & Profit Margins',
                          settings: widget.settings),
                      subtitle:
                          'When OFF, purchase cost & profit margins are hidden (••••••) from the salesman.',
                      value: canViewCostPrice,
                      activeColor: const Color(0xFF059669),
                      onChanged: (v) => setDlgState(() => canViewCostPrice = v),
                    ),
                    _permissionSwitch(
                      icon: Icons.keyboard_return_rounded,
                      title: PosLocalization.tr(
                          'Authorize Sales Returns & Cash Refunds',
                          settings: widget.settings),
                      subtitle:
                          'Requires manager approval for accepting product returns and paying out cash.',
                      value: canProcessReturn,
                      activeColor: const Color(0xFF0284C7),
                      onChanged: (v) => setDlgState(() => canProcessReturn = v),
                    ),
                    _permissionSwitch(
                      icon: Icons.menu_book_rounded,
                      title: PosLocalization.tr(
                          'Access Customer Khata & Credit Ledgers',
                          settings: widget.settings),
                      subtitle:
                          'Allows salesman to view customer debit/credit balance & record ledger recoveries.',
                      value: canAccessKhata,
                      activeColor: const Color(0xFF4F46E5),
                      onChanged: (v) => setDlgState(() => canAccessKhata = v),
                    ),

                    const SizedBox(height: 12),
                    // SECTION 3: BACK-OFFICE & ADMINISTRATIVE POWERS
                    _sectionHeader(PosLocalization.tr(
                        '3. BACK-OFFICE & SYSTEM POWERS',
                        settings: widget.settings)),
                    _permissionSwitch(
                      icon: Icons.inventory_2_outlined,
                      title: PosLocalization.tr(
                          'Inventory Stock Transfers & Adjustments',
                          settings: widget.settings),
                      subtitle:
                          'Allows stock adjustments, warehouse transfers, and inventory balance changes.',
                      value: canAccessInventory,
                      activeColor: const Color(0xFF7C3AED),
                      onChanged: (v) =>
                          setDlgState(() => canAccessInventory = v),
                    ),
                    _permissionSwitch(
                      icon: Icons.bar_chart_rounded,
                      title: PosLocalization.tr(
                          'View Sales, Tax & Profit/Loss Reports',
                          settings: widget.settings),
                      subtitle:
                          'Access to business performance analytics, annual turnover, and tax summaries.',
                      value: canAccessReports,
                      activeColor: const Color(0xFF059669),
                      onChanged: (v) => setDlgState(() => canAccessReports = v),
                    ),
                    _permissionSwitch(
                      icon: Icons.settings_suggest_rounded,
                      title: PosLocalization.tr(
                          'Access Store Settings & Configurations',
                          settings: widget.settings),
                      subtitle:
                          'Modify store profile, invoice templates, tax setup, and cloud sync parameters.',
                      value: canAccessSettings,
                      activeColor: const Color(0xFFD97706),
                      onChanged: (v) =>
                          setDlgState(() => canAccessSettings = v),
                    ),
                    _permissionSwitch(
                      icon: Icons.supervisor_account_rounded,
                      title: PosLocalization.tr(
                          'Manage Other Users & Staff Permissions',
                          settings: widget.settings),
                      subtitle:
                          'Grant or revoke permissions for other employees.',
                      value: canManageUsers,
                      activeColor: Colors.redAccent,
                      onChanged: (v) => setDlgState(() => canManageUsers = v),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: Text(PosLocalization.tr('Cancel'))),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF4F46E5),
                  foregroundColor: Colors.white,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8)),
                ),
                icon: const Icon(Icons.save_rounded, size: 18),
                label: Text(PosLocalization.tr('Apply & Save Authorization'),
                    style: const TextStyle(fontWeight: FontWeight.bold)),
                onPressed: () async {
                  // Record explicit per-user overrides for any toggled authorization switches
                  // so DB RBAC resolution honors individual grants/revocations cleanly.
                  final rawTokens = user.permissions
                      .split(',')
                      .map((e) => e.trim().toLowerCase())
                      .where((e) => e.isNotEmpty)
                      .toList();
                  final hadCacheMarker = rawTokens.contains('__rbac__');
                  final overrideTokens = <String>{
                    ...rawTokens.where((e) =>
                        e != '__rbac__' &&
                        (!hadCacheMarker ||
                            e.startsWith('+') ||
                            e.startsWith('-'))),
                  };

                  void syncFlag(String key, bool before, bool after) {
                    if (before == after) return;
                    overrideTokens.remove('+$key');
                    overrideTokens.remove('-$key');
                    overrideTokens.remove(key);
                    overrideTokens.add(after ? '+$key' : '-$key');
                  }

                  void syncGroup(List<String> keys, bool before, bool after) {
                    for (final k in keys) {
                      syncFlag(k, before, after);
                    }
                  }

                  syncFlag('pos.edit_price', user.canEditPrice, canEditPrice);
                  syncFlag('pos.give_discount', user.canGiveDiscount,
                      canGiveDiscount);
                  syncFlag('report.view_cost_price', user.canViewCostPrice,
                      canViewCostPrice);
                  syncFlag('sale.delete', user.canDeleteSale, canDeleteSale);
                  syncFlag(
                      'sale.return', user.canProcessReturn, canProcessReturn);
                  syncFlag('contact.khata_payment', user.canAccessKhata,
                      canAccessKhata);
                  syncGroup(
                    const [
                      'inventory.transfer',
                      'inventory.adjust',
                      'inventory.audit'
                    ],
                    user.canAccessInventory,
                    canAccessInventory,
                  );
                  syncGroup(
                    const ['report.view', 'report.view_profit'],
                    user.canAccessReports,
                    canAccessReports,
                  );
                  syncFlag('settings.manage', user.canAccessSettings,
                      canAccessSettings);
                  syncFlag('user.manage', user.canManageUsers, canManageUsers);

                  final updated = user.copyWith(
                    canEditPrice: canEditPrice,
                    canGiveDiscount: canGiveDiscount,
                    maxDiscountPercent: maxDiscount,
                    canViewCostPrice: canViewCostPrice,
                    canDeleteSale: canDeleteSale,
                    canProcessReturn: canProcessReturn,
                    canAccessKhata: canAccessKhata,
                    canAccessInventory: canAccessInventory,
                    canAccessReports: canAccessReports,
                    canAccessSettings: canAccessSettings,
                    canManageUsers: canManageUsers,
                    permissions: overrideTokens.join(','),
                  );

                  try {
                    final db = await DatabaseService.initialize();
                    await db.updateUser(updated);

                    // Update currently logged-in user session if self
                    if (AuthService.currentUser?.id == user.id ||
                        AuthService.currentUser?.username == user.username) {
                      final eff =
                          await db.getEffectivePermissionsForUser(updated);
                      AuthService.currentUserNotifier.value = updated.copyWith(
                        permissions: {'__rbac__', ...eff}.join(','),
                      );
                    }

                    if (ctx.mounted) Navigator.pop(ctx);
                    _loadUsers();

                    if (!mounted) return;
                    AppToast.of(context).showSnackBar(
                      SnackBar(
                        content: Row(
                          children: [
                            const Icon(Icons.verified_user_rounded,
                                color: Colors.white, size: 20),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(PosLocalization.trParams(
                                  'Authorization updated! Restrictions are now actively enforced for {name}.',
                                  {'name': user.name})),
                            ),
                          ],
                        ),
                        backgroundColor: const Color(0xFF10B981),
                        behavior: SnackBarBehavior.floating,
                      ),
                    );
                  } catch (e) {
                    if (mounted) {
                      AppToast.of(context).showSnackBar(
                        SnackBar(
                          content: Text('Failed to update permissions: $e'),
                          backgroundColor: Colors.red,
                        ),
                      );
                    }
                  }
                },
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _sectionHeader(String title) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Text(
        title,
        style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w900,
            color: Color(0xFF4F46E5),
            letterSpacing: 0.5),
      ),
    );
  }

  Widget _permissionSwitch({
    required IconData icon,
    required String title,
    required String subtitle,
    required bool value,
    required Color activeColor,
    required ValueChanged<bool> onChanged,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: BorderSide(
            color: value
                ? activeColor.withValues(alpha: 0.3)
                : (isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: SwitchListTile(
          dense: true,
          secondary: Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color:
                  (value ? activeColor : Colors.grey).withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(6),
            ),
            child:
                Icon(icon, color: value ? activeColor : Colors.grey, size: 18),
          ),
          title: Text(
            title,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.bold,
              color: isDark ? Colors.white : const Color(0xFF0F172A),
            ),
          ),
          subtitle: Text(
            subtitle,
            style: TextStyle(
              fontSize: 11,
              color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
            ),
          ),
          activeThumbColor: activeColor,
          value: value,
          onChanged: onChanged,
        ),
      ),
    );
  }

  Widget _roleBadge(String role) {
    Color bg;
    Color fg;
    String label;

    switch (role.toLowerCase()) {
      case 'superadmin':
      case 'owner':
        bg = const Color(0xFFEEF2FF);
        fg = const Color(0xFF4F46E5);
        label = 'Owner / Super Admin';
        break;
      case 'admin':
        bg = const Color(0xFFEDE9FE);
        fg = const Color(0xFF7C3AED);
        label = 'Admin';
        break;
      case 'manager':
        bg = const Color(0xFFECFDF5);
        fg = const Color(0xFF059669);
        label = 'Store Manager';
        break;
      case 'cashier':
        bg = const Color(0xFFFEF3C7);
        fg = const Color(0xFFD97706);
        label = 'Cashier';
        break;
      case 'salesman':
      default:
        bg = const Color(0xFFEFF6FF);
        fg = const Color(0xFF0284C7);
        label = 'Salesman';
        break;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration:
          BoxDecoration(color: bg, borderRadius: BorderRadius.circular(6)),
      child: Text(PosLocalization.tr(label),
          style:
              TextStyle(color: fg, fontWeight: FontWeight.bold, fontSize: 11)),
    );
  }

  // =========================================================================
  // 5. MAIN BUILD METHOD
  // =========================================================================
  @override
  Widget build(BuildContext context) {
    final actor = AuthService.currentUser;
    if (actor != null && !actor.isSuperAdmin) {
      return Scaffold(
        appBar: AppBar(
          title: Text(PosLocalization.tr('User Management & Authorization')),
        ),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.lock_person_rounded,
                    size: 56, color: Color(0xFFDC2626)),
                const SizedBox(height: 14),
                Text(
                  PosLocalization.tr('Access Restricted (SuperAdmin Only)'),
                  style: const TextStyle(
                      fontSize: 20, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 6),
                Text(
                  PosLocalization.tr(
                      'Only SuperAdmin / Owner can manage users, roles, permissions and salaries.'),
                  textAlign: TextAlign.center,
                  style:
                      const TextStyle(fontSize: 13, color: Color(0xFF64748B)),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final totalCount = _users.length;
    final salesmanCount = _users
        .where((u) => u.isSalesman || u.role.toLowerCase() == 'salesman')
        .length;
    final managerCount = _users.where((u) => u.isManager).length;
    final adminCount = _users.where((u) => u.isAdmin).length;

    return Scaffold(
      backgroundColor:
          isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(144),
        child: Container(
          color: isDark ? const Color(0xFF1E293B) : Colors.white,
          child: SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                const Icon(Icons.manage_accounts_rounded,
                                    color: Color(0xFF4F46E5), size: 22),
                                const SizedBox(width: 8),
                                Flexible(
                                  child: Text(
                                    PosLocalization.tr(
                                        'User Management & Authorization Control Center'),
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                        fontSize: 19,
                                        fontWeight: FontWeight.w900),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 2),
                            Text(
                              PosLocalization.tr(
                                  'Owner Controls: Set fine-grained permissions for salesmen, cashiers, supervisors & managers.'),
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  fontSize: 12, color: Color(0xFF64748B)),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      Row(
                        children: [
                          ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF4F46E5),
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 16, vertical: 10),
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(8)),
                            ),
                            icon:
                                const Icon(Icons.person_add_rounded, size: 16),
                            label: Text(PosLocalization.tr('Add Staff Member'),
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold, fontSize: 13)),
                            onPressed: _showAddUserDialog,
                          ),
                          const SizedBox(width: 8),
                          IconButton(
                            icon: const Icon(Icons.refresh_rounded,
                                color: Color(0xFF4F46E5)),
                            tooltip: PosLocalization.tr('Refresh List'),
                            onPressed: _loadUsers,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                TabBar(
                  controller: _tabController,
                  isScrollable: true,
                  labelColor: const Color(0xFF4F46E5),
                  unselectedLabelColor: const Color(0xFF64748B),
                  indicatorColor: const Color(0xFF4F46E5),
                  indicatorWeight: 3,
                  labelStyle: const TextStyle(
                      fontWeight: FontWeight.bold, fontSize: 13),
                  tabs: [
                    Tab(
                        icon: const Icon(Icons.people_alt_rounded, size: 17),
                        text: PosLocalization.trParams(
                            'Staff & Salesmen Accounts ({count})',
                            {'count': '$totalCount'})),
                    Tab(
                        icon: const Icon(Icons.admin_panel_settings_rounded,
                            size: 17),
                        text: PosLocalization.tr('Roles & Permissions Matrix')),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          // TAB 0: USERS LIST & AUTHORIZATION TABLE
          _buildUsersTab(
              isDark, totalCount, salesmanCount, managerCount, adminCount),

          // TAB 1: ROLES & PRESETS OVERVIEW
          _buildRolesMatrixTab(isDark),
        ],
      ),
    );
  }

  // =========================================================================
  // TAB 0 IMPLEMENTATION: USERS TABLE & STATS
  // =========================================================================
  Widget _buildUsersTab(
      bool isDark, int total, int salesmen, int managers, int admins) {
    final filtered = _filteredUsers;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // STATS METRICS BAR
          Row(
            children: [
              _metricCard('Total Staff', total.toString(), Icons.people_outline,
                  const Color(0xFF4F46E5), isDark),
              const SizedBox(width: 14),
              _metricCard('Field & Counter Salesmen', salesmen.toString(),
                  Icons.point_of_sale_rounded, const Color(0xFF0284C7), isDark),
              const SizedBox(width: 14),
              _metricCard('Store Managers', managers.toString(),
                  Icons.badge_outlined, const Color(0xFF059669), isDark),
              const SizedBox(width: 14),
              _metricCard('Super Administrators', admins.toString(),
                  Icons.shield_rounded, const Color(0xFF7C3AED), isDark),
            ],
          ),
          const SizedBox(height: 20),

          // SEARCH & FILTER BAR
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1E293B) : Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                  color: isDark
                      ? const Color(0xFF334155)
                      : const Color(0xFFE2E8F0)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    onChanged: (val) =>
                        setState(() => _searchQuery = val.trim()),
                    decoration: InputDecoration(
                      hintText: PosLocalization.tr(
                          'Search staff by name, username, email, phone, or role...'),
                      prefixIcon: const Icon(Icons.search,
                          size: 20, color: Color(0xFF94A3B8)),
                      isDense: true,
                      border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8)),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Container(
                  height: 40,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: isDark
                        ? const Color(0xFF0F172A)
                        : const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: isDark
                          ? const Color(0xFF334155)
                          : const Color(0xFFCBD5E1),
                    ),
                  ),
                  child: SmartMenuDropdown<String>(
                    value: _selectedRoleFilter,
                    items: const [
                      'All',
                      'salesman',
                      'cashier',
                      'manager',
                      'admin',
                      'superadmin',
                    ],
                    compact: true,
                    isExpanded: false,
                    menuMinWidth: 210,
                    labelBuilder: (val) => PosLocalization.tr(switch (val) {
                      'salesman' => 'Salesman Only',
                      'cashier' => 'Cashier Only',
                      'manager' => 'Manager Only',
                      'admin' => 'Admin Only',
                      'superadmin' => 'Super Admin / Owner Only',
                      _ => 'Filter Role: All Roles',
                    }),
                    onChanged: (val) =>
                        setState(() => _selectedRoleFilter = val),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // USERS TABLE
          Container(
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1E293B) : Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                  color: isDark
                      ? const Color(0xFF334155)
                      : const Color(0xFFE2E8F0)),
              boxShadow: const [
                BoxShadow(
                    color: Color(0x04000000),
                    blurRadius: 6,
                    offset: Offset(0, 2))
              ],
            ),
            child: _loading
                ? const Center(
                    child: Padding(
                        padding: EdgeInsets.all(40),
                        child: CircularProgressIndicator()))
                : filtered.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(40),
                          child: Text(
                              PosLocalization.tr(
                                  'No users found matching query.'),
                              style: TextStyle(color: Colors.grey.shade500)),
                        ),
                      )
                    : ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: LayoutBuilder(
                          builder: (context, constraints) =>
                              SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: ConstrainedBox(
                              constraints: BoxConstraints(
                                minWidth: constraints.maxWidth,
                              ),
                              child: DataTable(
                                columnSpacing: 20,
                                horizontalMargin: 16,
                                dataRowMinHeight: 56,
                                dataRowMaxHeight: 72,
                                headingRowColor: WidgetStateProperty.all(
                                  isDark
                                      ? const Color(0xFF0F172A)
                                      : const Color(0xFFF8FAFC),
                                ),
                                columns: [
                                  DataColumn(
                                      label: Text(
                                          PosLocalization.tr('Staff Member'),
                                          style: const TextStyle(
                                              fontWeight: FontWeight.bold))),
                                  DataColumn(
                                      label: Text(
                                          PosLocalization.tr('Username'),
                                          style: const TextStyle(
                                              fontWeight: FontWeight.bold))),
                                  DataColumn(
                                      label: Text(PosLocalization.tr('Role'),
                                          style: const TextStyle(
                                              fontWeight: FontWeight.bold))),
                                  DataColumn(
                                      label: Text(
                                          PosLocalization.tr(
                                              'Counter Authorization'),
                                          style: const TextStyle(
                                              fontWeight: FontWeight.bold))),
                                  DataColumn(
                                      label: Text(
                                          PosLocalization.tr('Branch / Phone'),
                                          style: const TextStyle(
                                              fontWeight: FontWeight.bold))),
                                  DataColumn(
                                      label: Text(PosLocalization.tr('Status'),
                                          style: const TextStyle(
                                              fontWeight: FontWeight.bold))),
                                  DataColumn(
                                      label: Text(
                                          PosLocalization.tr(
                                              'Authorization Control'),
                                          style: const TextStyle(
                                              fontWeight: FontWeight.bold))),
                                ],
                                rows: filtered.map((u) {
                                  return DataRow(cells: [
                                    DataCell(
                                      Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          CircleAvatar(
                                            radius: 16,
                                            backgroundColor:
                                                const Color(0xFFEEF2FF),
                                            child: Text(
                                              u.name.isNotEmpty
                                                  ? u.name[0].toUpperCase()
                                                  : 'U',
                                              style: const TextStyle(
                                                  fontWeight: FontWeight.bold,
                                                  color: Color(0xFF4F46E5),
                                                  fontSize: 13),
                                            ),
                                          ),
                                          const SizedBox(width: 10),
                                          Column(
                                            mainAxisSize: MainAxisSize.min,
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            mainAxisAlignment:
                                                MainAxisAlignment.center,
                                            children: [
                                              Text(u.name,
                                                  style: const TextStyle(
                                                      fontWeight:
                                                          FontWeight.bold,
                                                      fontSize: 13)),
                                              if (u.email.isNotEmpty)
                                                Text(u.email,
                                                    style: const TextStyle(
                                                        fontSize: 11,
                                                        color:
                                                            Color(0xFF64748B))),
                                            ],
                                          ),
                                        ],
                                      ),
                                    ),
                                    DataCell(Text(u.username,
                                        style: const TextStyle(
                                            fontWeight: FontWeight.w600,
                                            color: Color(0xFF4F46E5)))),
                                    DataCell(_roleBadge(u.role)),
                                    DataCell(
                                      Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          _pill(
                                            u.canEditPrice
                                                ? PosLocalization.tr(
                                                    'Price Edit: ON')
                                                : PosLocalization.tr(
                                                    'Price Edit: OFF'),
                                            u.canEditPrice
                                                ? Colors.orange
                                                : Colors.grey,
                                            u.canEditPrice
                                                ? const Color(0xFFFFF7ED)
                                                : const Color(0xFFF1F5F9),
                                          ),
                                          const SizedBox(width: 4),
                                          _pill(
                                            u.canGiveDiscount
                                                ? PosLocalization.trParams(
                                                    'Max Disc: {pct}%', {
                                                    'pct':
                                                        '${u.maxDiscountPercent.toInt()}'
                                                  })
                                                : PosLocalization.tr('No Disc'),
                                            u.canGiveDiscount
                                                ? const Color(0xFF4F46E5)
                                                : Colors.grey,
                                            u.canGiveDiscount
                                                ? const Color(0xFFEEF2FF)
                                                : const Color(0xFFF1F5F9),
                                          ),
                                          const SizedBox(width: 4),
                                          _pill(
                                            u.canViewCostPrice
                                                ? PosLocalization.tr(
                                                    'Cost: Visible')
                                                : PosLocalization.tr(
                                                    'Cost: Hidden'),
                                            u.canViewCostPrice
                                                ? const Color(0xFF059669)
                                                : Colors.red,
                                            u.canViewCostPrice
                                                ? const Color(0xFFECFDF5)
                                                : const Color(0xFFFEF2F2),
                                          ),
                                        ],
                                      ),
                                    ),
                                    DataCell(
                                      Column(
                                        mainAxisSize: MainAxisSize.min,
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        children: [
                                          Text(u.branchName,
                                              style: const TextStyle(
                                                  fontSize: 12)),
                                          if (u.phone.isNotEmpty)
                                            Text(u.phone,
                                                style: const TextStyle(
                                                    fontSize: 11,
                                                    color: Color(0xFF64748B))),
                                        ],
                                      ),
                                    ),
                                    DataCell(
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 8, vertical: 3),
                                        decoration: BoxDecoration(
                                          color: u.status == 'active'
                                              ? const Color(0xFFECFDF5)
                                              : const Color(0xFFFEF2F2),
                                          borderRadius:
                                              BorderRadius.circular(6),
                                        ),
                                        child: Text(
                                          u.status == 'active'
                                              ? PosLocalization.tr('Active')
                                              : PosLocalization.tr('Suspended'),
                                          style: TextStyle(
                                            color: u.status == 'active'
                                                ? const Color(0xFF059669)
                                                : Colors.red,
                                            fontWeight: FontWeight.bold,
                                            fontSize: 11,
                                          ),
                                        ),
                                      ),
                                    ),
                                    DataCell(
                                      Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          ElevatedButton.icon(
                                            style: ElevatedButton.styleFrom(
                                              backgroundColor:
                                                  const Color(0xFF4F46E5),
                                              foregroundColor: Colors.white,
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 10,
                                                      vertical: 6),
                                              shape: RoundedRectangleBorder(
                                                  borderRadius:
                                                      BorderRadius.circular(6)),
                                            ),
                                            icon: const Icon(
                                                Icons.shield_outlined,
                                                size: 14),
                                            label: Text(
                                                PosLocalization.tr(
                                                    'Authorization'),
                                                style: const TextStyle(
                                                    fontSize: 11,
                                                    fontWeight:
                                                        FontWeight.bold)),
                                            onPressed: () =>
                                                _showPermissionsDialog(u),
                                          ),
                                          const SizedBox(width: 4),
                                          IconButton(
                                            icon: const Icon(
                                                Icons.edit_outlined,
                                                size: 16,
                                                color: Color(0xFF0284C7)),
                                            tooltip: PosLocalization.tr(
                                                'Edit Profile'),
                                            onPressed: () =>
                                                _showEditUserDialog(u),
                                          ),
                                          if (!u.isSuperAdmin)
                                            IconButton(
                                              icon: const Icon(
                                                  Icons.delete_outline,
                                                  size: 16,
                                                  color: Colors.red),
                                              tooltip: PosLocalization.tr(
                                                  'Remove User'),
                                              onPressed: () =>
                                                  _confirmDeleteUser(u),
                                            ),
                                        ],
                                      ),
                                    ),
                                  ]);
                                }).toList(),
                              ),
                            ),
                          ),
                        ),
                      ),
          ),
        ],
      ),
    );
  }

  Widget _pill(String text, Color fg, Color bg) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration:
          BoxDecoration(color: bg, borderRadius: BorderRadius.circular(4)),
      child: Text(text,
          style:
              TextStyle(color: fg, fontSize: 10, fontWeight: FontWeight.bold)),
    );
  }

  Widget _metricCard(
      String label, String value, IconData icon, Color color, bool isDark) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1E293B) : Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
              color:
                  isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: color, size: 22),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(value,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w900,
                          color:
                              isDark ? Colors.white : const Color(0xFF0F172A))),
                  Text(PosLocalization.tr(label),
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 11,
                          color: Color(0xFF64748B),
                          fontWeight: FontWeight.bold)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // =========================================================================
  // TAB 1 IMPLEMENTATION: ROLES & PERMISSIONS MATRIX
  // =========================================================================
  Future<void> _showRoleEditorDialog([AppRole? existing]) async {
    final canManageRoles =
        AuthService.currentUser?.hasPermission('role.manage') ?? false;
    if (!canManageRoles) {
      AppToast.of(context).showSnackBar(
        SnackBar(
          content: Text(PosLocalization.tr(
              'Permission denied: Only users with "role.manage" can modify roles.')),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    final displayCtrl =
        TextEditingController(text: existing?.displayName ?? '');
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final descCtrl = TextEditingController(text: existing?.description ?? '');
    final selectedKeys = Set<String>.from(existing?.permissions ?? <String>[]);

    final Map<String, List<AppPermission>> grouped = {};
    for (final perm in PermissionCatalog.all) {
      grouped.putIfAbsent(perm.category, () => []).add(perm);
    }
    String? displayError;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          title: Row(
            children: [
              const Icon(Icons.admin_panel_settings_rounded,
                  color: Color(0xFF4F46E5)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  existing == null
                      ? PosLocalization.tr('Create Custom Role')
                      : PosLocalization.trParams(
                          'Edit Role: {name}', {'name': existing.displayName}),
                  style: const TextStyle(
                      fontSize: 17, fontWeight: FontWeight.bold),
                ),
              ),
              Text(
                '${selectedKeys.length} / ${PermissionCatalog.all.length}',
                style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF4F46E5)),
              ),
            ],
          ),
          content: SizedBox(
            width: 580,
            height: 470,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: TextField(
                        controller: displayCtrl,
                        onChanged: (_) {
                          if (displayError != null) {
                            setDlgState(() => displayError = null);
                          }
                        },
                        decoration: InputDecoration(
                          labelText: PosLocalization.tr(
                              'Role Display Name * (e.g. Senior Cashier)'),
                          isDense: true,
                          errorText: displayError,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: nameCtrl,
                        enabled: existing?.isSystem != true,
                        decoration: InputDecoration(
                          labelText: PosLocalization.tr(
                              'Role Key (e.g. senior_cashier)'),
                          isDense: true,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: descCtrl,
                  decoration: InputDecoration(
                    labelText: PosLocalization.tr('Role Description'),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                const Divider(height: 1),
                const SizedBox(height: 8),
                Expanded(
                  child: ListView(
                    children: grouped.entries.map((catEntry) {
                      final catPerms = catEntry.value;
                      final allCatChecked =
                          catPerms.every((p) => selectedKeys.contains(p.key));
                      return ExpansionTile(
                        initiallyExpanded: true,
                        tilePadding: EdgeInsets.zero,
                        title: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              '${catEntry.key} (${catPerms.where((p) => selectedKeys.contains(p.key)).length}/${catPerms.length})',
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            TextButton(
                              onPressed: () {
                                setDlgState(() {
                                  if (allCatChecked) {
                                    for (final p in catPerms) {
                                      selectedKeys.remove(p.key);
                                    }
                                  } else {
                                    for (final p in catPerms) {
                                      selectedKeys.add(p.key);
                                    }
                                  }
                                });
                              },
                              child: Text(
                                allCatChecked ? 'Clear Category' : 'Select All',
                                style: const TextStyle(fontSize: 11.5),
                              ),
                            ),
                          ],
                        ),
                        children: catPerms.map((perm) {
                          final checked = selectedKeys.contains(perm.key);
                          return CheckboxListTile(
                            dense: true,
                            contentPadding: const EdgeInsets.only(left: 8),
                            value: checked,
                            title: Text(perm.label,
                                style: const TextStyle(fontSize: 12.5)),
                            subtitle: Text(perm.key,
                                style: const TextStyle(
                                    fontSize: 10.5, color: Color(0xFF64748B))),
                            onChanged: (v) {
                              setDlgState(() {
                                if (v == true) {
                                  selectedKeys.add(perm.key);
                                } else {
                                  selectedKeys.remove(perm.key);
                                }
                              });
                            },
                          );
                        }).toList(),
                      );
                    }).toList(),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(PosLocalization.tr('Cancel')),
            ),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF4F46E5),
                foregroundColor: Colors.white,
              ),
              icon: const Icon(Icons.save_rounded, size: 17),
              label: Text(PosLocalization.tr('Save Role Permissions')),
              onPressed: () async {
                final disp = displayCtrl.text.trim();
                final rawName = nameCtrl.text.trim().isNotEmpty
                    ? nameCtrl.text.trim()
                    : disp.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_');
                if (disp.isEmpty || rawName.isEmpty) {
                  setDlgState(
                      () => displayError = 'Role display name is required');
                  return;
                }
                final messenger = AppToast.of(context);
                final roleObj = AppRole(
                  id: existing?.id,
                  name: rawName,
                  displayName: disp,
                  description: descCtrl.text.trim(),
                  isSystem: existing?.isSystem ?? false,
                  permissions: selectedKeys.toList(),
                );
                final db = await DatabaseService.initialize();
                final savedId = await db.saveRole(roleObj);

                // Refresh active user's effective RBAC permissions if they hold this role.
                final cur = AuthService.currentUser;
                if (cur != null &&
                    (cur.roleId == savedId ||
                        cur.role.toLowerCase() == roleObj.name.toLowerCase())) {
                  final dbUsers = await db.getUsers();
                  final freshCur = dbUsers.cast<User?>().firstWhere(
                            (u) =>
                                u?.id == cur.id || u?.username == cur.username,
                            orElse: () => cur,
                          ) ??
                      cur;
                  final eff = await db.getEffectivePermissionsForUser(freshCur);
                  AuthService.currentUserNotifier.value = freshCur.copyWith(
                    permissions: {'__rbac__', ...eff}.join(','),
                  );
                }

                if (ctx.mounted) Navigator.pop(ctx);
                await _loadUsers();
                if (mounted) {
                  messenger.showSnackBar(
                    SnackBar(
                      content: Text(
                        PosLocalization.trParams(
                          'Saved role "{name}" with {count} permission(s).',
                          {'name': disp, 'count': '${selectedKeys.length}'},
                        ),
                      ),
                      backgroundColor: const Color(0xFF10B981),
                    ),
                  );
                }
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRolesMatrixTab(bool isDark) {
    final permLookup = {for (final p in PermissionCatalog.all) p.key: p.label};
    final palette = [
      const Color(0xFF4F46E5),
      const Color(0xFF059669),
      const Color(0xFF0284C7),
      const Color(0xFFD97706),
      const Color(0xFF7C3AED),
    ];

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 10,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    PosLocalization.tr(
                        'Granular Role-Based Access Control (RBAC) Matrix'),
                    style: const TextStyle(
                        fontSize: 17, fontWeight: FontWeight.bold),
                  ),
                  Text(
                    PosLocalization.trParams(
                      '{roles} configured roles across {perms} fine-grained permissions',
                      {
                        'roles': '${_roles.length}',
                        'perms': '${PermissionCatalog.all.length}',
                      },
                    ),
                    style:
                        const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                  ),
                ],
              ),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF4F46E5),
                  foregroundColor: Colors.white,
                ),
                icon: const Icon(Icons.add_moderator_rounded, size: 18),
                label: Text(PosLocalization.tr('Create Custom Role')),
                onPressed: () => _showRoleEditorDialog(),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (_roles.isEmpty)
            Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Text(PosLocalization.tr('No RBAC roles found.')),
              ),
            )
          else
            ..._roles.asMap().entries.map((entry) {
              final idx = entry.key;
              final role = entry.value;
              final col = palette[idx % palette.length];
              final rights = role.permissions;

              return Container(
                margin: const EdgeInsets.only(bottom: 16),
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF1E293B) : Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                      color: isDark
                          ? const Color(0xFF334155)
                          : const Color(0xFFE2E8F0)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: col.withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Icon(Icons.verified_user_rounded,
                                    color: col, size: 20),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Wrap(
                                      spacing: 8,
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      children: [
                                        Text(
                                          role.displayName,
                                          style: const TextStyle(
                                              fontWeight: FontWeight.bold,
                                              fontSize: 16),
                                        ),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 6, vertical: 2),
                                          decoration: BoxDecoration(
                                            color: isDark
                                                ? const Color(0xFF0F172A)
                                                : const Color(0xFFF1F5F9),
                                            borderRadius:
                                                BorderRadius.circular(4),
                                          ),
                                          child: Text(
                                            role.name,
                                            style: const TextStyle(
                                                fontSize: 10.5,
                                                fontFamily: 'monospace'),
                                          ),
                                        ),
                                        if (role.isSystem)
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 6, vertical: 2),
                                            decoration: BoxDecoration(
                                              color: const Color(0xFFE0E7FF),
                                              borderRadius:
                                                  BorderRadius.circular(4),
                                            ),
                                            child: Text(
                                              PosLocalization.tr('SYSTEM'),
                                              style: const TextStyle(
                                                  fontSize: 9.5,
                                                  fontWeight: FontWeight.bold,
                                                  color: Color(0xFF3730A3)),
                                            ),
                                          ),
                                      ],
                                    ),
                                    if (role.description.isNotEmpty)
                                      Text(
                                        role.description,
                                        style: const TextStyle(
                                            fontSize: 12,
                                            color: Color(0xFF64748B)),
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        Wrap(
                          spacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 4),
                              decoration: BoxDecoration(
                                color: col.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Text(
                                  PosLocalization.trParams(
                                      '{count} Rights Authorized',
                                      {'count': '${rights.length}'}),
                                  style: TextStyle(
                                      color: col,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 12)),
                            ),
                            OutlinedButton.icon(
                              icon: const Icon(Icons.tune_rounded, size: 15),
                              label: Text(
                                  PosLocalization.tr('Edit Permissions'),
                                  style: const TextStyle(fontSize: 12)),
                              onPressed: () => _showRoleEditorDialog(role),
                            ),
                            if (!role.isSystem &&
                                (AuthService.currentUser
                                        ?.hasPermission('role.manage') ??
                                    false))
                              IconButton(
                                icon: const Icon(Icons.delete_outline,
                                    color: Colors.redAccent),
                                tooltip:
                                    PosLocalization.tr('Delete Custom Role'),
                                onPressed: () async {
                                  if (role.id == null) return;
                                  final confirm = await showDialog<bool>(
                                    context: context,
                                    builder: (ctx) => AlertDialog(
                                      title: Text(PosLocalization.trParams(
                                          'Delete Role: {name}?',
                                          {'name': role.displayName})),
                                      content: Text(PosLocalization.trParams(
                                          'Are you sure you want to permanently delete the custom role "{name}"?',
                                          {'name': role.displayName})),
                                      actions: [
                                        TextButton(
                                          onPressed: () =>
                                              Navigator.pop(ctx, false),
                                          child: Text(
                                              PosLocalization.tr('Cancel')),
                                        ),
                                        ElevatedButton(
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor: Colors.red,
                                            foregroundColor: Colors.white,
                                          ),
                                          onPressed: () =>
                                              Navigator.pop(ctx, true),
                                          child: Text(PosLocalization.tr(
                                              'Delete Role')),
                                        ),
                                      ],
                                    ),
                                  );
                                  if (confirm != true || !mounted) return;
                                  try {
                                    final db =
                                        await DatabaseService.initialize();
                                    await db.deleteRole(role.id!);
                                    await _loadUsers();
                                  } catch (e) {
                                    if (!mounted) return;
                                    AppToast.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text('$e'),
                                        backgroundColor: Colors.red,
                                      ),
                                    );
                                  }
                                },
                              ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    const Divider(height: 1),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: rights.map((rt) {
                        return Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: isDark
                                ? const Color(0xFF0F172A)
                                : const Color(0xFFF8FAFC),
                            border: Border.all(
                                color: isDark
                                    ? const Color(0xFF334155)
                                    : const Color(0xFFE2E8F0)),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.check_circle_rounded,
                                  color: col, size: 14),
                              const SizedBox(width: 5),
                              Text(permLookup[rt] ?? rt,
                                  style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600)),
                            ],
                          ),
                        );
                      }).toList(),
                    ),
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }
}

class ContainerIcon extends StatelessWidget {
  final IconData icon;
  final Color color;

  const ContainerIcon({super.key, required this.icon, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(8)),
      child: Icon(icon, color: color, size: 20),
    );
  }
}
