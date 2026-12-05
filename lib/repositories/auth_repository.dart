import 'dart:convert';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import '../models/models.dart';
import '../services/auth_service.dart';
import 'base_repository.dart';

/// Manages user accounts, RBAC roles/permissions, and structured audit/activity logs.
class AuthRepository extends BaseRepository {
  const AuthRepository([super.dbService]);

  // ===================== USERS & AUTH =====================
  Future<List<User>> getUsers() async {
    final rows = await db.query(
      'users',
      where: 'deleted_at IS NULL',
      orderBy: 'id ASC',
    );
    return rows.map((r) => User.fromMap(r)).toList();
  }

  static bool _isPrivilegedRole(String role) {
    final r = role.trim().toLowerCase();
    return r == 'superadmin' || r == 'owner' || r == 'admin';
  }

  static bool _isSuperAdminRole(String role) {
    final r = role.trim().toLowerCase();
    return r == 'superadmin' || r == 'owner';
  }

  Future<int> addUser(User user, {bool replaceExisting = false}) async {
    requireSuperAdmin('user creation');
    final cleanUsername = user.username.trim();
    if (cleanUsername.isEmpty) {
      throw ArgumentError('Username cannot be empty.');
    }

    final actor = AuthService.currentUser;
    if (actor != null && !actor.isSuperAdmin) {
      if (_isPrivilegedRole(user.role)) {
        throw StateError(
            'Privilege escalation blocked: Only SuperAdmin can create Admin or SuperAdmin accounts.');
      }
      if (replaceExisting) {
        throw StateError('Only SuperAdmin can overwrite an existing user.');
      }
    }

    final existing = await db.query(
      'users',
      where: 'LOWER(username) = ?',
      whereArgs: [cleanUsername.toLowerCase()],
      limit: 1,
    );
    if (existing.isNotEmpty) {
      if (!replaceExisting) {
        throw StateError('Username "$cleanUsername" already exists.');
      }
      final existingUser = User.fromMap(existing.first);
      if (actor != null &&
          !actor.isSuperAdmin &&
          _isPrivilegedRole(existingUser.role)) {
        throw StateError(
            'Only SuperAdmin can overwrite an existing privileged account.');
      }
      final existingId = existing.first['id'] as int;
      final map = user.toMap();
      map['id'] = existingId;
      await db.update('users', map, where: 'id = ?', whereArgs: [existingId]);
      await queueSyncItemInTxn(
        db,
        entityType: 'user',
        entityId: existingId.toString(),
        action: 'update',
        payload: {'user': map},
      );
      return existingId;
    }
    final userMap = user.toMap();
    final id = await db.insert('users', userMap,
        conflictAlgorithm: ConflictAlgorithm.abort);
    await queueSyncItemInTxn(
      db,
      entityType: 'user',
      entityId: id.toString(),
      action: 'create',
      payload: {
        'user': {...userMap, 'id': id}
      },
    );
    await recordActivity(
      action: 'created',
      entityType: 'user',
      entityId: id,
      newValues: {
        'username': user.username,
        'name': user.name,
        'role': user.role
      },
    );
    return id;
  }

