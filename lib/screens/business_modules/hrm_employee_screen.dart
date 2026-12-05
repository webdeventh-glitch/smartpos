import 'dart:convert';
import 'package:flutter/material.dart';
import '../../widgets/app_toast.dart';
import 'package:intl/intl.dart';
import '../../models/models.dart';
import '../../services/auth_service.dart';
import '../../services/database_service.dart';
import '../../services/pdf_export_service.dart';
import '../../widgets/searchable_select_dialog.dart';
import '../../widgets/smart_menu_dropdown.dart';
import '../../widgets/responsive_layout_primitives.dart';
import '../../widgets/universal_print_preview_dialog.dart';
import '../../services/localization_service.dart';
import '../../utils/currency_formatter.dart';
import '../../utils/input_validators.dart';

class HrmEmployeeScreen extends StatefulWidget {
  final BusinessSettings settings;

  const HrmEmployeeScreen({super.key, required this.settings});

  @override
  State<HrmEmployeeScreen> createState() => _HrmEmployeeScreenState();
}

class _HrmEmployeeScreenState extends State<HrmEmployeeScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabCtrl;

  List<Map<String, dynamic>> _staff = [];
  List<AppRole> _roles = [];
  List<BusinessLocation> _locations = [];
  DateTime _selectedAttendanceDate = DateTime.now();
  Map<String, Map<String, dynamic>> _dailyAttendance = {};
  List<PaymentAccount> _paymentAccounts = [];
  final TextEditingController _quickScanCtrl = TextEditingController();
  bool _showTerminatedStaff = false;

  String _staffStatusOf(Map<String, dynamic> emp) {
    switch ((emp['staffStatus'] as String? ?? 'active').trim().toLowerCase()) {
      case 'suspended':
      case 'inactive':
        return 'suspended';
      case 'terminated':
        return 'terminated';
      default:
        return 'active';
    }
  }

  bool _isTerminated(Map<String, dynamic> emp) =>
      _staffStatusOf(emp) == 'terminated';

  List<Map<String, dynamic>> get _activePayrollStaff =>
      _staff.where((s) => _staffStatusOf(s) == 'active').toList();

  List<Map<String, dynamic>> get _visibleAttendanceStaff => _showTerminatedStaff
      ? _staff
      : _staff.where((s) => !_isTerminated(s)).toList();

  Map<String, dynamic>? _selectedCommissionStaff;
  String _commissionRange = 'This Month';
  double _commissionRate = 2.5;
  List<Sale> _commissionSales = [];
  bool _isLoadingCommission = false;

  static const List<Map<String, dynamic>> _seedStaff = [
    {
      'empId': 'EMP-01',
      'name': 'Muhammad Irfan',
      'role': 'Senior Pharmacist / Manager',
      'phone': '+92 300 1234567',
      'salary': 75000.0,
      'attendance': 'Present',
      'joining': '12 Jan 2024',
    },
    {
      'empId': 'EMP-02',
      'name': 'Saad Tariq',
      'role': 'Head Cashier / POS Operator',
      'phone': '+92 321 8887766',
      'salary': 45000.0,
      'attendance': 'Present',
      'joining': '01 Mar 2025',
    },
    {
      'empId': 'EMP-03',
      'name': 'Zubair Ahmed',
      'role': 'Warehouse & Stock Supervisor',
      'phone': '+92 333 4441122',
      'salary': 40000.0,
      'attendance': 'On Leave',
      'joining': '15 Jun 2025',
    },
    {
      'empId': 'EMP-04',
      'name': 'Waqas Ali',
      'role': 'Delivery Rider & Helper',
      'phone': '+92 312 9993344',
      'salary': 30000.0,
      'attendance': 'Present',
      'joining': '10 Aug 2025',
    },
  ];

  List<Map<String, dynamic>> _staffLoans = [];

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 3, vsync: this);
    _loadStaff();
    _loadPaymentAccounts();
    _loadCommissionSales();
    _loadStaffLoans();
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    _quickScanCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadStaffLoans() async {
    final db = await DatabaseService.initialize();
    var loans = await db.getModuleRecords('hrm', recordType: 'staff_loan');
    if (loans.isEmpty && !widget.settings.isConfigured) {
      final seedLoan = <String, dynamic>{
        'loanId': 'LN-101',
        'empId': 'EMP-02',
        'employeeName': 'Saad Tariq',
        'totalAmount': 30000.0,
        'monthlyInstallment': 5000.0,
        'remainingBalance': 25000.0,
        'dateIssued': DateFormat('dd MMM yyyy').format(DateTime.now()),
        'status': 'active',
        'notes': 'Emergency medical advance salary loan',
      };
      await db.saveModuleRecord(
        moduleKey: 'hrm',
        recordType: 'staff_loan',
        title: '${seedLoan['loanId']} • ${seedLoan['employeeName']}',
        status: 'active',
        data: seedLoan,
      );
      loans = await db.getModuleRecords('hrm', recordType: 'staff_loan');
    }
    if (mounted) {
      setState(() => _staffLoans = loans);
    }
  }

  Future<void> _loadPaymentAccounts() async {
    final db = await DatabaseService.initialize();
    final accs = await db.getPaymentAccounts();
    if (mounted) {
      setState(() => _paymentAccounts = accs);
    }
  }

  Future<void> _loadStaff() async {
    final db = await DatabaseService.initialize();
    var rows = await db.getModuleRecords('hrm', recordType: 'employee');
    if (rows.isEmpty && !widget.settings.isConfigured) {
      for (final emp in _seedStaff) {
        await db.saveModuleRecord(
          moduleKey: 'hrm',
          recordType: 'employee',
          title: '${emp['empId']} • ${emp['name']}',
          status: emp['attendance'] as String,
          data: emp,
        );
      }
      rows = await db.getModuleRecords('hrm', recordType: 'employee');
    }
    final roles = await db.getRoles();
    final locs = await db.getBusinessLocations();
    final users = await db.getUsers();
    final usersById = <int, User>{
      for (final u in users)
        if (u.id != null) u.id!: u,
    };
    final enriched = rows.map((r) {
      final copy = Map<String, dynamic>.from(r);
      final uid = (copy['userId'] as num?)?.toInt();
      if (uid != null && usersById.containsKey(uid)) {
        final u = usersById[uid]!;
        copy['username'] = u.username;
        copy['loginRole'] = u.role;
        copy['hasLogin'] = u.isActive && _staffStatusOf(copy) == 'active';
      } else {
        copy['hasLogin'] = false;
        if (uid != null) {
          copy['userId'] = null;
        }
      }
      return copy;
    }).toList();
    if (mounted) {
      setState(() {
        _staff = enriched;
        _roles = roles;
        _locations = locs;
      });
      await _loadDailyAttendance();
    }
  }

  Future<void> _loadDailyAttendance() async {
    final db = await DatabaseService.initialize();
    final dateKey = DateFormat('yyyy-MM-dd').format(_selectedAttendanceDate);
    final rows =
        await db.getModuleRecords('hrm', recordType: 'attendance_$dateKey');

    final map = <String, Map<String, dynamic>>{};
    for (final r in rows) {
      final empId =
          (r['empId'] ?? r['_title']?.split(' • ')?.first) as String? ?? '';
      if (empId.isNotEmpty) {
        map[empId] = r;
      }
    }

    // Ensure all employees have an attendance entry in state
    for (final emp in _staff) {
      final id = emp['empId'] as String;
      if (!map.containsKey(id)) {
        map[id] = {
          'empId': id,
          'name': emp['name'],
          'status': emp['attendance'] ?? 'Present',
          'clockIn': '09:00 AM',
          'clockOut': '06:00 PM',
          'workHours': 9.0,
          'date': dateKey,
          'note': 'Standard shift',
        };
      }
    }

    if (mounted) {
      setState(() => _dailyAttendance = map);
    }
  }

  Future<void> _saveAttendanceEntry(String empId,
      {required String status,
      String? clockIn,
      String? clockOut,
      double? workHours,
      String? note}) async {
    final dateKey = DateFormat('yyyy-MM-dd').format(_selectedAttendanceDate);
    final emp = _staff.firstWhere((e) => e['empId'] == empId,
        orElse: () => {'name': empId});

    final current = _dailyAttendance[empId] ?? {};
    final updated = <String, dynamic>{
      'empId': empId,
      'name': emp['name'],
      'status': status,
      'clockIn': clockIn ?? current['clockIn'] ?? '09:00 AM',
      'clockOut': clockOut ?? current['clockOut'] ?? '06:00 PM',
      'workHours': workHours ?? current['workHours'] ?? 9.0,
      'date': dateKey,
      'note': note ?? current['note'] ?? '',
    };

    final db = await DatabaseService.initialize();
    final existingDbId = current['_dbId'] as int?;

    final dbId = await db.saveModuleRecord(
      id: existingDbId,
      moduleKey: 'hrm',
      recordType: 'attendance_$dateKey',
      title: '$empId • ${emp['name']}',
      status: status,
      data: updated,
    );
    updated['_dbId'] = dbId;

    if (mounted) {
      setState(() {
        _dailyAttendance[empId] = updated;
      });
    }
  }

  void _onQuickScanSubmitted(String val) {
    _quickScanCtrl.text = val;
    _quickBarcodePunch();
  }

  void _quickBarcodePunch() {
    final query = _quickScanCtrl.text.trim();
    if (query.isEmpty) return;

    final match = _staff.cast<Map<String, dynamic>?>().firstWhere(
          (e) =>
              e!['empId'].toString().toLowerCase() == query.toLowerCase() ||
              e['name'].toString().toLowerCase().contains(query.toLowerCase()),
          orElse: () => null,
        );

    if (match == null) {
      AppToast.of(context).showSnackBar(
        SnackBar(
          content: Text('Staff ID or name "$query" not found!'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    final empId = match['empId'] as String;
    final current = _dailyAttendance[empId];
    final hasExplicitClockIn = current != null &&
        current['_dbId'] != null &&
        (current['status'] as String? ?? '') == 'Present' &&
        (current['note'] as String? ?? '').contains('Clock-In');
    final nowTime = DateFormat('hh:mm a').format(DateTime.now());
    final isClockingOut = hasExplicitClockIn;

    _saveAttendanceEntry(
      empId,
      status: 'Present',
      clockIn: isClockingOut ? current['clockIn'] as String? : nowTime,
      clockOut: isClockingOut ? nowTime : (current?['clockOut'] as String?),
      note: isClockingOut
          ? 'Quick Scan Clock-Out at $nowTime'
          : 'Quick Scan Clock-In at $nowTime',
    );

    _quickScanCtrl.clear();
    AppToast.of(context).showSnackBar(
      SnackBar(
        content: Text(
          isClockingOut
              ? '${match['name']} ($empId) clocked out (Present) at $nowTime'
              : '${match['name']} ($empId) clocked in (Present) at $nowTime',
        ),
        backgroundColor: const Color(0xFF10B981),
      ),
    );
  }

  void _showPunchDialog(Map<String, dynamic> emp) {
    final empId = emp['empId'] as String;
    final current = _dailyAttendance[empId] ?? {};
    String status = current['status'] as String? ?? 'Present';
    final inCtrl =
        TextEditingController(text: current['clockIn'] ?? '09:00 AM');
    final outCtrl =
        TextEditingController(text: current['clockOut'] ?? '06:00 PM');
    final noteCtrl = TextEditingController(text: current['note'] ?? '');

    showDialog(
      context: context,
      builder: (ctx) {
        final isDark = Theme.of(context).brightness == Brightness.dark;
        return StatefulBuilder(
          builder: (ctx, setDlgState) {
            return AlertDialog(
              backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14)),
              title: Row(
                children: [
                  const Icon(Icons.alarm_on_rounded,
                      color: Color(0xFF2563EB), size: 22),
                  const SizedBox(width: 10),
                  Text('Punch Attendance • ${emp['name']}',
                      style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color:
                              isDark ? Colors.white : const Color(0xFF0F172A))),
                ],
              ),
              content: SizedBox(
                width: 420,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SmartMenuDropdown<String>(
                      value: status,
                      items: const [
                        'Present',
                        'Late',
                        'Half Day',
                        'Absent',
                        'On Leave',
                      ],
                      decoration: InputDecoration(
                        labelText: PosLocalization.tr('Attendance Status'),
                        border: const OutlineInputBorder(),
                        isDense: true,
                      ),
                      labelBuilder: (val) => PosLocalization.tr(switch (val) {
                        'Late' => 'Late Arrival',
                        'Half Day' => 'Half Day Shift',
                        'Absent' => 'Absent / Unpaid',
                        'On Leave' => 'Approved Leave',
                        _ => 'Present (Full Day)',
                      }),
                      onChanged: (val) => setDlgState(() => status = val),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: inCtrl,
                            decoration: InputDecoration(
                              labelText: PosLocalization.tr('Clock-In Time'),
                              border: const OutlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextField(
                            controller: outCtrl,
                            decoration: InputDecoration(
                              labelText: PosLocalization.tr('Clock-Out Time'),
                              border: const OutlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: noteCtrl,
                      decoration: InputDecoration(
                        labelText: PosLocalization.tr('Remarks / Shift Note'),
                        border: const OutlineInputBorder(),
                        isDense: true,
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
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF2563EB),
                    foregroundColor: Colors.white,
                  ),
                  onPressed: () {
                    _saveAttendanceEntry(
                      empId,
                      status: status,
                      clockIn: inCtrl.text.trim(),
                      clockOut: outCtrl.text.trim(),
                      note: noteCtrl.text.trim(),
                    );
                    Navigator.pop(ctx);
                  },
                  child: Text(PosLocalization.tr('Save Punch')),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _showAddEmployeeModal() => _showEmployeeEditorModal();

  Future<void> _handleQuickLoginToggle(
      Map<String, dynamic> emp, bool nextValue) async {
    final status = _staffStatusOf(emp);
    if (nextValue && status != 'active') {
      AppToast.of(context).showSnackBar(
        const SnackBar(
          content: Text(
              'Restore employee status to Active before enabling POS login.'),
          backgroundColor: Color(0xFFD97706),
        ),
      );
      return;
    }
    final userId = (emp['userId'] as num?)?.toInt();
    if (nextValue && (userId == null || userId <= 0)) {
      _showEmployeeEditorModal(existing: emp, forceEnableLogin: true);
      return;
    }
    try {
      final db = await DatabaseService.initialize();
      await db.toggleHrmEmployeeLogin(employee: emp, enable: nextValue);
      await _loadStaff();
      if (!mounted) return;
      final uname =
          (emp['username'] as String? ?? emp['name'] ?? '').toString();
      AppToast.of(context).showSnackBar(
        SnackBar(
          content: Text(nextValue
              ? 'POS login enabled for "$uname".'
              : 'POS login disabled for "$uname". They can no longer sign in.'),
          backgroundColor:
              nextValue ? const Color(0xFF10B981) : const Color(0xFFD97706),
        ),
      );
    } catch (e) {
      final msg = '$e';
      if (nextValue && msg.contains('NO_CREDENTIALS')) {
        if (mounted) {
          _showEmployeeEditorModal(existing: emp, forceEnableLogin: true);
        }
        return;
      }
      if (mounted) {
        AppToast.of(context).showSnackBar(
          SnackBar(content: Text('$e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  void _showEmployeeEditorModal({
    Map<String, dynamic>? existing,
    bool forceEnableLogin = false,
  }) {
    final isEdit = existing != null;
    final nameCtrl =
        TextEditingController(text: existing?['name'] as String? ?? '');
    final roleCtrl =
        TextEditingController(text: existing?['role'] as String? ?? '');
    final phoneCtrl =
        TextEditingController(text: existing?['phone'] as String? ?? '');
    final existingSal = (existing?['salary'] as num?)?.toDouble();
    final salCtrl = TextEditingController(
      text: existingSal != null ? existingSal.toStringAsFixed(0) : '40000',
    );
    final existingUserId = (existing?['userId'] as num?)?.toInt();
    final usernameCtrl =
        TextEditingController(text: existing?['username'] as String? ?? '');
    final passwordCtrl = TextEditingController();
    final emailCtrl = TextEditingController();

    String staffStatus = isEdit ? _staffStatusOf(existing) : 'active';
    bool allowLogin = forceEnableLogin || (existing?['hasLogin'] == true);
    bool mustChangePassword = existingUserId == null;
    bool isSaving = false;
    String? formError;

    final roleItems = _roles
        .where((r) =>
            r.name.toLowerCase() != 'superadmin' &&
            r.name.toLowerCase() != 'owner')
        .toList();
    String loginRole = (existing?['loginRole'] as String? ?? '').trim();
    if (loginRole.isEmpty) {
      loginRole = roleItems.any((r) => r.name.toLowerCase() == 'cashier')
          ? 'cashier'
          : (roleItems.isNotEmpty ? roleItems.first.name : 'cashier');
    }
    String branch = widget.settings.branchName.isNotEmpty
        ? widget.settings.branchName
        : 'Main Branch HQ';
    if (_locations.isNotEmpty && !_locations.any((l) => l.name == branch)) {
      branch = _locations.first.name;
    }

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) {
          final isDark = Theme.of(context).brightness == Brightness.dark;
          final roleMap = roleItems.isNotEmpty
              ? {for (final r in roleItems) r.name: r.displayName}
              : const <String, String>{
                  'cashier': 'Cashier',
                  'salesman': 'Salesman',
                  'manager': 'Store Manager',
                };
          final safeRole =
              roleMap.containsKey(loginRole) ? loginRole : roleMap.keys.first;
          final branchItems = _locations.isNotEmpty
              ? _locations.map((l) => l.name).toList()
              : [branch];
          final safeBranch =
              branchItems.contains(branch) ? branch : branchItems.first;

          return AlertDialog(
            backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            title: Text(
              PosLocalization.tr(isEdit
                  ? (forceEnableLogin
                      ? 'Enable POS Login Access'
                      : 'Edit Staff, Salary & Login')
                  : 'Add New Staff Member'),
              style: TextStyle(
                  color: isDark ? Colors.white : const Color(0xFF0F172A),
                  fontWeight: FontWeight.bold),
            ),
            content: SizedBox(
              width: 470,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (formError != null)
                      Container(
                        margin: const EdgeInsets.only(bottom: 12),
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color:
                              const Color(0xFFEF4444).withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                              color: const Color(0xFFEF4444)
                                  .withValues(alpha: 0.4)),
                        ),
                        child: Text(
                          formError!,
                          style: const TextStyle(
                              color: Color(0xFFEF4444), fontSize: 12),
                        ),
                      ),
                    TextField(
                      controller: nameCtrl,
                      autofocus: !isEdit,
                      decoration: InputDecoration(
                        labelText: PosLocalization.tr('Staff Full Name*'),
                        border: const OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: roleCtrl,
                            decoration: InputDecoration(
                              labelText:
                                  PosLocalization.tr('Designation / Role*'),
                              hintText: 'e.g. Cashier, Security Guard, Peon',
                              border: const OutlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextField(
                            controller: salCtrl,
                            keyboardType: TextInputType.number,
                            decoration: InputDecoration(
                              labelText:
                                  PosLocalization.tr('Monthly Basic Salary'),
                              border: const OutlineInputBorder(),
                              isDense: true,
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
                            controller: phoneCtrl,
                            decoration: InputDecoration(
                              labelText:
                                  PosLocalization.tr('Mobile Phone Number'),
                              border: const OutlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                        ),
                        if (isEdit) ...[
                          const SizedBox(width: 12),
                          Expanded(
                            child: SmartMenuDropdown<String>(
                              value: staffStatus,
                              items: const [
                                'active',
                                'suspended',
                                'terminated'
                              ],
                              decoration: const InputDecoration(
                                labelText: 'Employment Status',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                              labelBuilder: (s) {
                                switch (s) {
                                  case 'suspended':
                                    return 'Suspended (Hold)';
                                  case 'terminated':
                                    return 'Terminated';
                                  default:
                                    return 'Active';
                                }
                              },
                              onChanged: (val) {
                                setDlgState(() {
                                  staffStatus = val;
                                  if (val != 'active') {
                                    allowLogin = false;
                                  }
                                });
                              },
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: isDark
                            ? const Color(0xFF0F172A)
                            : const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: allowLogin
                              ? const Color(0xFF2563EB).withValues(alpha: 0.5)
                              : (isDark
                                  ? const Color(0xFF334155)
                                  : const Color(0xFFE2E8F0)),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SwitchListTile.adaptive(
                            contentPadding: EdgeInsets.zero,
                            dense: true,
                            title: const Text(
                              'Allow Software / POS Login Access',
                              style: TextStyle(
                                  fontWeight: FontWeight.bold, fontSize: 13),
                            ),
                            subtitle: Text(
                              allowLogin
                                  ? (staffStatus == 'active'
                                      ? 'Staff can sign in with Username & Password.'
                                      : 'Employment is $staffStatus — login will remain disabled.')
                                  : 'OFF: Track attendance & salary only (e.g. Security Guard, Peon) without POS login.',
                              style: const TextStyle(fontSize: 11),
                            ),
                            value: allowLogin,
                            activeThumbColor: const Color(0xFF2563EB),
                            onChanged: staffStatus != 'active'
                                ? null
                                : (v) {
                                    setDlgState(() {
                                      allowLogin = v;
                                      if (v &&
                                          usernameCtrl.text.trim().isEmpty &&
                                          nameCtrl.text.trim().isNotEmpty) {
                                        usernameCtrl.text = nameCtrl.text
                                            .trim()
                                            .toLowerCase()
                                            .replaceAll(
                                                RegExp(r'[^a-z0-9]+'), '');
                                      }
                                    });
                                  },
                          ),
                          if (allowLogin) ...[
                            const Divider(height: 16),
                            Row(
                              children: [
                                Expanded(
                                  child: TextField(
                                    controller: usernameCtrl,
                                    decoration: const InputDecoration(
                                      labelText: 'Username (Login ID) *',
                                      border: OutlineInputBorder(),
                                      isDense: true,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: TextField(
                                    controller: passwordCtrl,
                                    obscureText: true,
                                    decoration: InputDecoration(
                                      labelText: existingUserId != null
                                          ? 'New Password (optional)'
                                          : 'Password *',
                                      hintText: existingUserId != null
                                          ? 'Leave blank to keep'
                                          : 'Set login password',
                                      border: const OutlineInputBorder(),
                                      isDense: true,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                Expanded(
                                  child: SmartMenuDropdown<String>(
                                    value: safeRole,
                                    items: roleMap.keys.toList(),
                                    decoration: const InputDecoration(
                                      labelText: 'POS Access Role',
                                      border: OutlineInputBorder(),
                                      isDense: true,
                                    ),
                                    labelBuilder: (k) => roleMap[k] ?? k,
                                    onChanged: (v) =>
                                        setDlgState(() => loginRole = v),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: SmartMenuDropdown<String>(
                                    value: safeBranch,
                                    items: branchItems,
                                    decoration: const InputDecoration(
                                      labelText: 'Assigned Branch',
                                      border: OutlineInputBorder(),
                                      isDense: true,
                                    ),
                                    labelBuilder: (b) => b,
                                    onChanged: (v) =>
                                        setDlgState(() => branch = v),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            CheckboxListTile(
                              contentPadding: EdgeInsets.zero,
                              dense: true,
                              controlAffinity: ListTileControlAffinity.leading,
                              value: mustChangePassword,
                              onChanged: (v) => setDlgState(
                                  () => mustChangePassword = v ?? false),
                              title: const Text(
                                'Require password change on first login',
                                style: TextStyle(fontSize: 12),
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
                onPressed: isSaving ? null : () => Navigator.pop(ctx),
                child: Text(PosLocalization.tr('Cancel')),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF2563EB),
                    foregroundColor: Colors.white),
                onPressed: isSaving
                    ? null
                    : () async {
                        final cleanName = nameCtrl.text.trim();
                        final cleanRole = roleCtrl.text.trim();
                        if (cleanName.isEmpty) {
                          setDlgState(
                              () => formError = 'Staff full name is required.');
                          return;
                        }
                        if (cleanRole.isEmpty) {
                          setDlgState(() =>
                              formError = 'Designation / Role is required.');
                          return;
                        }
                        if (allowLogin && usernameCtrl.text.trim().isEmpty) {
                          setDlgState(() => formError =
                              'Username (Login ID) is required when POS login is enabled.');
                          return;
                        }
                        if (allowLogin &&
                            existingUserId == null &&
                            passwordCtrl.text.trim().isEmpty) {
                          setDlgState(() => formError =
                              'Password is required to create a new POS login.');
                          return;
                        }
                        final parsedSal =
                            double.tryParse(salCtrl.text.trim()) ?? -1;
                        if (parsedSal < 0) {
                          setDlgState(() =>
                              formError = 'Enter a valid non-negative salary.');
                          return;
                        }
                        setDlgState(() {
                          isSaving = true;
                          formError = null;
                        });
                        try {
                          final matchedLoc = _locations
                              .where((l) => l.name == safeBranch)
                              .firstOrNull;
                          final db = await DatabaseService.initialize();
                          await db.saveHrmStaffWithOptionalLogin(
                            hrmDbId: (existing?['_dbId'] as num?)?.toInt(),
                            empId: existing?['empId'] as String?,
                            name: cleanName,
                            designation: cleanRole,
                            phone: phoneCtrl.text.trim(),
                            salary: parsedSal,
                            staffStatus: staffStatus,
                            allowLogin: allowLogin,
                            existingUserId: existingUserId,
                            username: usernameCtrl.text.trim(),
                            rawPassword: passwordCtrl.text.trim(),
                            loginRole: safeRole,
                            branchId: matchedLoc?.id ?? 1,
                            branchName: safeBranch,
                            email: emailCtrl.text.trim(),
                            mustChangePassword: mustChangePassword,
                            attendance: existing?['attendance'] as String?,
                            joining: existing?['joining'] as String?,
                          );
                          await _loadStaff();
                          if (ctx.mounted) Navigator.pop(ctx);
                          if (mounted) {
                            AppToast.of(context).showSnackBar(
                              SnackBar(
                                content: Text(isEdit
                                    ? 'Staff record updated for "$cleanName".'
                                    : 'Staff member "$cleanName" added.'),
                                backgroundColor: const Color(0xFF10B981),
                              ),
                            );
                          }
                        } catch (e) {
                          setDlgState(() {
                            isSaving = false;
                            formError = '$e'.replaceFirst('Bad state: ', '');
                          });
                        }
                      },
                child: Text(PosLocalization.tr(
                    isEdit ? 'Save Changes' : 'Add Employee')),
              ),
            ],
          );
        },
      ),
    );
  }

  void _showEmploymentActionDialog(Map<String, dynamic> emp) {
    final name = (emp['name'] as String? ?? '').trim();
    final curStatus = _staffStatusOf(emp);
    final isSuspended = curStatus == 'suspended';
    final isTerm = curStatus == 'terminated';

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Employment Action: $name'),
        content: Text(
          isTerm
              ? 'This employee is currently terminated (hidden from payroll & attendance, POS login disabled). Choose an action:'
              : (isSuspended
                  ? 'This employee is currently suspended (POS login disabled, paused from payroll). Choose an action:'
                  : 'Suspend temporarily disables POS login and pauses monthly payroll. Terminate permanently archives the employee while preserving historical records.'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child:
                Text(PosLocalization.tr('Cancel', settings: widget.settings)),
          ),
          if (curStatus != 'active')
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF10B981),
                foregroundColor: Colors.white,
              ),
              onPressed: () async {
                Navigator.pop(ctx);
                final db = await DatabaseService.initialize();
                await db.saveHrmStaffWithOptionalLogin(
                  hrmDbId: (emp['_dbId'] as num?)?.toInt(),
                  empId: emp['empId'] as String?,
                  name: name,
                  designation: emp['role'] as String? ?? 'Staff',
                  phone: emp['phone'] as String? ?? '',
                  salary: (emp['salary'] as num?)?.toDouble() ?? 0.0,
                  staffStatus: 'active',
                  allowLogin: (emp['userId'] as num?) != null,
                  existingUserId: (emp['userId'] as num?)?.toInt(),
                  username: emp['username'] as String? ?? '',
                  loginRole: emp['loginRole'] as String? ?? 'cashier',
                  attendance: emp['attendance'] as String?,
                  joining: emp['joining'] as String?,
                );
                await _loadStaff();
              },
              child: Text(PosLocalization.tr('Restore Active',
                  settings: widget.settings)),
            ),
          if (!isSuspended && !isTerm)
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFD97706),
                foregroundColor: Colors.white,
              ),
              onPressed: () async {
                Navigator.pop(ctx);
                final db = await DatabaseService.initialize();
                await db.saveHrmStaffWithOptionalLogin(
                  hrmDbId: (emp['_dbId'] as num?)?.toInt(),
                  empId: emp['empId'] as String?,
                  name: name,
                  designation: emp['role'] as String? ?? 'Staff',
                  phone: emp['phone'] as String? ?? '',
                  salary: (emp['salary'] as num?)?.toDouble() ?? 0.0,
                  staffStatus: 'suspended',
                  allowLogin: false,
                  existingUserId: (emp['userId'] as num?)?.toInt(),
                  username: emp['username'] as String? ?? '',
                  loginRole: emp['loginRole'] as String? ?? 'cashier',
                  attendance: emp['attendance'] as String?,
                  joining: emp['joining'] as String?,
                );
                await _loadStaff();
              },
              child: Text(PosLocalization.tr('Suspend Temporarily',
                  settings: widget.settings)),
            ),
          if (!isTerm)
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.red,
                foregroundColor: Colors.white,
              ),
              onPressed: () async {
                Navigator.pop(ctx);
                final db = await DatabaseService.initialize();
                await db.saveHrmStaffWithOptionalLogin(
                  hrmDbId: (emp['_dbId'] as num?)?.toInt(),
                  empId: emp['empId'] as String?,
                  name: name,
                  designation: emp['role'] as String? ?? 'Staff',
                  phone: emp['phone'] as String? ?? '',
                  salary: (emp['salary'] as num?)?.toDouble() ?? 0.0,
                  staffStatus: 'terminated',
                  allowLogin: false,
                  existingUserId: (emp['userId'] as num?)?.toInt(),
                  username: emp['username'] as String? ?? '',
                  loginRole: emp['loginRole'] as String? ?? 'cashier',
                  attendance: emp['attendance'] as String?,
                  joining: emp['joining'] as String?,
                );
                await _loadStaff();
              },
              child: Text(PosLocalization.tr('Terminate Employment',
                  settings: widget.settings)),
            ),
        ],
      ),
    );
  }

  void _showIssueLoanDialog() {
    final currency = widget.settings.currencySymbol;
    Map<String, dynamic>? selectedEmployee =
        _staff.isNotEmpty ? _staff.first : null;
    final amountCtrl = TextEditingController(text: '25000');
    final installmentCtrl = TextEditingController(text: '5000');
    final notesCtrl = TextEditingController(text: 'Personal advance loan');
    PaymentAccount? selectedAccount =
        _paymentAccounts.isNotEmpty ? _paymentAccounts.first : null;

    showDialog(
      context: context,
      builder: (ctx) {
        final isDark = Theme.of(context).brightness == Brightness.dark;
        return StatefulBuilder(
          builder: (ctx, setDlgState) {
            return AlertDialog(
              backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16)),
              title: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFF2563EB).withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(Icons.handshake_rounded,
                        color: Color(0xFF2563EB), size: 22),
                  ),
                  const SizedBox(width: 12),
                  Text(PosLocalization.tr('Issue Staff Advance Loan'),
                      style: const TextStyle(
                          fontSize: 16, fontWeight: FontWeight.bold)),
                ],
              ),
              content: SizedBox(
                width: 440,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SearchableDropdownField<Map<String, dynamic>>(
                      label: PosLocalization.tr('Select Staff Member'),
                      selectedItem: selectedEmployee,
                      items: _staff,
                      labelBuilder: (emp) => '${emp['name']} (${emp['role']})',
                      placeholder: 'Select Staff Member...',
                      searchHint: 'Search staff...',
                      prefixIcon: Icons.person_outline_rounded,
                      height: 40,
                      onChanged: (val) =>
                          setDlgState(() => selectedEmployee = val),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: amountCtrl,
                            keyboardType: TextInputType.number,
                            decoration: InputDecoration(
                              labelText: 'Principal Amount ($currency)',
                              border: const OutlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: installmentCtrl,
                            keyboardType: TextInputType.number,
                            decoration: InputDecoration(
                              labelText: 'Monthly Deduction ($currency)',
                              border: const OutlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    SearchableDropdownField<PaymentAccount>(
                      label: PosLocalization.tr('Disbursal Payment Account'),
                      selectedItem: selectedAccount,
                      items: _paymentAccounts,
                      labelBuilder: (a) =>
                          '${a.name} ($currency ${CurrencyFormatter.count((a.currentBalance).round())})',
                      placeholder: 'Select Payment Account...',
                      searchHint: 'Search account...',
                      prefixIcon: Icons.account_balance_wallet_outlined,
                      height: 40,
                      onChanged: (val) =>
                          setDlgState(() => selectedAccount = val),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: notesCtrl,
                      decoration: InputDecoration(
                        labelText: PosLocalization.tr('Purpose / Notes'),
                        border: const OutlineInputBorder(),
                        isDense: true,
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
                    backgroundColor: const Color(0xFF2563EB),
                    foregroundColor: Colors.white,
                  ),
                  icon: const Icon(Icons.check_rounded, size: 16),
                  label: Text(PosLocalization.tr('Disburse & Record Loan')),
                  onPressed: () async {
                    if (selectedEmployee == null) return;
                    final total = InputValidators.parseAmount(amountCtrl.text);
                    final inst =
                        InputValidators.parseAmount(installmentCtrl.text);
                    if (!total.isFinite || total <= 0) {
                      AppToast.of(context).showSnackBar(
                        SnackBar(
                          content: Text(PosLocalization.tr(
                              'Please enter a valid loan amount greater than zero.')),
                          backgroundColor: Colors.redAccent,
                        ),
                      );
                      return;
                    }

                    final loanNo = 'LN-${100 + _staffLoans.length + 1}';
                    final newLoan = <String, dynamic>{
                      'loanId': loanNo,
                      'empId': selectedEmployee!['empId'],
                      'employeeName': selectedEmployee!['name'],
                      'totalAmount': total,
                      'monthlyInstallment': inst > 0 ? inst : (total / 5),
                      'remainingBalance': total,
                      'dateIssued':
                          DateFormat('dd MMM yyyy').format(DateTime.now()),
                      'status': 'active',
                      'notes': notesCtrl.text.trim(),
                    };

                    try {
                      final db = await DatabaseService.initialize();
                      final isCashAcct = selectedAccount == null ||
                          selectedAccount!.accountType.toLowerCase() == 'cash';
                      final canonicalMethod =
                          isCashAcct ? 'cash' : 'bank_transfer';
                      final nowIso = DateTime.now().toIso8601String();
                      // Post through ExpenseRepository for balance guard, payment_transactions & register sync
                      await db.addExpense(
                        Expense(
                          title: 'Staff Loan • ${selectedEmployee!['name']}',
                          category: 'Staff Advance Loans',
                          amount: total,
                          paidAmount: total,
                          paymentStatus: 'paid',
                          refNo: loanNo,
                          note:
                              'Staff advance loan to ${selectedEmployee!['name']} ($loanNo)',
                          date: nowIso,
                          paymentMethod: canonicalMethod,
                          paymentTo:
                              selectedEmployee!['name']?.toString() ?? '',
                        ),
                        accountName: selectedAccount?.name ?? 'Cash Register',
                      );
                      await db.saveModuleRecord(
                        moduleKey: 'hrm',
                        recordType: 'staff_loan',
                        title: '$loanNo • ${selectedEmployee!['name']}',
                        status: 'active',
                        data: newLoan,
                      );
                      await _loadPaymentAccounts();
                      await _loadStaffLoans();
                      if (ctx.mounted) Navigator.pop(ctx);
                      if (mounted) {
                        AppToast.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                                'Advance loan $loanNo issued to ${selectedEmployee!['name']}!'),
                            backgroundColor: const Color(0xFF10B981),
                          ),
                        );
                      }
                    } catch (e) {
                      if (mounted) {
                        AppToast.of(context).showSnackBar(
                          SnackBar(
                            content: Text('Failed issuing staff loan: $e'),
                            backgroundColor: Colors.redAccent,
                          ),
                        );
                      }
                    }
                  },
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _showStaffLoansDialog() {
    final currency = widget.settings.currencySymbol;

    showDialog(
      context: context,
      builder: (ctx) {
        final isDark = Theme.of(context).brightness == Brightness.dark;
        return StatefulBuilder(
          builder: (ctx, setDlgState) {
            double totalOutstanding = 0.0;
            double totalMonthlyRepay = 0.0;
            int activeCount = 0;

            for (final l in _staffLoans) {
              final isAct =
                  (l['status'] as String? ?? '').toLowerCase() == 'active';
              final rem = (l['remainingBalance'] as num?)?.toDouble() ?? 0.0;
              final inst = (l['monthlyInstallment'] as num?)?.toDouble() ?? 0.0;
              if (isAct && rem > 0) {
                totalOutstanding += rem;
                totalMonthlyRepay += inst;
                activeCount++;
              }
            }

            return AlertDialog(
              backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16)),
              title: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFF2563EB).withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(Icons.handshake_rounded,
                        color: Color(0xFF2563EB), size: 24),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                            PosLocalization.tr(
                                'Staff Advance Salary Loans & Installments'),
                            style: const TextStyle(
                                fontSize: 16, fontWeight: FontWeight.bold)),
                        Text(
                            PosLocalization.tr(
                                'Automated payroll installment deduction ledger'),
                            style: TextStyle(
                                fontSize: 11,
                                color: isDark
                                    ? const Color(0xFF94A3B8)
                                    : const Color(0xFF64748B))),
                      ],
                    ),
                  ),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF2563EB),
                      foregroundColor: Colors.white,
                      visualDensity: VisualDensity.compact,
                    ),
                    icon: const Icon(Icons.add, size: 16),
                    label: Text(PosLocalization.tr('Issue Advance Loan')),
                    onPressed: () {
                      Navigator.pop(ctx);
                      _showIssueLoanDialog();
                    },
                  ),
                ],
              ),
              content: SizedBox(
                width: 680,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Summary KPIs
                      Row(
                        children: [
                          Expanded(
                            child: Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: const Color(0xFF2563EB)
                                    .withValues(alpha: 0.1),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                    color: const Color(0xFF2563EB)
                                        .withValues(alpha: 0.3)),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(PosLocalization.tr('Active Staff Loans'),
                                      style: const TextStyle(
                                          fontSize: 11, color: Colors.grey)),
                                  Text('$activeCount Staff Members',
                                      style: const TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.bold)),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: const Color(0xFFEA580C)
                                    .withValues(alpha: 0.1),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                    color: const Color(0xFFEA580C)
                                        .withValues(alpha: 0.3)),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                      PosLocalization.tr(
                                          'Total Capital Outstanding'),
                                      style: const TextStyle(
                                          fontSize: 11, color: Colors.grey)),
                                  Text(
                                      '$currency ${CurrencyFormatter.count((totalOutstanding).round())}',
                                      style: const TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.bold,
                                          color: Color(0xFFEA580C))),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: const Color(0xFF10B981)
                                    .withValues(alpha: 0.1),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                    color: const Color(0xFF10B981)
                                        .withValues(alpha: 0.3)),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                      PosLocalization.tr(
                                          'Monthly Deduction Flow'),
                                      style: const TextStyle(
                                          fontSize: 11, color: Colors.grey)),
                                  Text(
                                      '$currency ${CurrencyFormatter.count((totalMonthlyRepay).round())} / mo',
                                      style: const TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.bold,
                                          color: Color(0xFF10B981))),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      if (_staffLoans.isEmpty)
                        Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(
                              PosLocalization.tr('No advance loans recorded.'),
                              style: const TextStyle(color: Colors.grey)),
                        )
                      else
                        ListView.separated(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          itemCount: _staffLoans.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(height: 10),
                          itemBuilder: (ctx, idx) {
                            final l = _staffLoans[idx];
                            final isAct =
                                (l['status'] as String? ?? '').toLowerCase() ==
                                    'active';
                            final tot =
                                (l['totalAmount'] as num?)?.toDouble() ?? 0.0;
                            final rem =
                                (l['remainingBalance'] as num?)?.toDouble() ??
                                    0.0;
                            final inst =
                                (l['monthlyInstallment'] as num?)?.toDouble() ??
                                    0.0;
                            final repaidPct = tot > 0
                                ? ((tot - rem) / tot).clamp(0.0, 1.0)
                                : 1.0;

                            return Container(
                              padding: const EdgeInsets.all(12),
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
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      Row(
                                        children: [
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 7, vertical: 3),
                                            decoration: BoxDecoration(
                                              color: const Color(0xFF2563EB)
                                                  .withValues(alpha: 0.15),
                                              borderRadius:
                                                  BorderRadius.circular(4),
                                            ),
                                            child: Text(l['loanId'] ?? 'LN',
                                                style: const TextStyle(
                                                    fontWeight: FontWeight.bold,
                                                    fontSize: 11,
                                                    color: Color(0xFF2563EB))),
                                          ),
                                          const SizedBox(width: 8),
                                          Text(l['employeeName'] ?? 'Staff',
                                              style: const TextStyle(
                                                  fontWeight: FontWeight.bold,
                                                  fontSize: 13)),
                                          Text(' (${l['empId']})',
                                              style: const TextStyle(
                                                  fontSize: 11,
                                                  color: Colors.grey)),
                                        ],
                                      ),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 8, vertical: 3),
                                        decoration: BoxDecoration(
                                          color: isAct
                                              ? const Color(0xFF10B981)
                                                  .withValues(alpha: 0.15)
                                              : Colors.grey
                                                  .withValues(alpha: 0.15),
                                          borderRadius:
                                              BorderRadius.circular(6),
                                        ),
                                        child: Text(
                                          isAct ? 'ACTIVE' : 'REPAID',
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.bold,
                                            color: isAct
                                                ? const Color(0xFF10B981)
                                                : Colors.grey,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(
                                          'Principal: $currency ${CurrencyFormatter.count((tot).round())} • Repaid: ${(repaidPct * 100).toStringAsFixed(0)}%',
                                          style: const TextStyle(
                                              fontSize: 11,
                                              color: Colors.grey)),
                                      Text(
                                          'Deduction: $currency ${CurrencyFormatter.count((inst).round())}/mo • Remaining: $currency ${CurrencyFormatter.count((rem).round())}',
                                          style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.bold,
                                              color: rem > 0
                                                  ? const Color(0xFFEA580C)
                                                  : const Color(0xFF10B981))),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(3),
                                    child: LinearProgressIndicator(
                                      value: repaidPct,
                                      backgroundColor: isDark
                                          ? const Color(0xFF1E293B)
                                          : const Color(0xFFE2E8F0),
                                      color: isAct
                                          ? const Color(0xFF2563EB)
                                          : const Color(0xFF10B981),
                                      minHeight: 5,
                                    ),
                                  ),
                                  if (l['notes'] != null &&
                                      (l['notes'] as String).isNotEmpty) ...[
                                    const SizedBox(height: 4),
                                    Text('Note: ${l['notes']}',
                                        style: TextStyle(
                                            fontSize: 10,
                                            fontStyle: FontStyle.italic,
                                            color: isDark
                                                ? const Color(0xFF94A3B8)
                                                : const Color(0xFF64748B))),
                                  ],
                                ],
                              ),
                            );
                          },
                        ),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: Text(PosLocalization.tr('Close')),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _showProcessPayrollDialog() {
    final currency = widget.settings.currencySymbol;
    final payrollStaff = _activePayrollStaff;
    if (payrollStaff.isEmpty) {
      AppToast.of(context).showSnackBar(
        const SnackBar(
          content: Text('No active employees eligible for payroll.'),
          backgroundColor: Color(0xFFD97706),
        ),
      );
      return;
    }
    String selectedMonth = DateFormat('MMMM yyyy').format(DateTime.now());
    PaymentAccount? selectedAccount =
        _paymentAccounts.isNotEmpty ? _paymentAccounts.first : null;

    final allowancesMap = <String, double>{};
    final deductionsMap = <String, double>{};
    final loanDeductionsMap = <String, double>{};

    for (final emp in payrollStaff) {
      final id = emp['empId'] as String;
      allowancesMap[id] = 2000.0; // Default Medical / Conveyance

      // Auto-populate loan installment deduction if active loan exists
      double loanInstallment = 0.0;
      for (final l in _staffLoans) {
        final lEmpId = l['empId'] as String?;
        final isAct = (l['status'] as String? ?? '').toLowerCase() == 'active';
        final rem = (l['remainingBalance'] as num?)?.toDouble() ?? 0.0;
        final inst = (l['monthlyInstallment'] as num?)?.toDouble() ?? 0.0;
        if (lEmpId == id && isAct && rem > 0) {
          final ded = inst <= rem ? inst : rem;
          loanInstallment += ded;
        }
      }
      loanDeductionsMap[id] = loanInstallment;
      deductionsMap[id] = loanInstallment;
    }

    bool isDisbursing = false;
    final nowMonthRef = DateTime.now();
    final payrollMonthOptions = <String>{
      for (int i = 0; i < 6; i++)
        DateFormat('MMMM yyyy')
            .format(DateTime(nowMonthRef.year, nowMonthRef.month - i, 1)),
      selectedMonth,
    }.toList();

    showDialog(
      context: context,
      builder: (ctx) {
        final isDark = Theme.of(context).brightness == Brightness.dark;
        return StatefulBuilder(
          builder: (ctx, setDlgState) {
            double totalBasic = 0;
            double totalAllowances = 0;
            double totalDeductions = 0;

            for (final emp in payrollStaff) {
              final id = emp['empId'] as String;
              final basic = (emp['salary'] as num?)?.toDouble() ?? 30000.0;
              final alw = allowancesMap[id] ?? 0.0;
              final ded = deductionsMap[id] ?? 0.0;
              totalBasic += basic;
              totalAllowances += alw;
              totalDeductions += ded;
            }
            final netDisbursal = totalBasic + totalAllowances - totalDeductions;

            return AlertDialog(
              backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16)),
              title: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFF10B981).withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(Icons.account_balance_wallet_rounded,
                        color: Color(0xFF10B981), size: 24),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                            PosLocalization.tr(
                                'Process & Disburse Monthly Payroll'),
                            style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                                color: isDark
                                    ? Colors.white
                                    : const Color(0xFF0F172A))),
                        Text(
                            PosLocalization.tr(
                                'Generates expense & updates bank/cash balance automatically'),
                            style: TextStyle(
                                fontSize: 12,
                                color: isDark
                                    ? const Color(0xFF94A3B8)
                                    : const Color(0xFF64748B))),
                      ],
                    ),
                  ),
                ],
              ),
              content: SizedBox(
                width: 650,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: SmartMenuDropdown<String>(
                              value: selectedMonth,
                              items: payrollMonthOptions,
                              decoration: InputDecoration(
                                labelText:
                                    PosLocalization.tr('Salary Month & Year'),
                                border: const OutlineInputBorder(),
                                isDense: true,
                              ),
                              labelBuilder: (m) => m,
                              onChanged: (val) =>
                                  setDlgState(() => selectedMonth = val),
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: SmartMenuDropdown<PaymentAccount>(
                              value: selectedAccount,
                              items: _paymentAccounts,
                              decoration: InputDecoration(
                                labelText: PosLocalization.tr(
                                    'Disbursal Payment Account'),
                                border: const OutlineInputBorder(),
                                isDense: true,
                              ),
                              hintText: PosLocalization.tr(
                                  'Disbursal Payment Account'),
                              labelBuilder: (a) =>
                                  '${a.name} (Bal: $currency ${CurrencyFormatter.count((a.currentBalance).round())})',
                              onChanged: (val) =>
                                  setDlgState(() => selectedAccount = val),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      Text(PosLocalization.tr('Staff Salary Breakdown:'),
                          style: const TextStyle(
                              fontSize: 13, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 8),
                      Container(
                        decoration: BoxDecoration(
                          border: Border.all(
                              color: isDark
                                  ? const Color(0xFF334155)
                                  : const Color(0xFFE2E8F0)),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: ListView.separated(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          itemCount: payrollStaff.length,
                          separatorBuilder: (_, __) => const Divider(height: 1),
                          itemBuilder: (ctx, idx) {
                            final emp = payrollStaff[idx];
                            final id = emp['empId'] as String;
                            final basic =
                                (emp['salary'] as num?)?.toDouble() ?? 30000.0;
                            final alw = allowancesMap[id] ?? 0.0;
                            final ded = deductionsMap[id] ?? 0.0;
                            final net = basic + alw - ded;

                            return Padding(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 8),
                              child: Row(
                                children: [
                                  Expanded(
                                    flex: 3,
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(emp['name'] as String,
                                            style: const TextStyle(
                                                fontWeight: FontWeight.bold,
                                                fontSize: 13)),
                                        Text(
                                            (loanDeductionsMap[id] != null &&
                                                    loanDeductionsMap[id]! > 0)
                                                ? '${emp['role']} • Basic: $currency ${CurrencyFormatter.count((basic).round())} • Loan Deduct: -$currency ${CurrencyFormatter.count((loanDeductionsMap[id]!).round())}'
                                                : '${emp['role']} • Basic: $currency ${CurrencyFormatter.count((basic).round())}',
                                            style: TextStyle(
                                                fontSize: 11,
                                                color: (loanDeductionsMap[id] !=
                                                            null &&
                                                        loanDeductionsMap[id]! >
                                                            0)
                                                    ? const Color(0xFFEA580C)
                                                    : Colors.grey)),
                                      ],
                                    ),
                                  ),
                                  Expanded(
                                    flex: 2,
                                    child: TextFormField(
                                      initialValue: alw.toStringAsFixed(0),
                                      keyboardType: TextInputType.number,
                                      decoration: InputDecoration(
                                        labelText:
                                            PosLocalization.tr('+ Allowances'),
                                        isDense: true,
                                        border: const OutlineInputBorder(),
                                      ),
                                      onChanged: (v) {
                                        setDlgState(() {
                                          allowancesMap[id] =
                                              double.tryParse(v) ?? 0.0;
                                        });
                                      },
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    flex: 2,
                                    child: TextFormField(
                                      initialValue: ded.toStringAsFixed(0),
                                      keyboardType: TextInputType.number,
                                      decoration: InputDecoration(
                                        labelText:
                                            PosLocalization.tr('- Deductions'),
                                        isDense: true,
                                        border: const OutlineInputBorder(),
                                      ),
                                      onChanged: (v) {
                                        setDlgState(() {
                                          deductionsMap[id] =
                                              double.tryParse(v) ?? 0.0;
                                        });
                                      },
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Text(
                                      '$currency ${CurrencyFormatter.count((net).round())}',
                                      style: const TextStyle(
                                          fontWeight: FontWeight.bold,
                                          color: Color(0xFF10B981))),
                                ],
                              ),
                            );
                          },
                        ),
                      ),
                      const SizedBox(height: 16),
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color:
                              const Color(0xFF10B981).withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                              color: const Color(0xFF10B981)
                                  .withValues(alpha: 0.3)),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('Total Net Payable ($selectedMonth):',
                                    style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600)),
                                Text(
                                    'Basic: $currency ${CurrencyFormatter.count((totalBasic).round())}  •  Allowances: +$currency ${CurrencyFormatter.count((totalAllowances).round())}  •  Deductions: -$currency ${CurrencyFormatter.count((totalDeductions).round())}',
                                    style: const TextStyle(
                                        fontSize: 11, color: Colors.grey)),
                              ],
                            ),
                            Text(
                                '$currency ${CurrencyFormatter.count((netDisbursal).round())}',
                                style: const TextStyle(
                                    fontSize: 20,
                                    fontWeight: FontWeight.w900,
                                    color: Color(0xFF059669))),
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
                  child: Text(PosLocalization.tr('Cancel')),
                ),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF10B981),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 18, vertical: 12),
                  ),
                  icon: const Icon(Icons.check_circle_rounded, size: 18),
                  label:
                      Text(PosLocalization.tr('Confirm & Disburse Salaries')),
                  onPressed: isDisbursing
                      ? null
                      : () async {
                          if (isDisbursing) return;
                          setDlgState(() => isDisbursing = true);
                          try {
                            if (!netDisbursal.isFinite || netDisbursal <= 0) {
                              throw ArgumentError(
                                  'Net payable salary must be greater than zero.');
                            }
                            final db = await DatabaseService.initialize();
                            final isCashAcct = selectedAccount == null ||
                                selectedAccount!.accountType.toLowerCase() ==
                                    'cash';
                            final canonicalMethod =
                                isCashAcct ? 'cash' : 'bank_transfer';
                            final nowIso = DateTime.now().toIso8601String();

                            // 1. Post through ExpenseRepository (enforces balance guard, payment_transactions & register sync)
                            await db.addExpense(
                              Expense(
                                title: 'Payroll Disbursal • $selectedMonth',
                                category: 'Salary & Wages',
                                amount: netDisbursal,
                                paidAmount: netDisbursal,
                                paymentStatus: 'paid',
                                refNo:
                                    'PAY-${DateFormat('yyyyMM').format(DateTime.now())}',
                                note:
                                    'Staff Salary Disbursal for $selectedMonth (${payrollStaff.length} employees)',
                                date: nowIso,
                                paymentMethod: canonicalMethod,
                                paymentTo: 'Staff Payroll ($selectedMonth)',
                              ),
                              accountName:
                                  selectedAccount?.name ?? 'Cash Register',
                            );

                            // 2. Save Disbursal Run Record
                            final runData = {
                              'month': selectedMonth,
                              'disbursalDate': nowIso,
                              'totalAmount': netDisbursal,
                              'accountId': selectedAccount?.id,
                              'accountName':
                                  selectedAccount?.name ?? 'Cash in Hand',
                              'employeeCount': payrollStaff.length,
                            };

                            await db.saveModuleRecord(
                              moduleKey: 'hrm',
                              recordType: 'payroll_disbursal',
                              title: 'Payroll Disbursed • $selectedMonth',
                              status: 'disbursed',
                              data: runData,
                            );
                            await _loadPaymentAccounts();

                            // 3. Deduct installments from active staff loans
                            for (final l in _staffLoans) {
                              final lEmpId = l['empId'] as String?;
                              final isAct = (l['status'] as String? ?? '')
                                      .toLowerCase() ==
                                  'active';
                              final rem =
                                  (l['remainingBalance'] as num?)?.toDouble() ??
                                      0.0;
                              final inst = (l['monthlyInstallment'] as num?)
                                      ?.toDouble() ??
                                  0.0;
                              if (lEmpId != null && isAct && rem > 0) {
                                final expectedDeduct = inst <= rem ? inst : rem;
                                final actualDeduct =
                                    deductionsMap[lEmpId] ?? 0.0;
                                if (actualDeduct >= expectedDeduct) {
                                  final newRem = (rem - expectedDeduct)
                                      .clamp(0.0, double.infinity);
                                  l['remainingBalance'] = newRem;
                                  if (newRem <= 0) {
                                    l['status'] = 'repaid';
                                  }
                                  await db.saveModuleRecord(
                                    id: l['_dbId'] as int?,
                                    moduleKey: 'hrm',
                                    recordType: 'staff_loan',
                                    title:
                                        '${l['loanId']} • ${l['employeeName']}',
                                    status: l['status'] as String,
                                    data: l,
                                  );
                                }
                              }
                            }
                            await _loadStaffLoans();

                            if (ctx.mounted) Navigator.pop(ctx);
                            if (mounted) {
                              AppToast.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                      'Salaries of $currency ${CurrencyFormatter.count((netDisbursal).round())} disbursed and posted to accounts!'),
                                  backgroundColor: const Color(0xFF10B981),
                                ),
                              );
                            }
                          } catch (e) {
                            if (mounted) {
                              AppToast.of(context).showSnackBar(
                                SnackBar(
                                  content: Text('Payroll disbursal failed: $e'),
                                  backgroundColor: Colors.redAccent,
                                ),
                              );
                            }
                          } finally {
                            if (ctx.mounted) {
                              setDlgState(() => isDisbursing = false);
                            }
                          }
                        },
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _openDetailedPaySlip(Map<String, dynamic> emp) {
    const esc = HtmlEscape();
    final currency = esc.convert(widget.settings.currencySymbol);
    final basic = (emp['salary'] as num?)?.toDouble() ?? 40000.0;
    final medicalAlw = (emp['medicalAllowance'] as num?)?.toDouble() ?? 2000.0;
    final conveyanceAlw =
        (emp['conveyanceAllowance'] as num?)?.toDouble() ?? 1500.0;
    final grossEarnings = basic + medicalAlw + conveyanceAlw;
    final leaveDed = (emp['leaveDeduction'] as num?)?.toDouble() ?? 0.0;
    final taxDed = (emp['taxDeduction'] as num?)?.toDouble() ?? 500.0;
    final totalDed = leaveDed + taxDed;
    final netPay = grossEarnings - totalDed;
    final monthStr = DateFormat('MMMM yyyy').format(DateTime.now());
    final empName = esc.convert('${emp['name'] ?? ''}');
    final empId = esc.convert('${emp['empId'] ?? ''}');
    final empRole = esc.convert('${emp['role'] ?? ''}');
    final empPhone = esc.convert('${emp['phone'] ?? ''}');
    final empJoin = esc.convert('${emp['joining'] ?? ''}');
    final bizName = esc.convert(widget.settings.businessName);
    final bizAddr = esc.convert(widget.settings.address);
    final bizPhone = esc.convert(widget.settings.phone);

    final html = '''
<!DOCTYPE html>
<html>
<head>
  <meta charset="utf-8">
  <title>Pay Slip - $empName</title>
  <style>
    body { font-family: 'Segoe UI', Tahoma, Geneva, Verdana, sans-serif; margin: 20px; color: #1e293b; }
    .header { text-align: center; border-bottom: 2px solid #0284c7; padding-bottom: 12px; margin-bottom: 18px; }
    .header h2 { margin: 0; font-size: 22px; color: #0369a1; }
    .header p { margin: 3px 0; font-size: 13px; color: #64748b; }
    .title-pill { display: inline-block; background: #e0f2fe; color: #0284c7; padding: 4px 14px; border-radius: 12px; font-weight: bold; font-size: 13px; margin-top: 6px; }
    .info-table { width: 100%; margin-bottom: 16px; font-size: 13px; border-collapse: collapse; }
    .info-table td { padding: 6px 4px; }
    .breakdown-table { width: 100%; border-collapse: collapse; font-size: 13px; margin-bottom: 18px; }
    .breakdown-table th, .breakdown-table td { border: 1px solid #cbd5e1; padding: 8px 10px; }
    .breakdown-table th { background: #f8fafc; font-weight: bold; }
    .net-box { background: #ecfdf5; border: 2px solid #10b981; border-radius: 8px; padding: 12px 18px; text-align: right; margin-bottom: 30px; }
    .net-title { font-size: 14px; color: #065f46; font-weight: bold; }
    .net-amount { font-size: 24px; color: #047857; font-weight: 900; margin: 4px 0; }
    .signatures { width: 100%; margin-top: 40px; font-size: 12px; }
    .sig-line { border-top: 1px dashed #64748b; width: 180px; margin-top: 50px; text-align: center; padding-top: 4px; }
  </style>
</head>
<body>
  <div class="header">
    <h2>$bizName</h2>
    <p>$bizAddr • Phone: $bizPhone</p>
    <div class="title-pill">CONFIDENTIAL SALARY PAY SLIP — ${esc.convert(monthStr)}</div>
  </div>

  <table class="info-table">
    <tr>
      <td><strong>Employee Name:</strong> $empName</td>
      <td><strong>Employee ID:</strong> $empId</td>
    </tr>
    <tr>
      <td><strong>Designation:</strong> $empRole</td>
      <td><strong>Mobile:</strong> $empPhone</td>
    </tr>
    <tr>
      <td><strong>Joining Date:</strong> $empJoin</td>
      <td><strong>Pay Period:</strong> ${esc.convert(monthStr)}</td>
    </tr>
  </table>

  <table class="breakdown-table">
    <thead>
      <tr>
        <th width="50%">EARNINGS & ALLOWANCES</th>
        <th width="50%">DEDUCTIONS & ADJUSTMENTS</th>
      </tr>
    </thead>
    <tbody>
      <tr>
        <td>
          <table width="100%">
            <tr><td>Basic Salary:</td><td align="right">$currency ${CurrencyFormatter.count((basic).round())}</td></tr>
            <tr><td>Medical Allowance:</td><td align="right">$currency ${CurrencyFormatter.count((medicalAlw).round())}</td></tr>
            <tr><td>Conveyance Allowance:</td><td align="right">$currency ${CurrencyFormatter.count((conveyanceAlw).round())}</td></tr>
            <tr><td><strong>Gross Earnings:</strong></td><td align="right"><strong>$currency ${CurrencyFormatter.count((grossEarnings).round())}</strong></td></tr>
          </table>
        </td>
        <td valign="top">
          <table width="100%">
            <tr><td>Unpaid Leaves / Absences:</td><td align="right">$currency ${CurrencyFormatter.count((leaveDed).round())}</td></tr>
            <tr><td>Income Tax / Deductions:</td><td align="right">$currency ${CurrencyFormatter.count((taxDed).round())}</td></tr>
            <tr><td><strong>Total Deductions:</strong></td><td align="right"><strong>$currency ${CurrencyFormatter.count((totalDed).round())}</strong></td></tr>
          </table>
        </td>
      </tr>
    </tbody>
  </table>

  <div class="net-box">
    <div class="net-title">NET TAKE-HOME PAYABLE SALARY</div>
    <div class="net-amount">$currency ${CurrencyFormatter.count((netPay).round())}</div>
    <div style="font-size: 11px; color: #047857;">Status: Certified & Processed for Disbursal</div>
  </div>

  <table class="signatures">
    <tr>
      <td width="50%">
        <div class="sig-line">Employee Signature</div>
      </td>
      <td width="50%" align="right">
        <div class="sig-line" style="display: inline-block;">Authorized HR / Director Stamp</div>
      </td>
    </tr>
  </table>
</body>
</html>
''';

    showDialog(
      context: context,
      builder: (_) => UniversalPrintPreviewDialog(
        title: 'Salary Pay Slip • ${emp['name']}',
        htmlContent: html,
        defaultPaperSize: 'a4',
        settings: widget.settings,
      ),
    );
  }

  void _openPayrollPrint(List<Map<String, dynamic>> employees,
      {String? singleTitle}) {
    final currency = widget.settings.currencySymbol;
    const headers = ['Emp ID', 'Name', 'Role', 'Attendance', 'Net Salary'];
    final rows = employees
        .map((e) => <String>[
              '${e['empId']}',
              '${e['name']}',
              '${e['role']}',
              '${e['attendance']}',
              '$currency ${CurrencyFormatter.count(((e['salary'] as num)).round())}',
            ])
        .toList();
    const esc = HtmlEscape();
    final html = StringBuffer()
      ..write('<h2>${esc.convert(singleTitle ?? 'Payroll Pay Slips')}</h2>')
      ..write('<table border="1" cellspacing="0" cellpadding="6" width="100%">')
      ..write(
          '<tr>${headers.map((h) => '<th>${esc.convert(h)}</th>').join()}</tr>');
    for (final r in rows) {
      html.write(
          '<tr>${r.map((c) => '<td>${esc.convert(c)}</td>').join()}</tr>');
    }
    html.write('</table>');
    showDialog(
      context: context,
      builder: (_) => UniversalPrintPreviewDialog(
        title: singleTitle ?? 'All Staff Salary Pay Slips',
        htmlContent: html.toString(),
        defaultPaperSize: 'a4',
        settings: widget.settings,
        pdfGenerator: (_) => PdfExportService.generateReportPdf(
          title: singleTitle ?? 'Payroll Salary Register',
          subtitle:
              '${widget.settings.businessName} • ${employees.length} employees',
          headers: headers,
          rows: rows,
          settings: widget.settings,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final actor = AuthService.currentUser;
    if (actor == null || !actor.isSuperAdmin) {
      return Scaffold(
        appBar: AppBar(
            title: Text(PosLocalization.tr('HR & Employee Management',
                settings: widget.settings))),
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
                  PosLocalization.tr('Access Restricted (SuperAdmin Only)',
                      settings: widget.settings),
                  style: const TextStyle(
                      fontSize: 20, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 6),
                Text(
                  PosLocalization.tr(
                      'Only SuperAdmin / Owner can manage employees, salaries, payroll and login access.',
                      settings: widget.settings),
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
    final currency = widget.settings.currencySymbol;
    final formattedDate =
        DateFormat('dd MMM yyyy').format(_selectedAttendanceDate);
    final activeStaff = _activePayrollStaff;
    final visibleStaff = _visibleAttendanceStaff;
    final terminatedCount = _staff.where(_isTerminated).length;

    // KPI computations (active staff only)
    int totalStaff = activeStaff.length;
    int presentCount = 0;
    int absentCount = 0;
    int onLeaveCount = 0;
    int lateCount = 0;

    for (final emp in activeStaff) {
      final id = emp['empId'] as String;
      final att = _dailyAttendance[id];
      final st = (att?['status'] as String? ?? 'Present').toLowerCase();
      if (st == 'present') {
        presentCount++;
      } else if (st == 'absent') {
        absentCount++;
      } else if (st.contains('leave')) {
        onLeaveCount++;
      } else if (st == 'late' || st.contains('half')) {
        lateCount++;
      }
    }

    return Scaffold(
      backgroundColor:
          isDark ? const Color(0xFF0B0F19) : const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
        elevation: 1,
        title: Row(
          children: [
            const Icon(Icons.badge_rounded, color: Color(0xFF2563EB), size: 22),
            const SizedBox(width: 10),
            Text(
              PosLocalization.tr(
                  'HR & Employee Management (Attendance & Payroll)'),
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: isDark ? Colors.white : const Color(0xFF0F172A),
              ),
            ),
          ],
        ),
        bottom: TabBar(
          controller: _tabCtrl,
          labelColor: const Color(0xFF2563EB),
          indicatorColor: const Color(0xFF2563EB),
          unselectedLabelColor:
              isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
          tabs: [
            Tab(
                icon: const Icon(Icons.people_alt_rounded, size: 18),
                text: PosLocalization.tr('Staff & Daily Attendance',
                    settings: widget.settings)),
            Tab(
                icon: const Icon(Icons.payments_rounded, size: 18),
                text: PosLocalization.tr('Monthly Payroll & Salaries',
                    settings: widget.settings)),
            Tab(
                icon: const Icon(Icons.insights_rounded, size: 18),
                text: PosLocalization.tr('Cashier Commission & Sales',
                    settings: widget.settings)),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFF2563EB),
                side: const BorderSide(color: Color(0xFF2563EB)),
              ),
              onPressed: _showQuickBarcodeClockInModal,
              icon: const Icon(Icons.qr_code_scanner_rounded, size: 16),
              label: Text(PosLocalization.tr('Fast Clock-In')),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF2563EB),
                  foregroundColor: Colors.white),
              onPressed: _showAddEmployeeModal,
              icon: const Icon(Icons.person_add, size: 16),
              label: Text(PosLocalization.tr('Add Employee')),
            ),
          ),
        ],
      ),
      body: TabBarView(
        controller: _tabCtrl,
        children: [
          // Tab 1: Staff & Daily Attendance
          SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              children: [
                // Top Date Navigator & Quick Barcode Punch Bar
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF1E293B) : Colors.white,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                        color: isDark
                            ? const Color(0xFF334155)
                            : const Color(0xFFE2E8F0)),
                  ),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 10,
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      // Date Selector
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            icon: const Icon(Icons.chevron_left_rounded),
                            tooltip: PosLocalization.tr('Previous Day'),
                            onPressed: () {
                              setState(() {
                                _selectedAttendanceDate =
                                    _selectedAttendanceDate
                                        .subtract(const Duration(days: 1));
                              });
                              _loadDailyAttendance();
                            },
                          ),
                          InkWell(
                            onTap: () async {
                              final picked = await showDatePicker(
                                context: context,
                                initialDate: _selectedAttendanceDate,
                                firstDate: DateTime(2020),
                                lastDate: DateTime(2030),
                              );
                              if (picked != null) {
                                setState(
                                    () => _selectedAttendanceDate = picked);
                                _loadDailyAttendance();
                              }
                            },
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.calendar_month_rounded,
                                    color: Color(0xFF2563EB), size: 18),
                                const SizedBox(width: 8),
                                Text(
                                  formattedDate,
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 15),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.chevron_right_rounded),
                            tooltip: PosLocalization.tr('Next Day'),
                            onPressed: () {
                              setState(() {
                                _selectedAttendanceDate =
                                    _selectedAttendanceDate
                                        .add(const Duration(days: 1));
                              });
                              _loadDailyAttendance();
                            },
                          ),
                          OutlinedButton(
                            onPressed: () {
                              setState(() =>
                                  _selectedAttendanceDate = DateTime.now());
                              _loadDailyAttendance();
                            },
                            child: Text(PosLocalization.tr('Today'),
                                style: const TextStyle(fontSize: 12)),
                          ),
                        ],
                      ),
                      // Barcode Quick Punch Input
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 320),
                        child: TextField(
                          controller: _quickScanCtrl,
                          onSubmitted: (_) => _quickBarcodePunch(),
                          decoration: InputDecoration(
                            hintText: PosLocalization.tr(
                                'Scan Staff Barcode / ID (e.g. EMP-01)'),
                            prefixIcon: const Icon(
                                Icons.qr_code_scanner_rounded,
                                size: 18),
                            suffixIcon: IconButton(
                              icon: const Icon(Icons.send_rounded, size: 18),
                              onPressed: _quickBarcodePunch,
                            ),
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 10),
                            border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8)),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                // KPI Stat Cards
                Row(
                  children: [
                    Expanded(
                      child: _buildKpiCard(
                          PosLocalization.tr('Total Staff',
                              settings: widget.settings),
                          '$totalStaff',
                          Icons.group_rounded,
                          const Color(0xFF2563EB),
                          isDark),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _buildKpiCard(
                          PosLocalization.tr('Present Today',
                              settings: widget.settings),
                          '$presentCount',
                          Icons.check_circle_rounded,
                          const Color(0xFF10B981),
                          isDark),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _buildKpiCard(
                          PosLocalization.tr('Absent',
                              settings: widget.settings),
                          '$absentCount',
                          Icons.cancel_rounded,
                          const Color(0xFFEF4444),
                          isDark),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _buildKpiCard(
                          PosLocalization.tr('On Leave',
                              settings: widget.settings),
                          '$onLeaveCount',
                          Icons.beach_access_rounded,
                          const Color(0xFFF59E0B),
                          isDark),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _buildKpiCard(
                          PosLocalization.tr('Late / Half Day',
                              settings: widget.settings),
                          '$lateCount',
                          Icons.schedule_rounded,
                          const Color(0xFF8B5CF6),
                          isDark),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                if (terminatedCount > 0)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        FilterChip(
                          selected: _showTerminatedStaff,
                          label: Text(
                            _showTerminatedStaff
                                ? 'Hiding Terminated ($terminatedCount)'
                                : 'Show Terminated ($terminatedCount)',
                            style: const TextStyle(fontSize: 12),
                          ),
                          onSelected: (v) =>
                              setState(() => _showTerminatedStaff = v),
                        ),
                      ],
                    ),
                  ),

                // Staff Attendance Table
                Container(
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF1E293B) : Colors.white,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                        color: isDark
                            ? const Color(0xFF334155)
                            : const Color(0xFFE2E8F0)),
                  ),
                  child: AppResponsiveTable(
                    child: DataTable(
                      headingRowColor: WidgetStateProperty.all(isDark
                          ? const Color(0xFF0F172A)
                          : const Color(0xFFF8FAFC)),
                      columns: [
                        DataColumn(
                            label: Text(PosLocalization.tr('EMPLOYEE'),
                                style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    color: isDark
                                        ? const Color(0xFF94A3B8)
                                        : const Color(0xFF475569)))),
                        DataColumn(
                            label: Text(PosLocalization.tr('DESIGNATION'),
                                style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    color: isDark
                                        ? const Color(0xFF94A3B8)
                                        : const Color(0xFF475569)))),
                        DataColumn(
                            label: Text(PosLocalization.tr('POS LOGIN'),
                                style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    color: isDark
                                        ? const Color(0xFF94A3B8)
                                        : const Color(0xFF475569)))),
                        DataColumn(
                            label: Text(PosLocalization.tr('CLOCK IN'),
                                style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    color: isDark
                                        ? const Color(0xFF94A3B8)
                                        : const Color(0xFF475569)))),
                        DataColumn(
                            label: Text(PosLocalization.tr('CLOCK OUT'),
                                style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    color: isDark
                                        ? const Color(0xFF94A3B8)
                                        : const Color(0xFF475569)))),
                        DataColumn(
                            label: Text(PosLocalization.tr('STATUS'),
                                style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    color: isDark
                                        ? const Color(0xFF94A3B8)
                                        : const Color(0xFF475569)))),
                        DataColumn(
                            label: Text(PosLocalization.tr('ACTIONS'),
                                style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    color: isDark
                                        ? const Color(0xFF94A3B8)
                                        : const Color(0xFF475569)))),
                      ],
                      rows: visibleStaff.map((s) {
                        final empId = s['empId'] as String;
                        final empName = (s['name'] as String? ?? '').trim();
                        final empStatus = _staffStatusOf(s);
                        final isEmpActive = empStatus == 'active';
                        final hasLogin = s['hasLogin'] == true;
                        final username =
                            (s['username'] as String? ?? '').trim();
                        final att = _dailyAttendance[empId] ?? {};
                        final statusStr = att['status'] as String? ?? 'Present';
                        final isPresent = statusStr.toLowerCase() == 'present';
                        final clockIn = att['clockIn'] as String? ?? '09:00 AM';
                        final clockOut =
                            att['clockOut'] as String? ?? '06:00 PM';

                        Color badgeColor = const Color(0xFF10B981);
                        if (statusStr.toLowerCase() == 'absent') {
                          badgeColor = const Color(0xFFEF4444);
                        } else if (statusStr.toLowerCase().contains('leave')) {
                          badgeColor = const Color(0xFFF59E0B);
                        } else if (statusStr.toLowerCase() == 'late') {
                          badgeColor = const Color(0xFF8B5CF6);
                        }

                        return DataRow(
                          cells: [
                            DataCell(
                              Row(
                                children: [
                                  CircleAvatar(
                                    radius: 16,
                                    backgroundColor: isEmpActive
                                        ? const Color(0xFF2563EB)
                                            .withValues(alpha: 0.15)
                                        : Colors.red.withValues(alpha: 0.15),
                                    child: Text(
                                        empName.isNotEmpty
                                            ? empName
                                                .substring(0, 1)
                                                .toUpperCase()
                                            : '?',
                                        style: TextStyle(
                                            fontWeight: FontWeight.bold,
                                            color: isEmpActive
                                                ? const Color(0xFF2563EB)
                                                : Colors.red)),
                                  ),
                                  const SizedBox(width: 10),
                                  Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Text(empName,
                                              style: TextStyle(
                                                  fontWeight: FontWeight.bold,
                                                  color: isDark
                                                      ? Colors.white
                                                      : const Color(
                                                          0xFF0F172A))),
                                          if (!isEmpActive) ...[
                                            const SizedBox(width: 6),
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 6,
                                                      vertical: 1),
                                              decoration: BoxDecoration(
                                                color: empStatus == 'terminated'
                                                    ? Colors.red
                                                        .withValues(alpha: 0.15)
                                                    : const Color(0xFFD97706)
                                                        .withValues(
                                                            alpha: 0.15),
                                                borderRadius:
                                                    BorderRadius.circular(4),
                                              ),
                                              child: Text(
                                                empStatus.toUpperCase(),
                                                style: TextStyle(
                                                    fontSize: 9,
                                                    fontWeight: FontWeight.bold,
                                                    color: empStatus ==
                                                            'terminated'
                                                        ? Colors.red
                                                        : const Color(
                                                            0xFFD97706)),
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                      Text(empId,
                                          style: TextStyle(
                                              fontSize: 11,
                                              color: isDark
                                                  ? const Color(0xFF94A3B8)
                                                  : const Color(0xFF64748B))),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            DataCell(Text(
                                PosLocalization.tr(s['role'] as String? ?? '',
                                    settings: widget.settings),
                                style: TextStyle(
                                    fontSize: 12,
                                    color: isDark
                                        ? const Color(0xFFCBD5E1)
                                        : const Color(0xFF334155)))),
                            DataCell(
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Transform.scale(
                                    scale: 0.8,
                                    child: Switch.adaptive(
                                      value: hasLogin,
                                      activeThumbColor: const Color(0xFF10B981),
                                      onChanged: isEmpActive
                                          ? (v) => _handleQuickLoginToggle(s, v)
                                          : null,
                                    ),
                                  ),
                                  const SizedBox(width: 2),
                                  Text(
                                    hasLogin
                                        ? '@${username.isNotEmpty ? username : 'active'}'
                                        : (username.isNotEmpty
                                            ? 'OFF (@$username)'
                                            : PosLocalization.tr('No Login',
                                                settings: widget.settings)),
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: hasLogin
                                          ? const Color(0xFF10B981)
                                          : (isDark
                                              ? const Color(0xFF94A3B8)
                                              : const Color(0xFF64748B)),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            DataCell(Text(clockIn,
                                style: TextStyle(
                                    fontSize: 12,
                                    color: isDark
                                        ? const Color(0xFFCBD5E1)
                                        : const Color(0xFF334155)))),
                            DataCell(Text(clockOut,
                                style: TextStyle(
                                    fontSize: 12,
                                    color: isDark
                                        ? const Color(0xFFCBD5E1)
                                        : const Color(0xFF334155)))),
                            DataCell(
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 3),
                                decoration: BoxDecoration(
                                  color: badgeColor.withValues(alpha: 0.15),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  PosLocalization.tr(statusStr,
                                      settings: widget.settings),
                                  style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.bold,
                                      color: badgeColor),
                                ),
                              ),
                            ),
                            DataCell(
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (isEmpActive) ...[
                                    ElevatedButton(
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: isPresent
                                            ? const Color(0xFFEF4444)
                                            : const Color(0xFF10B981),
                                        foregroundColor: Colors.white,
                                        visualDensity: VisualDensity.compact,
                                      ),
                                      onPressed: () {
                                        final next =
                                            isPresent ? 'Absent' : 'Present';
                                        _saveAttendanceEntry(empId,
                                            status: next);
                                      },
                                      child: Text(
                                          isPresent
                                              ? PosLocalization.tr(
                                                  'Mark Absent',
                                                  settings: widget.settings)
                                              : PosLocalization.tr(
                                                  'Mark Present',
                                                  settings: widget.settings),
                                          style: const TextStyle(fontSize: 11)),
                                    ),
                                    const SizedBox(width: 6),
                                    OutlinedButton(
                                      style: OutlinedButton.styleFrom(
                                          visualDensity: VisualDensity.compact),
                                      onPressed: () => _showPunchDialog(s),
                                      child: Text(PosLocalization.tr('Punch'),
                                          style: const TextStyle(fontSize: 11)),
                                    ),
                                    const SizedBox(width: 4),
                                  ],
                                  IconButton(
                                    icon: const Icon(Icons.edit_outlined,
                                        size: 17, color: Color(0xFF0284C7)),
                                    tooltip: PosLocalization.tr(
                                        'Edit Staff, Salary & Login',
                                        settings: widget.settings),
                                    onPressed: () =>
                                        _showEmployeeEditorModal(existing: s),
                                  ),
                                  IconButton(
                                    icon: Icon(
                                      isEmpActive
                                          ? Icons.person_off_outlined
                                          : Icons.restart_alt_rounded,
                                      size: 17,
                                      color: isEmpActive
                                          ? const Color(0xFFEF4444)
                                          : const Color(0xFF10B981),
                                    ),
                                    tooltip: isEmpActive
                                        ? 'Suspend / Terminate'
                                        : 'Restore / Terminate',
                                    onPressed: () =>
                                        _showEmploymentActionDialog(s),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        );
                      }).toList(),
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Tab 2: Monthly Payroll
          SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                            PosLocalization.tr(
                                'Current Month Payroll Register'),
                            style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                                color: isDark
                                    ? Colors.white
                                    : const Color(0xFF0F172A))),
                        const SizedBox(height: 2),
                        Text(
                            PosLocalization.tr(
                                'Process, post salaries to accounts & generate individual payslips'),
                            style: const TextStyle(
                                fontSize: 12, color: Colors.grey)),
                      ],
                    ),
                    Row(
                      children: [
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            side: const BorderSide(color: Color(0xFF2563EB)),
                            foregroundColor: const Color(0xFF2563EB),
                          ),
                          onPressed: _showStaffLoansDialog,
                          icon: const Icon(Icons.handshake_rounded, size: 16),
                          label: Text(
                              'Staff Loans (${_staffLoans.where((l) => (l['status'] as String? ?? '').toLowerCase() == 'active').length})'),
                        ),
                        const SizedBox(width: 10),
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF2563EB),
                              foregroundColor: Colors.white),
                          onPressed: _showProcessPayrollDialog,
                          icon: const Icon(Icons.account_balance_wallet_rounded,
                              size: 16),
                          label: Text(
                              PosLocalization.tr('Process Monthly Payroll')),
                        ),
                        const SizedBox(width: 10),
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF10B981),
                              foregroundColor: Colors.white),
                          onPressed: () => _openPayrollPrint(activeStaff),
                          icon: const Icon(Icons.print, size: 16),
                          label:
                              Text(PosLocalization.tr('Print All Pay Slips')),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                ListView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: activeStaff.length,
                  itemBuilder: (context, idx) {
                    final e = activeStaff[idx];
                    final basic = (e['salary'] as num?)?.toDouble() ?? 40000.0;
                    final net = basic;

                    return Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: isDark ? const Color(0xFF1E293B) : Colors.white,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                            color: isDark
                                ? const Color(0xFF334155)
                                : const Color(0xFFE2E8F0)),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(e['name'] as String,
                                  style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 14,
                                      color: isDark
                                          ? Colors.white
                                          : const Color(0xFF0F172A))),
                              const SizedBox(height: 4),
                              Text(
                                  '${e['role']} • Basic Salary: $currency ${CurrencyFormatter.count((basic).round())}',
                                  style: TextStyle(
                                      fontSize: 12,
                                      color: isDark
                                          ? const Color(0xFF94A3B8)
                                          : const Color(0xFF64748B))),
                              Builder(builder: (_) {
                                final activeLoan = _staffLoans.firstWhere(
                                  (l) =>
                                      l['empId'] == e['empId'] &&
                                      (l['status'] as String? ?? '')
                                              .toLowerCase() ==
                                          'active' &&
                                      ((l['remainingBalance'] as num?) ?? 0) >
                                          0,
                                  orElse: () => {},
                                );
                                if (activeLoan.isNotEmpty) {
                                  final rem =
                                      (activeLoan['remainingBalance'] as num?)
                                              ?.toDouble() ??
                                          0.0;
                                  final inst =
                                      (activeLoan['monthlyInstallment'] as num?)
                                              ?.toDouble() ??
                                          0.0;
                                  return Padding(
                                    padding: const EdgeInsets.only(top: 3),
                                    child: Row(
                                      children: [
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 6, vertical: 2),
                                          decoration: BoxDecoration(
                                            color: const Color(0xFFEA580C)
                                                .withValues(alpha: 0.15),
                                            borderRadius:
                                                BorderRadius.circular(4),
                                          ),
                                          child: Text(
                                            'Loan: -$currency ${CurrencyFormatter.count((inst).round())}/mo (Bal: $currency ${CurrencyFormatter.count((rem).round())})',
                                            style: const TextStyle(
                                                fontSize: 10,
                                                fontWeight: FontWeight.bold,
                                                color: Color(0xFFEA580C)),
                                          ),
                                        ),
                                      ],
                                    ),
                                  );
                                }
                                return const SizedBox.shrink();
                              }),
                            ],
                          ),
                          Row(
                            children: [
                              Text(
                                  'Net Pay: $currency ${CurrencyFormatter.count((net).round())}',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w900,
                                      color: Color(0xFF10B981),
                                      fontSize: 15)),
                              const SizedBox(width: 14),
                              OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                    visualDensity: VisualDensity.compact),
                                onPressed: () => _openDetailedPaySlip(e),
                                icon: const Icon(Icons.receipt_long_rounded,
                                    size: 14),
                                label: Text(PosLocalization.tr('Pay Slip'),
                                    style: const TextStyle(fontSize: 11)),
                              ),
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ],
            ),
          ),

          // Tab 3: Cashier Commission & Sales Performance
          _buildCommissionTab(isDark, currency),
        ],
      ),
    );
  }

  void _showQuickBarcodeClockInModal() {
    final inputCtrl = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) {
        final isDark = Theme.of(context).brightness == Brightness.dark;
        return AlertDialog(
          backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: const Color(0xFF2563EB).withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(Icons.qr_code_scanner_rounded,
                    color: Color(0xFF2563EB), size: 24),
              ),
              const SizedBox(width: 12),
              Text(PosLocalization.tr('Fast Barcode / PIN Clock-In'),
                  style: const TextStyle(
                      fontSize: 17, fontWeight: FontWeight.bold)),
            ],
          ),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  PosLocalization.tr(
                      'Scan employee badge barcode or enter 4-digit PIN / Staff ID to instantly punch attendance:'),
                  style: const TextStyle(fontSize: 13, color: Colors.grey),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: inputCtrl,
                  autofocus: true,
                  decoration: InputDecoration(
                    labelText: PosLocalization.tr('Badge Barcode or Staff ID'),
                    hintText: PosLocalization.tr('e.g. EMP-01 or scan barcode'),
                    prefixIcon: const Icon(Icons.badge_rounded),
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10)),
                  ),
                  onSubmitted: (val) {
                    Navigator.pop(ctx);
                    _onQuickScanSubmitted(val);
                  },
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
                backgroundColor: const Color(0xFF2563EB),
                foregroundColor: Colors.white,
              ),
              icon: const Icon(Icons.check_circle_rounded, size: 16),
              label: Text(PosLocalization.tr('Punch Attendance')),
              onPressed: () {
                Navigator.pop(ctx);
                _onQuickScanSubmitted(inputCtrl.text);
              },
            ),
          ],
        );
      },
    );
  }

  Future<void> _loadCommissionSales() async {
    setState(() => _isLoadingCommission = true);
    final db = await DatabaseService.initialize();
    final allSales = await db.getSales(limit: 500);

    final now = DateTime.now();
    DateTime filterStart;
    switch (_commissionRange) {
      case 'Today':
        filterStart = DateTime(now.year, now.month, now.day);
        break;
      case 'This Week':
        filterStart = now.subtract(Duration(days: now.weekday - 1));
        filterStart =
            DateTime(filterStart.year, filterStart.month, filterStart.day);
        break;
      case 'This Month':
        filterStart = DateTime(now.year, now.month, 1);
        break;
      case 'All Time':
      default:
        filterStart = DateTime(2000);
        break;
    }

    final filtered = allSales.where((s) {
      final sDate = DateTime.tryParse(s.createdAt) ?? DateTime(2000);
      if (sDate.isBefore(filterStart)) return false;
      if (_selectedCommissionStaff != null) {
        final empId =
            (_selectedCommissionStaff!['empId'] ?? '').toString().toLowerCase();
        final empName =
            (_selectedCommissionStaff!['name'] ?? '').toString().toLowerCase();
        final cashier = s.cashierName.toLowerCase();
        if (cashier.isNotEmpty &&
            !cashier.contains(empName) &&
            !cashier.contains(empId)) {
          return false;
        }
      }
      return true;
    }).toList();

    if (mounted) {
      setState(() {
        _commissionSales = filtered;
        _isLoadingCommission = false;
      });
    }
  }

  Future<void> _disburseCommissionModal(
      double totalCommission, String currency) async {
    if (totalCommission <= 0) return;
    PaymentAccount? selectedAccount =
        _paymentAccounts.isNotEmpty ? _paymentAccounts.first : null;
    final staffName = _selectedCommissionStaff != null
        ? (_selectedCommissionStaff!['name'] ?? 'All Staff')
        : 'All Active Cashiers';

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) {
          final isDark = Theme.of(context).brightness == Brightness.dark;
          return AlertDialog(
            backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            title: Row(
              children: [
                const Icon(Icons.payments_rounded,
                    color: Color(0xFF10B981), size: 24),
                const SizedBox(width: 10),
                Text(PosLocalization.tr('Disburse Commission Payout'),
                    style: const TextStyle(fontWeight: FontWeight.bold)),
              ],
            ),
            content: SizedBox(
              width: 440,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Disbursing sales commission for $staffName:'),
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: const Color(0xFF10B981).withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(PosLocalization.tr('Total Commission Payable:'),
                            style: const TextStyle(
                                fontSize: 12, color: Color(0xFF065F46))),
                        Text(
                            CurrencyFormatter.exact(
                                (totalCommission).toDouble(),
                                currency: currency),
                            style: const TextStyle(
                                fontSize: 24,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFF047857))),
                        Text(
                            'Period: $_commissionRange • Rate: $_commissionRate%'),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  SmartMenuDropdown<PaymentAccount>(
                    value: selectedAccount,
                    items: _paymentAccounts,
                    decoration: InputDecoration(
                      labelText: PosLocalization.tr('Pay From Account'),
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                    hintText: PosLocalization.tr('Pay From Account'),
                    labelBuilder: (acc) =>
                        '${acc.name} ($currency ${CurrencyFormatter.count((acc.currentBalance).round())})',
                    onChanged: (val) =>
                        setDlgState(() => selectedAccount = val),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: Text(PosLocalization.tr('Cancel'))),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF10B981),
                    foregroundColor: Colors.white),
                icon: const Icon(Icons.check, size: 16),
                label: Text(PosLocalization.tr('Confirm & Post Payout')),
                onPressed: () async {
                  if (!totalCommission.isFinite || totalCommission <= 0) return;
                  try {
                    final db = await DatabaseService.initialize();
                    final isCashAcct = selectedAccount == null ||
                        selectedAccount!.accountType.toLowerCase() == 'cash';
                    final canonicalMethod =
                        isCashAcct ? 'cash' : 'bank_transfer';
                    await db.addExpense(
                      Expense(
                        title: 'Sales Commission • $staffName',
                        category: 'Sales Commission',
                        amount: totalCommission,
                        paidAmount: totalCommission,
                        paymentStatus: 'paid',
                        refNo:
                            'COMM-${DateFormat('yyyyMMdd').format(DateTime.now())}',
                        note:
                            'Commission payout to $staffName for $_commissionRange at $_commissionRate%',
                        date: DateTime.now().toIso8601String(),
                        paymentMethod: canonicalMethod,
                        paymentTo: staffName,
                      ),
                      accountName: selectedAccount?.name ?? 'Cash Register',
                    );
                    await _loadPaymentAccounts();
                    if (ctx.mounted) Navigator.pop(ctx);
                    if (mounted) {
                      AppToast.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                              'Commission of ${CurrencyFormatter.exact((totalCommission).toDouble(), currency: currency)} posted successfully!'),
                          backgroundColor: const Color(0xFF10B981),
                        ),
                      );
                    }
                  } catch (e) {
                    if (mounted) {
                      AppToast.of(context).showSnackBar(
                        SnackBar(
                          content: Text('Commission payout failed: $e'),
                          backgroundColor: Colors.redAccent,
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

  Widget _buildCommissionTab(bool isDark, String currency) {
    final totalSales =
        _commissionSales.fold<double>(0.0, (sum, s) => sum + s.totalAmount);
    final totalOrders = _commissionSales.length;
    final avgOrder = totalOrders > 0 ? (totalSales / totalOrders) : 0.0;
    final commissionEarned = (totalSales * _commissionRate) / 100.0;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Filter Controls
          Container(
            padding: const EdgeInsets.all(16),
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
                  flex: 2,
                  child: SearchableDropdownField<Map<String, dynamic>>(
                    label: PosLocalization.tr('Select Cashier / Staff'),
                    selectedItem: _selectedCommissionStaff,
                    items: _staff,
                    labelBuilder: (e) =>
                        '${e['empId']} • ${e['name']} (${e['role']})',
                    placeholder: PosLocalization.tr('All Cashiers & Staff'),
                    searchHint: 'Search cashier or staff...',
                    prefixIcon: Icons.badge_outlined,
                    height: 40,
                    allowClear: true,
                    clearLabel: PosLocalization.tr('All Cashiers & Staff'),
                    onChanged: (val) {
                      setState(() => _selectedCommissionStaff = val);
                      _loadCommissionSales();
                    },
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: SmartMenuDropdown<String>(
                    value: _commissionRange,
                    items: const [
                      'Today',
                      'This Week',
                      'This Month',
                      'All Time',
                    ],
                    decoration: InputDecoration(
                      labelText: PosLocalization.tr('Performance Period'),
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                    labelBuilder: (r) => r,
                    onChanged: (val) {
                      setState(() => _commissionRange = val);
                      _loadCommissionSales();
                    },
                  ),
                ),
                const SizedBox(width: 14),
                SizedBox(
                  width: 130,
                  child: TextFormField(
                    initialValue: _commissionRate.toString(),
                    decoration: InputDecoration(
                      labelText: PosLocalization.tr('Commission %'),
                      border: const OutlineInputBorder(),
                      isDense: true,
                      suffixText: '%',
                    ),
                    keyboardType: TextInputType.number,
                    onChanged: (val) {
                      final parsed = double.tryParse(val) ?? 0.0;
                      setState(() => _commissionRate = parsed);
                    },
                  ),
                ),
                const SizedBox(width: 14),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF10B981),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 14),
                  ),
                  icon: const Icon(Icons.payments_outlined, size: 18),
                  label: Text(PosLocalization.tr('Disburse Payout')),
                  onPressed: commissionEarned > 0
                      ? () =>
                          _disburseCommissionModal(commissionEarned, currency)
                      : null,
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),

          // 4 Metric Cards
          Row(
            children: [
              Expanded(
                child: _buildKpiCard(
                  'Cashier Sales Volume',
                  '$currency ${CurrencyFormatter.count((totalSales).round())}',
                  Icons.storefront_rounded,
                  const Color(0xFF2563EB),
                  isDark,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: _buildKpiCard(
                  'Completed Invoices',
                  '$totalOrders Orders',
                  Icons.receipt_long_rounded,
                  const Color(0xFFF59E0B),
                  isDark,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: _buildKpiCard(
                  'Average Basket Value',
                  '$currency ${CurrencyFormatter.count((avgOrder).round())}',
                  Icons.trending_up_rounded,
                  const Color(0xFF8B5CF6),
                  isDark,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: _buildKpiCard(
                  'Commission Earned ($_commissionRate%)',
                  CurrencyFormatter.exact((commissionEarned).toDouble(),
                      currency: currency),
                  Icons.monetization_on_rounded,
                  const Color(0xFF10B981),
                  isDark,
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),

          // Sales List
          Container(
            padding: const EdgeInsets.all(16),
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
                    Text(
                        'Eligible Sales & Transactions (${_commissionSales.length})',
                        style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                            color: isDark
                                ? Colors.white
                                : const Color(0xFF0F172A))),
                    IconButton(
                      icon: const Icon(Icons.refresh, size: 20),
                      tooltip: PosLocalization.tr('Refresh Sales'),
                      onPressed: _loadCommissionSales,
                    ),
                  ],
                ),
                const Divider(height: 20),
                if (_isLoadingCommission)
                  const Center(
                      child: Padding(
                          padding: EdgeInsets.all(24),
                          child: CircularProgressIndicator()))
                else if (_commissionSales.isEmpty)
                  Center(
                    child: Padding(
                      padding: const EdgeInsets.all(32),
                      child: Column(
                        children: [
                          Icon(Icons.receipt_outlined,
                              size: 48,
                              color: Colors.grey.withValues(alpha: 0.5)),
                          const SizedBox(height: 12),
                          Text(
                              PosLocalization.tr(
                                  'No sales found for the selected cashier and period.'),
                              style: const TextStyle(
                                  color: Colors.grey, fontSize: 13)),
                        ],
                      ),
                    ),
                  )
                else
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: AppResponsiveTable(
                      child: DataTable(
                        columns: [
                          DataColumn(
                              label: Text(PosLocalization.tr('Invoice #'))),
                          DataColumn(
                              label: Text(PosLocalization.tr('Date & Time'))),
                          DataColumn(
                              label: Text(
                                  PosLocalization.tr('Cashier / Counter'))),
                          DataColumn(
                              label: Text(PosLocalization.tr('Payment'))),
                          DataColumn(
                              label: Text(PosLocalization.tr('Sale Total'))),
                          DataColumn(
                              label: Text(PosLocalization.tr('Commission'))),
                        ],
                        rows: _commissionSales.take(50).map((sale) {
                          final comm =
                              (sale.totalAmount * _commissionRate) / 100.0;
                          return DataRow(
                            cells: [
                              DataCell(Text(sale.invoiceNo,
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold))),
                              DataCell(Text(sale.createdAt.length >= 16
                                  ? sale.createdAt.substring(0, 16)
                                  : sale.createdAt)),
                              DataCell(Text(sale.cashierName.isNotEmpty
                                  ? sale.cashierName
                                  : 'POS Operator')),
                              DataCell(Text(sale.paymentMethod.toUpperCase())),
                              DataCell(Text(CurrencyFormatter.exact(
                                  (sale.totalAmount).toDouble(),
                                  currency: currency))),
                              DataCell(Text(
                                  '+${CurrencyFormatter.exact((comm).toDouble(), currency: currency)}',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      color: Color(0xFF10B981)))),
                            ],
                          );
                        }).toList(),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildKpiCard(
      String title, String value, IconData icon, Color color, bool isDark) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
            color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(icon, color: color, size: 20),
          ),
          const SizedBox(width: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title,
                  style: TextStyle(
                      fontSize: 11,
                      color: isDark
                          ? const Color(0xFF94A3B8)
                          : const Color(0xFF64748B))),
              Text(value,
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w800)),
            ],
          ),
        ],
      ),
    );
  }
}