  Future<void> updateUser(User user) async {
    requireSuperAdmin('user modification');
    final cleanUsername = user.username.trim();
    if (cleanUsername.isEmpty) {
      throw ArgumentError('Username cannot be empty.');
    }
    if (user.name.trim().isEmpty) {
      throw ArgumentError('Full name cannot be empty.');
    }
    if (user.id != null) {
      final dupRows = await db.query(
        'users',
        columns: ['id'],
        where: 'LOWER(username) = ? AND id != ? AND deleted_at IS NULL',
        whereArgs: [cleanUsername.toLowerCase(), user.id],
        limit: 1,
      );
      if (dupRows.isNotEmpty) {
        throw StateError('Username "$cleanUsername" already exists.');
      }
      final existingRows = await db.query(
        'users',
        where: 'id = ?',
        whereArgs: [user.id],
        limit: 1,
      );
      if (existingRows.isNotEmpty) {
        final existingTarget = User.fromMap(existingRows.first);
        final actor = AuthService.currentUser;

        if (actor != null && !actor.isSuperAdmin) {
          if (_isPrivilegedRole(existingTarget.role) ||
              _isPrivilegedRole(user.role)) {
            throw StateError(
                'Privilege escalation blocked: Only SuperAdmin can modify or assign Admin/SuperAdmin accounts.');
          }
          final isSelf = actor.id == user.id ||
              actor.username.toLowerCase() ==
                  existingTarget.username.toLowerCase();
          if (isSelf) {
            if (user.role.trim().toLowerCase() !=
                existingTarget.role.trim().toLowerCase()) {
              throw StateError('Users cannot change their own role.');
            }
            if (user.status.trim().toLowerCase() != 'active') {
              throw StateError('Users cannot suspend their own account.');
            }
          }
        }

        // Prevent demoting or deactivating the last active SuperAdmin
        final wasActiveSuperAdmin = _isSuperAdminRole(existingTarget.role) &&
            existingTarget.status.trim().toLowerCase() == 'active';
        final remainsActiveSuperAdmin = _isSuperAdminRole(user.role) &&
            user.status.trim().toLowerCase() == 'active';
        if (wasActiveSuperAdmin && !remainsActiveSuperAdmin) {
          final countRes = await db.rawQuery(
            "SELECT COUNT(*) AS cnt FROM users WHERE deleted_at IS NULL AND LOWER(role) IN ('superadmin', 'owner') AND LOWER(status) = 'active' AND id != ?",
            [user.id],
          );
          final otherActiveSuperAdmins =
              (countRes.first['cnt'] as num?)?.toInt() ?? 0;
          if (otherActiveSuperAdmins == 0) {
            throw StateError(
                'Cannot demote or deactivate the last active SuperAdmin account.');
          }
        }
      }

      final updateMap = user.toMap();
      await db
          .update('users', updateMap, where: 'id = ?', whereArgs: [user.id]);
      await _syncLinkedHrmRecordInExecutor(db, user);
      await queueSyncItemInTxn(
        db,
        entityType: 'user',
        entityId: user.id.toString(),
        action: 'update',
        payload: {
          'user': {...updateMap, 'id': user.id}
        },
      );
      await recordActivity(
        action: 'updated',
        entityType: 'user',
        entityId: user.id,
        newValues: {
          'username': user.username,
          'name': user.name,
          'role': user.role,
          'status': user.status
        },
      );
    }
  }

  Future<void> deleteUser(int id, {String? reason}) async {
    requireSuperAdmin('user termination/deletion');
    final actor = AuthService.currentUser;
    if (actor != null && actor.id == id) {
      throw StateError('Cannot delete the currently logged-in user.');
    }

    final existingRows = await db.query(
      'users',
      where: 'id = ? AND deleted_at IS NULL',
      whereArgs: [id],
      limit: 1,
    );
    if (existingRows.isEmpty) return;
    final target = User.fromMap(existingRows.first);
    if (actor != null &&
        !actor.isSuperAdmin &&
        _isPrivilegedRole(target.role)) {
      throw StateError(
          'Only SuperAdmin can delete Admin or SuperAdmin accounts.');
    }
    if (_isSuperAdminRole(target.role)) {
      final countRes = await db.rawQuery(
        "SELECT COUNT(*) AS cnt FROM users WHERE deleted_at IS NULL AND LOWER(role) IN ('superadmin', 'owner') AND LOWER(status) = 'active' AND id != ?",
        [id],
      );
      final otherActiveSuperAdmins =
          (countRes.first['cnt'] as num?)?.toInt() ?? 0;
      if (otherActiveSuperAdmins == 0) {
        throw StateError('Cannot delete the last active SuperAdmin account.');
      }
    }

    // Soft-delete & deactivate user so historical invoices, registers & audit logs stay attributable
    await softDeleteRow(
      db,
      'users',
      id,
      reason: reason,
      extraUpdates: const {'status': 'inactive'},
    );
    await _syncLinkedHrmRecordInExecutor(db, target, markTerminated: true);
    await queueSyncItemInTxn(
      db,
      entityType: 'user',
      entityId: id.toString(),
      action: 'delete',
      payload: {'id': id, 'username': target.username},
    );
    await recordActivity(
      action: 'deleted',
      entityType: 'user',
      entityId: id,
      oldValues: {
        'username': target.username,
        'name': target.name,
        'role': target.role,
      },
    );
  }

  // ===================== RBAC ROLES & PERMISSIONS =====================

  Future<List<AppRole>> getRoles() async {
    final roleRows = await db.query('roles', orderBy: 'is_system DESC, id ASC');
    final permRows = await db.query('role_permissions');
    final permsByRole = <int, List<String>>{};
    for (final pRow in permRows) {
      final rid = pRow['role_id'] as int?;
      final key = pRow['permission_key'] as String?;
      if (rid != null && key != null) {
        permsByRole.putIfAbsent(rid, () => <String>[]).add(key);
      }
    }
    return roleRows
        .map((r) => AppRole.fromMap(
              r,
              permissions: permsByRole[r['id'] as int?] ?? const [],
            ))
        .toList();
  }

  Future<AppRole?> getRoleByName(String name) async {
    final rows = await db.query(
      'roles',
      where: 'LOWER(name) = ?',
      whereArgs: [name.trim().toLowerCase()],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final rid = rows.first['id'] as int;
    final perms = await getRolePermissions(rid);
    return AppRole.fromMap(rows.first, permissions: perms);
  }

  Future<List<String>> getRolePermissions(int roleId) async {
    final rows = await db.query(
      'role_permissions',
      where: 'role_id = ?',
      whereArgs: [roleId],
      orderBy: 'permission_key ASC',
    );
    return rows
        .map((r) => r['permission_key'] as String?)
        .whereType<String>()
        .toList();
  }

  Future<int> saveRole(AppRole role) async {
    requireSuperAdmin('role management');
    final id = await db.transaction((txn) async {
      int roleId;
      final normalizedName =
          role.name.trim().toLowerCase().replaceAll(' ', '_');
      if (role.id != null) {
        final existingRows = await txn.query(
          'roles',
          where: 'id = ?',
          whereArgs: [role.id],
          limit: 1,
        );
        if (existingRows.isNotEmpty) {
          final isSys = (existingRows.first['is_system'] as int? ?? 0) == 1;
          final prevName = (existingRows.first['name'] as String? ?? '')
              .trim()
              .toLowerCase();
          if (isSys && prevName != normalizedName) {
            throw StateError('System default roles cannot be renamed.');
          }
        }
        await txn.update(
          'roles',
          {
            'name': normalizedName,
            'display_name': role.displayName,
            'description': role.description,
          },
          where: 'id = ?',
          whereArgs: [role.id],
        );
        roleId = role.id!;
      } else {
        final existing = await txn.query(
          'roles',
          where: 'LOWER(name) = ?',
          whereArgs: [normalizedName],
          limit: 1,
        );
        if (existing.isNotEmpty) {
          roleId = existing.first['id'] as int;
          await txn.update(
            'roles',
            {
              'display_name': role.displayName,
              'description': role.description,
            },
            where: 'id = ?',
            whereArgs: [roleId],
          );
        } else {
          roleId = await txn.insert('roles', {
            'name': normalizedName,
            'display_name': role.displayName,
            'description': role.description,
            'is_system': role.isSystem ? 1 : 0,
            'created_at': DateTime.now().toIso8601String(),
          });
        }
      }

      await txn.delete('role_permissions',
          where: 'role_id = ?', whereArgs: [roleId]);
      for (final permKey in role.permissions.toSet()) {
        await txn.insert(
          'role_permissions',
          {'role_id': roleId, 'permission_key': permKey},
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
      }
      return roleId;
    });

    await recordActivity(
      action: role.id == null ? 'created' : 'updated',
      entityType: 'role',
      entityId: id,
      newValues: {
        'name': role.name,
        'display_name': role.displayName,
        'permissions_count': role.permissions.length,
      },
    );
    return id;
  }

  Future<void> setRolePermissions(
      int roleId, List<String> permissionKeys) async {
    requireSuperAdmin('role permissions');
    await db.transaction((txn) async {
      await txn.delete('role_permissions',
          where: 'role_id = ?', whereArgs: [roleId]);
      for (final key in permissionKeys.toSet()) {
        await txn.insert(
          'role_permissions',
          {'role_id': roleId, 'permission_key': key},
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
      }
    });
    await recordActivity(
      action: 'updated',
      entityType: 'role_permissions',
      entityId: roleId,
      newValues: {'permissions': permissionKeys},
    );
  }

  Future<bool> deleteRole(int roleId) async {
    requireSuperAdmin('role deletion');
    final rows =
        await db.query('roles', where: 'id = ?', whereArgs: [roleId], limit: 1);
    if (rows.isEmpty) return false;
    if ((rows.first['is_system'] as int? ?? 0) == 1) {
      throw StateError('System default roles cannot be deleted.');
    }
    final roleName = (rows.first['name'] as String? ?? '').trim().toLowerCase();
    final assignedRes = await db.rawQuery(
      'SELECT COUNT(*) AS cnt FROM users WHERE deleted_at IS NULL AND (role_id = ? OR LOWER(role) = ?)',
      [roleId, roleName],
    );
    final assignedCount = (assignedRes.first['cnt'] as num?)?.toInt() ?? 0;
    if (assignedCount > 0) {
      throw StateError(
          'Cannot delete role "${rows.first['display_name'] ?? roleName}" because it is assigned to $assignedCount user(s).');
    }
    await db
        .delete('role_permissions', where: 'role_id = ?', whereArgs: [roleId]);
    await db.delete('roles', where: 'id = ?', whereArgs: [roleId]);
    await recordActivity(
        action: 'deleted', entityType: 'role', entityId: roleId);
    return true;
  }

  /// Resolves DB `role_permissions` merged with any per-user CSV overrides on [user].
  Future<List<String>> getEffectivePermissionsForUser(User user) async {
    if (user.isSuperAdmin || user.isAdmin) {
      return PermissionCatalog.allKeys;
    }
    final perms = <String>{};
    AppRole? dbRole;
    if (user.roleId != null) {
      final rows = await db.query('roles',
          where: 'id = ?', whereArgs: [user.roleId], limit: 1);
      if (rows.isNotEmpty) {
        final list = await getRolePermissions(user.roleId!);
        dbRole = AppRole.fromMap(rows.first, permissions: list);
      }
    }
    dbRole ??= await getRoleByName(user.role);
    if (dbRole != null) {
      perms.addAll(dbRole.permissions.map((e) => e.trim().toLowerCase()));
    } else {
      perms.addAll(PermissionCatalog.defaultPermissionsForRole(user.role));
    }

    final rawTokens = user.permissions
        .split(',')
        .map((e) => e.trim().toLowerCase())
        .where((e) => e.isNotEmpty)
        .toList();
    final hasCachedRbacBlob = rawTokens.contains('__rbac__');

    for (final clean in rawTokens) {
      if (clean == '__rbac__') continue;
      if (clean.startsWith('+') && clean.length > 1) {
        perms.add(clean.substring(1));
      } else if (clean.startsWith('-') && clean.length > 1) {
        perms.remove(clean.substring(1));
      } else if (!hasCachedRbacBlob) {
        // Only treat bare tokens as custom per-user grants when not part of a resolved __rbac__ cache.
        perms.add(clean);
      }
    }
    return perms.toList()..sort();
  }

  // ===================== ACTIVITY LOG & LEGACY AUDIT LOGGING =====================

  Future<int> logActivity({
    required String action,
    required String entityType,
    int? entityId,
    Map<String, dynamic>? oldValues,
    Map<String, dynamic>? newValues,
    String? userName,
    int? userId,
    String ipAddress = '127.0.0.1',
    DatabaseExecutor? txn,
  }) async {
    final activeUser = AuthService.currentUser;
    final resolvedUserId = userId ?? activeUser?.id;
    final resolvedUserName = (userName != null && userName.isNotEmpty)
        ? userName
        : (activeUser != null
            ? (activeUser.name.isNotEmpty
                ? activeUser.name
                : activeUser.username)
            : 'System');
    final nowIso = DateTime.now().toIso8601String();
    final executor = txn ?? db;

    return await executor.insert('activity_log', {
      'user_id': resolvedUserId,
      'user_name': resolvedUserName,
      'action': action,
      'entity_type': entityType,
      'entity_id': entityId,
      'old_values': oldValues != null ? jsonEncode(oldValues) : '',
      'new_values': newValues != null ? jsonEncode(newValues) : '',
      'ip_address': ipAddress,
      'created_at': nowIso,
    });
  }

  Future<List<ActivityLogEntry>> getActivityLogs({
    int limit = 200,
    String? entityType,
    String? action,
    String? search,
  }) async {
    final conditions = <String>[];
    final args = <dynamic>[];
    if (entityType != null && entityType.isNotEmpty && entityType != 'All') {
      conditions.add('entity_type = ?');
      args.add(entityType);
    }
    if (action != null && action.isNotEmpty && action != 'All') {
      conditions.add('action = ?');
      args.add(action);
    }
    if (search != null && search.trim().isNotEmpty) {
      final q = '%${search.trim()}%';
      conditions.add(
          '(user_name LIKE ? OR entity_type LIKE ? OR new_values LIKE ? OR old_values LIKE ?)');
      args.addAll([q, q, q, q]);
    }

    final rows = await db.query(
      'activity_log',
      where: conditions.isEmpty ? null : conditions.join(' AND '),
      whereArgs: args.isEmpty ? null : args,
      orderBy: 'id DESC',
      limit: limit,
    );
    return rows.map((r) => ActivityLogEntry.fromMap(r)).toList();
  }

  Future<int> logAuditAction({
    required String action,
    required String entityType,
    String? entityId,
    int? userId,
    required String userName,
    String? details,
    String? oldValues,
    String? newValues,
    String? ipAddress,
  }) async {
    final entry = AuditLog(
      action: action,
      entityType: entityType,
      entityId: entityId,
      userId: userId,
      userName: userName,
      details: details ?? '',
      oldValues: oldValues ?? '',
      newValues: newValues ?? '',
      ipAddress: ipAddress ?? '127.0.0.1',
      timestamp: DateTime.now().toIso8601String(),
    );
    return await db.insert('audit_logs', entry.toMap());
  }

  Future<List<AuditLog>> getAuditLogs(
      {int limit = 100, String? entityType}) async {
    final where = entityType != null ? 'entity_type = ?' : null;
    final whereArgs = entityType != null ? [entityType] : null;
    final res = await db.query(
      'audit_logs',
      where: where,
      whereArgs: whereArgs,
      orderBy: 'id DESC',
      limit: limit,
    );
    return res.map((m) => AuditLog.fromMap(m)).toList();
  }

  // ===================== UNIFIED HRM STAFF & OPTIONAL LOGIN SYNC =====================

  static String _formatShortJoiningDate(DateTime dt) {
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final day = dt.day.toString().padLeft(2, '0');
    return '$day ${months[dt.month - 1]} ${dt.year}';
  }

  static String normalizeStaffStatus(String? raw) {
    switch ((raw ?? '').trim().toLowerCase()) {
      case 'suspended':
      case 'inactive':
      case 'disabled':
        return 'suspended';
      case 'terminated':
      case 'deleted':
      case 'removed':
        return 'terminated';
      default:
        return 'active';
    }
  }

  Future<String> generateNextEmpId({DatabaseExecutor? executor}) async {
    final rows = await dbService.industryModulesRepo.getModuleRecords(
      'hrm',
      recordType: 'employee',
      txn: executor,
    );
    int maxNum = 0;
    final regex = RegExp(r'^EMP-(\d+)$', caseSensitive: false);
    for (final r in rows) {
      final rawId = (r['empId'] as String? ?? '').trim();
      final m = regex.firstMatch(rawId);
      if (m != null) {
        final n = int.tryParse(m.group(1) ?? '') ?? 0;
        if (n > maxNum) maxNum = n;
      }
    }
    final next = maxNum + 1;
    return 'EMP-${next.toString().padLeft(2, '0')}';
  }

  Future<Map<String, dynamic>?> getHrmEmployeeForUser(
    int userId, {
    String? fallbackName,
    DatabaseExecutor? executor,
  }) async {
    final rows = await dbService.industryModulesRepo.getModuleRecords(
      'hrm',
      recordType: 'employee',
      txn: executor,
    );
    for (final r in rows) {
      final linkedId = (r['userId'] as num?)?.toInt();
      if (linkedId != null && linkedId == userId) {
        return r;
      }
    }
    final cleanName = (fallbackName ?? '').trim().toLowerCase();
    if (cleanName.isNotEmpty) {
      for (final r in rows) {
        final linkedId = (r['userId'] as num?)?.toInt();
        final rName = (r['name'] as String? ?? '').trim().toLowerCase();
        if (linkedId == null && rName == cleanName) {
          return r;
        }
      }
    }
    return null;
  }

  Future<void> _syncLinkedHrmRecordInExecutor(
    DatabaseExecutor executor,
    User user, {
    bool markTerminated = false,
  }) async {
    final uid = user.id;
    if (uid == null) return;
    final existing = await getHrmEmployeeForUser(uid, executor: executor);
    if (existing == null) return;

    final hrmDbId = (existing['_dbId'] as num?)?.toInt();
    if (hrmDbId == null) return;

    final nextStatus = markTerminated
        ? 'terminated'
        : (user.isActive ? 'active' : 'suspended');
    final nextHasLogin = !markTerminated && user.isActive;
    final updated = Map<String, dynamic>.from(existing)
      ..['name'] = user.name
      ..['phone'] = user.phone
      ..['username'] = markTerminated ? '' : user.username
      ..['loginRole'] = user.role
      ..['userId'] = markTerminated ? null : uid
      ..['hasLogin'] = nextHasLogin
      ..['staffStatus'] = nextStatus;

    final empId = (updated['empId'] as String? ?? 'EMP-00').trim();
    await dbService.industryModulesRepo.saveModuleRecord(
      id: hrmDbId,
      moduleKey: 'hrm',
      recordType: 'employee',
      title: '$empId • ${user.name}',
      status: markTerminated
          ? 'terminated'
          : (existing['_status'] as String? ?? 'Present'),
      data: updated,
      txn: executor,
    );
  }

  /// Creates or updates an HR employee record and optionally creates, activates,
  /// or disables their linked POS login account in a single SQLite transaction.
  Future<Map<String, dynamic>> saveHrmStaffWithOptionalLogin({
    int? hrmDbId,
    String? empId,
    required String name,
    required String designation,
    String phone = '',
    double salary = 0.0,
    String staffStatus = 'active',
    bool allowLogin = false,
    int? existingUserId,
    String username = '',
    String rawPassword = '',
    String loginRole = 'cashier',
    int branchId = 1,
    String branchName = 'Main Branch HQ',
    String email = '',
    bool mustChangePassword = false,
    String? attendance,
    String? joining,
  }) async {
    requireSuperAdmin('staff, salary & login management');

    final cleanName = name.trim();
    final cleanDesig = designation.trim();
    final cleanPhone = phone.trim();
    final cleanUsername = username.trim();
    final cleanPassword = rawPassword.trim();
    final cleanEmail = email.trim();
    if (cleanName.isEmpty) {
      throw ArgumentError('Staff full name is required.');
    }
    if (cleanDesig.isEmpty) {
      throw ArgumentError('Designation / Role is required.');
    }
    if (salary < 0 || !salary.isFinite) {
      throw ArgumentError('Salary must be zero or greater.');
    }

    final normalizedStatus = normalizeStaffStatus(staffStatus);
    final effectiveLoginActive = allowLogin && normalizedStatus == 'active';

    return await db.transaction((txn) async {
      final resolvedEmpId = (empId != null && empId.trim().isNotEmpty)
          ? empId.trim()
          : await generateNextEmpId(executor: txn);

      User? existingUser;
      if (existingUserId != null && existingUserId > 0) {
        final uRows = await txn.query(
          'users',
          where: 'id = ? AND deleted_at IS NULL',
          whereArgs: [existingUserId],
          limit: 1,
        );
        if (uRows.isNotEmpty) {
          existingUser = User.fromMap(uRows.first);
        }
      }

      int? linkedUserId = existingUser?.id;
      String linkedUsername = existingUser?.username ?? cleanUsername;
      String linkedLoginRole = existingUser?.role ?? loginRole.trim();
      if (linkedLoginRole.isEmpty) linkedLoginRole = 'cashier';

      if (existingUser != null) {
        final targetRole =
            loginRole.trim().isNotEmpty ? loginRole.trim() : existingUser.role;
        final targetUsername =
            cleanUsername.isNotEmpty ? cleanUsername : existingUser.username;
        if (cleanPassword.isNotEmpty) {
          final strengthErr = AuthService.validatePasswordStrength(
            cleanPassword,
            username: targetUsername,
          );
          if (strengthErr != null) {
            throw ArgumentError(strengthErr);
          }
        }

        // Check duplicate username if changed
        if (targetUsername.toLowerCase() !=
            existingUser.username.toLowerCase()) {
          final dup = await txn.query(
            'users',
            columns: ['id'],
            where: 'LOWER(username) = ? AND id != ? AND deleted_at IS NULL',
            whereArgs: [targetUsername.toLowerCase(), existingUser.id],
            limit: 1,
          );
          if (dup.isNotEmpty) {
            throw StateError('Username "$targetUsername" already exists.');
          }
        }

        final targetUserStatus = effectiveLoginActive ? 'active' : 'inactive';
        // Protect last active SuperAdmin from accidental deactivation
        final wasActiveSuper =
            _isSuperAdminRole(existingUser.role) && existingUser.isActive;
        final remainsActiveSuper =
            _isSuperAdminRole(targetRole) && targetUserStatus == 'active';
        if (wasActiveSuper && !remainsActiveSuper) {
          final countRes = await txn.rawQuery(
            "SELECT COUNT(*) AS cnt FROM users WHERE deleted_at IS NULL AND LOWER(role) IN ('superadmin', 'owner') AND LOWER(status) = 'active' AND id != ?",
            [existingUser.id],
          );
          final otherActive = (countRes.first['cnt'] as num?)?.toInt() ?? 0;
          if (otherActive == 0) {
            throw StateError(
                'Cannot disable login for the last active SuperAdmin account.');
          }
        }

        final roleRows = await txn.query(
          'roles',
          columns: ['id'],
          where: 'LOWER(name) = ?',
          whereArgs: [targetRole.toLowerCase()],
          limit: 1,
        );
        final resolvedRoleId = roleRows.isNotEmpty
            ? roleRows.first['id'] as int?
            : existingUser.roleId;

        final updatedUser = existingUser.copyWith(
          name: cleanName,
          username: targetUsername,
          phone: cleanPhone,
          email: cleanEmail.isNotEmpty ? cleanEmail : existingUser.email,
          role: targetRole,
          roleId: resolvedRoleId,
          status: targetUserStatus,
          branchId: branchId,
          branchName: branchName,
          mustChangePassword: mustChangePassword,
          password: cleanPassword.isNotEmpty
              ? AuthService.hashPassword(cleanPassword)
              : existingUser.password,
          passwordChangedAt: cleanPassword.isNotEmpty
              ? DateTime.now().toIso8601String()
              : existingUser.passwordChangedAt,
        );

        await txn.update(
          'users',
          updatedUser.toMap(),
          where: 'id = ?',
          whereArgs: [existingUser.id],
        );
        linkedUserId = existingUser.id;
        linkedUsername = targetUsername;
        linkedLoginRole = targetRole;
      } else if (allowLogin) {
        if (cleanUsername.isEmpty) {
          throw ArgumentError(
              'Username (Login ID) is required to enable POS login.');
        }
        if (cleanPassword.isEmpty) {
          throw ArgumentError(
              'Password is required when creating a new POS login account.');
        }
        final strengthErr = AuthService.validatePasswordStrength(
          cleanPassword,
          username: cleanUsername,
        );
        if (strengthErr != null) {
          throw ArgumentError(strengthErr);
        }
        final dup = await txn.query(
          'users',
          columns: ['id'],
          where: 'LOWER(username) = ? AND deleted_at IS NULL',
          whereArgs: [cleanUsername.toLowerCase()],
          limit: 1,
        );
        if (dup.isNotEmpty) {
          throw StateError('Username "$cleanUsername" already exists.');
        }
        final targetRole =
            loginRole.trim().isNotEmpty ? loginRole.trim() : 'cashier';
        final roleRows = await txn.query(
          'roles',
          columns: ['id'],
          where: 'LOWER(name) = ?',
          whereArgs: [targetRole.toLowerCase()],
          limit: 1,
        );
        final resolvedRoleId =
            roleRows.isNotEmpty ? roleRows.first['id'] as int? : null;
        final isAdm = _isPrivilegedRole(targetRole);
        final isMgr = targetRole.toLowerCase() == 'manager';

        final newUser = User(
          name: cleanName,
          username: cleanUsername,
          password: AuthService.hashPassword(cleanPassword),
          email: cleanEmail,
          phone: cleanPhone,
          role: targetRole,
          roleId: resolvedRoleId,
          status: effectiveLoginActive ? 'active' : 'inactive',
          branchId: branchId,
          branchName: branchName,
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
        linkedUserId = await txn.insert(
          'users',
          newUser.toMap(),
          conflictAlgorithm: ConflictAlgorithm.abort,
        );
        linkedUsername = cleanUsername;
        linkedLoginRole = targetRole;
      }

      if (linkedUserId != null && linkedUserId > 0) {
        final uSyncRows = await txn.query(
          'users',
          where: 'id = ?',
          whereArgs: [linkedUserId],
          limit: 1,
        );
        if (uSyncRows.isNotEmpty) {
          await queueSyncItemInTxn(
            txn,
            entityType: 'user',
            entityId: linkedUserId.toString(),
            action: existingUser != null ? 'update' : 'create',
            payload: {'user': Map<String, dynamic>.from(uSyncRows.first)},
          );
        }
      }

      final empPayload = <String, dynamic>{
        'empId': resolvedEmpId,
        'name': cleanName,
        'role': cleanDesig,
        'phone': cleanPhone,
        'salary': salary,
        'attendance': attendance ?? 'Present',
        'joining': (joining != null && joining.trim().isNotEmpty)
            ? joining.trim()
            : _formatShortJoiningDate(DateTime.now()),
        'staffStatus': normalizedStatus,
        'userId': linkedUserId,
        'username': linkedUsername,
        'loginRole': linkedLoginRole,
        'hasLogin': effectiveLoginActive,
      };

      final savedHrmId = await dbService.industryModulesRepo.saveModuleRecord(
        id: hrmDbId,
        moduleKey: 'hrm',
        recordType: 'employee',
        title: '$resolvedEmpId • $cleanName',
        status: normalizedStatus == 'active'
            ? (attendance ?? 'Present')
            : normalizedStatus,
        data: empPayload,
        txn: txn,
      );

      await recordActivity(
        action: hrmDbId == null ? 'created' : 'updated',
        entityType: 'hrm_employee',
        entityId: savedHrmId,
        newValues: {
          'empId': resolvedEmpId,
          'name': cleanName,
          'salary': salary,
          'staffStatus': normalizedStatus,
          'hasLogin': effectiveLoginActive,
          'userId': linkedUserId,
        },
        txn: txn,
      );

      return <String, dynamic>{
        ...empPayload,
        '_dbId': savedHrmId,
      };
    });
  }

  /// Toggles an existing linked employee's POS login ON or OFF immediately.
  Future<Map<String, dynamic>> toggleHrmEmployeeLogin({
    required Map<String, dynamic> employee,
    required bool enable,
  }) async {
    requireSuperAdmin('POS login toggle');
    final hrmDbId = (employee['_dbId'] as num?)?.toInt();
    final userId = (employee['userId'] as num?)?.toInt();
    final staffStatus =
        normalizeStaffStatus(employee['staffStatus'] as String?);
    if (enable && staffStatus != 'active') {
      throw StateError(
          'Restore employee status to Active before enabling POS login.');
    }
    if (enable && (userId == null || userId <= 0)) {
      throw StateError('NO_CREDENTIALS');
    }

    return await db.transaction((txn) async {
      if (userId != null && userId > 0) {
        final rows = await txn.query(
          'users',
          where: 'id = ? AND deleted_at IS NULL',
          whereArgs: [userId],
          limit: 1,
        );
        if (rows.isEmpty) {
          if (enable) {
            throw StateError('NO_CREDENTIALS');
          }
        } else {
          final target = User.fromMap(rows.first);
          if (!enable && _isSuperAdminRole(target.role) && target.isActive) {
            final countRes = await txn.rawQuery(
              "SELECT COUNT(*) AS cnt FROM users WHERE deleted_at IS NULL AND LOWER(role) IN ('superadmin', 'owner') AND LOWER(status) = 'active' AND id != ?",
              [userId],
            );
            final otherActive = (countRes.first['cnt'] as num?)?.toInt() ?? 0;
            if (otherActive == 0) {
              throw StateError(
                  'Cannot disable login for the last active SuperAdmin account.');
            }
          }
          await txn.update(
            'users',
            {'status': enable ? 'active' : 'inactive'},
            where: 'id = ?',
            whereArgs: [userId],
          );
        }
      }

      final updated = Map<String, dynamic>.from(employee)
        ..['hasLogin'] = enable && staffStatus == 'active';
      final empId = (updated['empId'] as String? ?? 'EMP-00').trim();
      final empName = (updated['name'] as String? ?? '').trim();
      final savedId = await dbService.industryModulesRepo.saveModuleRecord(
        id: hrmDbId,
        moduleKey: 'hrm',
        recordType: 'employee',
        title: '$empId • $empName',
        status: staffStatus == 'active'
            ? (updated['attendance'] as String? ?? 'Present')
            : staffStatus,
        data: updated,
        txn: txn,
      );
      return <String, dynamic>{...updated, '_dbId': savedId};
    });
  }

  /// Syncs a User Management account with an HR & Payroll employee entry.
  Future<void> syncUserToHrmEmployee(
    User user, {
    required bool includeInPayroll,
    required double salary,
    int? existingHrmDbId,
  }) async {
    requireSuperAdmin('staff & payroll synchronization');
    final uid = user.id;
    if (uid == null) return;

    final rows = await dbService.industryModulesRepo.getModuleRecords(
      'hrm',
      recordType: 'employee',
    );
    Map<String, dynamic>? existing;
    if (existingHrmDbId != null) {
      for (final r in rows) {
        if ((r['_dbId'] as num?)?.toInt() == existingHrmDbId) {
          existing = r;
          break;
        }
      }
    }
    existing ??= await getHrmEmployeeForUser(uid, fallbackName: user.name);
    final resolvedHrmId =
        existingHrmDbId ?? (existing?['_dbId'] as num?)?.toInt();

    if (!includeInPayroll) {
      if (resolvedHrmId != null && existing != null) {
        final updated = Map<String, dynamic>.from(existing)
          ..['userId'] = uid
          ..['username'] = user.username
          ..['loginRole'] = user.role
          ..['hasLogin'] = user.isActive;
        await dbService.industryModulesRepo.saveModuleRecord(
          id: resolvedHrmId,
          moduleKey: 'hrm',
          recordType: 'employee',
          title: '${updated['empId']} • ${updated['name']}',
          status: (updated['staffStatus'] as String? ?? 'active') == 'active'
              ? (updated['attendance'] as String? ?? 'Present')
              : (updated['staffStatus'] as String),
          data: updated,
        );
      }
      return;
    }

    final empId = existing?['empId'] as String? ?? await generateNextEmpId();
    final staffStatus = user.isActive ? 'active' : 'suspended';
    final designation = (existing?['role'] as String? ?? '').trim().isNotEmpty
        ? (existing!['role'] as String)
        : (user.role.isNotEmpty
            ? user.role[0].toUpperCase() + user.role.substring(1)
            : 'Staff');

    final payload = <String, dynamic>{
      'empId': empId,
      'name': user.name,
      'role': designation,
      'phone': user.phone,
      'salary': salary,
      'attendance': existing?['attendance'] ?? 'Present',
      'joining':
          existing?['joining'] ?? _formatShortJoiningDate(DateTime.now()),
      'staffStatus': staffStatus,
      'userId': uid,
      'username': user.username,
      'loginRole': user.role,
      'hasLogin': user.isActive,
    };

    await dbService.industryModulesRepo.saveModuleRecord(
      id: resolvedHrmId,
      moduleKey: 'hrm',
      recordType: 'employee',
      title: '$empId • ${user.name}',
      status: staffStatus == 'active'
          ? (payload['attendance'] as String)
          : staffStatus,
      data: payload,
    );
  }
}
