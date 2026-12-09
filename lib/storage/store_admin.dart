part of 'clinic_store.dart';

/// Administration: provisioning, accounts, policies, devices, licensing, backup ledger.
extension ClinicStoreAdmin on ClinicStore {
  Future<void> configureClinic({
    required String clinicName,
    required String ownerName,
    required String password,
    String currency = 'USD',
    String timezone = 'local',
    String phone = '',
    String address = '',
    String specialty = 'dental',
    String backupPolicy = 'daily',
  }) async {
    if (configured) throw StateError('العيادة معدة مسبقاً');
    if (clinicName.trim().length < 3) throw ArgumentError('اسم العيادة قصير');
    if (ownerName.trim().length < 3) throw ArgumentError('اسم الطبيب المالك قصير');
    if (!MoneyRules.currencies.containsKey(currency)) {
      throw ArgumentError('عملة غير مدعومة؛ يقبل النظام العملات ذات المنزلتين العشريتين فقط');
    }
    final weakness = PasswordService.validateStrength(password);
    if (weakness != null) throw ArgumentError(weakness);
    final salt = PasswordService.randomSalt();
    final hash = await PasswordService.derive(password, salt);
    final id = newId;
    database.transaction(() {
      final entries = {
        'clinic_id': id,
        'clinic_name': clinicName.trim(),
        'owner_name': ownerName.trim(),
        'clinic_phone': phone,
        'clinic_address': address,
        'currency': currency,
        'timezone': timezone,
        'specialty': specialty,
        'backup_policy': backupPolicy,
        'language': 'ar',
        'policy_version': '1',
        'created_at': now,
        'sync_enabled': '1',
        'coordinator_device_id': identity.deviceId,
        'app_version': '1.0.0',
      };
      for (final e in entries.entries) {
        database.execute('INSERT INTO settings(k,v) VALUES(?,?)', [e.key, e.value]);
      }
      database.execute(
        'INSERT INTO users(id,name,role,pass_hash,pass_salt,created_at,pass_iterations) VALUES(?,?,?,?,?,?,?)',
        ['owner', ownerName.trim(), 'owner', hash, salt, now, PasswordService.defaultIterations],
      );
      database.execute(
        "INSERT INTO branches(id,name,address,phone,active) VALUES(?,?,?,?,1)",
        ['main', 'الفرع الرئيسي', address, phone],
      );
      for (final chair in ['كرسي 1', 'كرسي 2', 'كرسي 3']) {
        database.execute(
          "INSERT INTO clinic_resources(id,name,kind,branch_id,active) VALUES(?,?,?, ?,1)",
          [newId, chair, 'chair', 'main'],
        );
      }
      _currentUserId = 'owner';
      _currentUser = User.fromRow(database.query("SELECT * FROM users WHERE id='owner'").first);
      audit('clinic.setup', id, details: 'currency=$currency', actor: 'owner');
    });
    registerSelfDevice();
    updated();
  }

  void updateClinicInfo({
    String? name,
    String? currency,
    double? conversionFactor,
    String? exchangeRateExplanation,
    String? timezone,
    String? phone,
    String? address,
    String? specialty,
  }) {
    require('settings', 'edit');
    if (currency != null && !MoneyRules.currencies.containsKey(currency)) {
      throw ArgumentError('عملة غير مدعومة؛ يقبل النظام العملات ذات المنزلتين العشريتين فقط');
    }

    final currentCurrency = this.currency;
    final isChangingCurrency = currency != null && currency != currentCurrency;

    if (isChangingCurrency) {
      // The currency setting is the denomination of every existing minor-unit
      // amount. Without per-transaction currency, changing it after the first
      // financial record would silently relabel or round historical money.
      const financialTables = [
        'invoices', 'payments', 'refunds', 'expenses', 'dental_lab_orders',
        'procedure_consumables', 'treatment_plans', 'orthopedic_procedures',
        'orthopedic_consumables', 'cash_shifts', 'shifts', 'service_price_history',
      ];
      for (final table in financialTables) {
        if (database.query(
          "SELECT 1 FROM sqlite_master WHERE type='table' AND name=?", [table],
        ).isEmpty) {
          continue;
        }
        if (database.query('SELECT 1 FROM $table LIMIT 1').isNotEmpty) {
          throw StateError('لا يمكن تغيير عملة دفتر العيادة بعد تسجيل معاملات مالية؛ احتفظ بالعملة الأصلية واستخدم تقرير تحويل مستقل');
        }
      }
      if (database.query(
        'SELECT 1 FROM service_catalog WHERE default_price_minor<>0 LIMIT 1',
      ).isNotEmpty) {
        throw StateError('لا يمكن تغيير عملة دفتر العيادة مع وجود أسعار خدمات؛ اضبط العملة قبل تعريف الأسعار');
      }
    }

    database.transaction(() {
      if (name != null && name.trim().length >= 3) {
        database.execute("UPDATE settings SET v=? WHERE k='clinic_name'", [name.trim()]);
      }

      if (isChangingCurrency) {
        audit('currency.changed.empty_ledger', clinicId,
          details: 'من $currentCurrency إلى $currency');
        database.execute(
          "INSERT INTO settings(k,v) VALUES('reporting_currency',?) ON CONFLICT(k) DO UPDATE SET v=excluded.v",
          [currency],
        );
        database.execute(
          "INSERT INTO settings(k,v) VALUES('reporting_rate','1') ON CONFLICT(k) DO UPDATE SET v='1'",
        );
      }

      for (final e in {
        'currency': currency,
        'timezone': timezone,
        'clinic_phone': phone,
        'clinic_address': address,
        'specialty': specialty,
      }.entries) {
        if (e.value != null) {
          database.execute(
            'INSERT INTO settings(k,v) VALUES(?,?) ON CONFLICT(k) DO UPDATE SET v=excluded.v',
            [e.key, e.value],
          );
        }
      }
      audit('clinic.settings', clinicId);
    });
    updated();
  }

  String get clinicPhone => getSetting('clinic_phone') ?? '';
  String get clinicAddress => getSetting('clinic_address') ?? '';

  void setReportingCurrency({required String currencyCode, required String rate}) {
    require('settings', 'edit');
    if (!MoneyRules.currencies.containsKey(currencyCode)) {
      throw ArgumentError('عملة التقرير غير مدعومة');
    }
    if (currencyCode == currency && rate != '1') {
      throw ArgumentError('سعر صرف عملة دفتر العيادة يجب أن يساوي 1');
    }
    MoneyRules.convertForDisplay(100, rate);
    database.transaction(() {
      database.execute(
        "INSERT INTO settings(k,v) VALUES('reporting_currency',?) ON CONFLICT(k) DO UPDATE SET v=excluded.v",
        [currencyCode],
      );
      database.execute(
        "INSERT INTO settings(k,v) VALUES('reporting_rate',?) ON CONFLICT(k) DO UPDATE SET v=excluded.v",
        [rate],
      );
      audit('currency.reporting', clinicId,
        details: 'ledger=$currency report=$currencyCode rate=$rate');
    });
    updated();
  }

  // ------------------------------------------------------------------ users

  List<User> get users {
    require('users', 'view');
    return database.query('SELECT * FROM users ORDER BY created_at').map(User.fromRow).toList();
  }

  User? userById(String id) {
    final rows = database.query('SELECT * FROM users WHERE id=?', [id]);
    return rows.isEmpty ? null : User.fromRow(rows.first);
  }

  List<User> get practitioners => database
      .query("SELECT * FROM users WHERE active=1 AND role IN ('owner','doctor') ORDER BY created_at")
      .map(User.fromRow)
      .toList();

  Future<User> createUser({
    required String name,
    required String role,
    required String password,
    String specialty = '',
  }) async {
    require('users', 'edit');
    if (!roleLabels.containsKey(role) || role == 'owner') throw ArgumentError('دور غير صالح');
    if (name.trim().length < 3) throw ArgumentError('اسم المستخدم قصير');
    final weakness = PasswordService.validateStrength(password);
    if (weakness != null) throw ArgumentError(weakness);
    final evaluation = licenseEvaluation;
    if (evaluation != null && evaluation.isValid) {
      final activeUsers = database.query('SELECT COUNT(*) AS c FROM users WHERE active=1').first['c'] as int;
      if (activeUsers >= evaluation.claims!.maxActiveUsers) {
        throw StateError('بلغت حد المستخدمين النشطين في الترخيص (${evaluation.claims!.maxActiveUsers}). اطلب ترقية الترخيص.');
      }
      if (role == 'doctor') {
        final doctors = database.query("SELECT COUNT(*) AS c FROM users WHERE active=1 AND role IN ('owner','doctor')").first['c'] as int;
        if (doctors >= evaluation.claims!.maxDoctors) {
          throw StateError('بلغت حد الأطباء في الترخيص (${evaluation.claims!.maxDoctors}).');
        }
      }
    }
    final salt = PasswordService.randomSalt();
    final hash = await PasswordService.derive(password, salt);
    final id = newId;
    database.transaction(() {
      database.execute(
        'INSERT INTO users(id,name,role,pass_hash,pass_salt,created_at,specialty,pass_iterations) VALUES(?,?,?,?,?,?,?,?)',
        [id, name.trim(), role, hash, salt, now, specialty, PasswordService.defaultIterations],
      );
      audit('user.create', id, details: 'role=$role');
      // Passwords and salts are strictly device-local secrets and must never enter the replication outbox
      enqueueOperation(entity: 'user', entityId: id, action: 'insert', payload: {
        'id': id, 'name': name.trim(), 'role': role, 'specialty': specialty, 'active': 1,
        'created_at': now,
      });
    });
    updated();
    return userById(id)!;
  }

  void setUserActive(String userId, bool active) {
    require('users', 'edit');
    if (userId == 'owner') throw StateError('لا يمكن إيقاف حساب المالك');
    database.transaction(() {
      database.execute('UPDATE users SET active=? WHERE id=?', [active ? 1 : 0, userId]);
      audit(active ? 'user.activate' : 'user.deactivate', userId);
      enqueueOperation(entity: 'user', entityId: userId, action: 'update', payload: {'id': userId, 'active': active ? 1 : 0});
    });
    updated();
  }

  Future<void> resetUserPassword(String userId, String newPassword) async {
    require('users', 'edit');
    final weakness = PasswordService.validateStrength(newPassword);
    if (weakness != null) throw ArgumentError(weakness);
    final salt = PasswordService.randomSalt();
    final hash = await PasswordService.derive(newPassword, salt);
    database.transaction(() {
      database.execute(
        'UPDATE users SET pass_hash=?,pass_salt=?,pass_iterations=?,failed_attempts=0,locked_until=NULL WHERE id=?',
        [hash, salt, PasswordService.defaultIterations, userId],
      );
      audit('user.password_reset', userId);
    });
    updated();
  }

  void terminateUserSession(String userId) {
    require('users', 'edit');
    if (userId.isEmpty) throw ArgumentError('معرف المستخدم مطلوب');
    audit('session.terminate', userId, details: 'forced_by=$currentUserId');
    updated();
  }

  Future<void> changeOwnPassword(String currentPassword, String newPassword) async {
    if (_currentUserId.isEmpty) throw StateError('لا توجد جلسة');
    final rows = database.query('SELECT * FROM users WHERE id=?', [_currentUserId]);
    final iterations = (rows.first['pass_iterations'] as num?)?.toInt() ?? PasswordService.legacyIterations;
    final hash = await PasswordService.derive(currentPassword, rows.first['pass_salt'] as String, iterations: iterations);
    if (!PasswordService.same(hash, rows.first['pass_hash'] as String)) {
      throw StateError('كلمة المرور الحالية غير صحيحة');
    }
    final weakness = PasswordService.validateStrength(newPassword);
    if (weakness != null) throw ArgumentError(weakness);
    final salt = PasswordService.randomSalt();
    final newHash = await PasswordService.derive(newPassword, salt);
    database.transaction(() {
      database.execute(
        'UPDATE users SET pass_hash=?,pass_salt=?,pass_iterations=? WHERE id=?',
        [newHash, salt, PasswordService.defaultIterations, _currentUserId],
      );
      audit('user.password_change', _currentUserId);
    });
    updated();
  }

  void overridePermission(String userId, String resource, String action, bool allowed) {
    require('users', 'edit');
    if (userId == 'owner') throw StateError('صلاحيات المالك ثابتة');
    if (!resources.containsKey(resource) || !actions.contains(action)) throw ArgumentError('سياسة غير صالحة');
    database.transaction(() {
      final pv = policyVersion + 1;
      database.execute(
        'INSERT INTO permission_overrides(user_id,resource,action,allowed,policy_version,updated_at,updated_by) VALUES(?,?,?,?,?,?,?) '
        'ON CONFLICT(user_id,resource,action) DO UPDATE SET allowed=excluded.allowed,policy_version=excluded.policy_version,updated_at=excluded.updated_at,updated_by=excluded.updated_by',
        [userId, resource, action, allowed ? 1 : 0, pv, now, _currentUserId],
      );
      database.execute("UPDATE settings SET v=? WHERE k='policy_version'", [pv.toString()]);
      audit('permission.override', userId, details: '$resource:$action=$allowed policy=$pv');
      enqueueOperation(entity: 'permission_policy', entityId: userId, action: 'update', baseVersion: pv, payload: {
        'user_id': userId,
        'policy_version': pv,
        'overrides': database.query('SELECT user_id,resource,action,allowed FROM permission_overrides'),
      });
    });
    updated();
  }

  Map<String, bool> permissionMatrix(String userId) {
    final out = <String, bool>{};
    for (final r in resources.keys) {
      for (final a in actions) {
        out['$r:$a'] = can(r, a, userId: userId);
      }
    }
    return out;
  }

  // ------------------------------------------------------------------ devices

  void registerSelfDevice() {
    if (!configured) return;
    final existing = database.query('SELECT id,status FROM devices WHERE id=?', [identity.deviceId]);
    if (existing.isNotEmpty) {
      database.execute('UPDATE devices SET last_seen=?,name=?,platform=? WHERE id=?', [now, identity.name, identity.platform, identity.deviceId]);
      return;
    }
    final anyDevice = database.query('SELECT COUNT(*) AS c FROM devices').first['c'] as int;
    final status = anyDevice == 0 ? 'active' : 'pending';
    database.execute(
      'INSERT INTO devices(id,name,platform,public_key,x_public_key,fingerprint,status,joined_at,approved_by,last_seen,role) VALUES(?,?,?,?,?,?,?,?,?,?,?)',
      [
        identity.deviceId, identity.name, identity.platform, identity.publicKey, identity.xPublicKey,
        identity.fingerprint, status, now, anyDevice == 0 ? 'owner' : '', now,
        anyDevice == 0 ? 'coordinator' : 'peer',
      ],
    );
    if (anyDevice == 0) audit('device.register', identity.deviceId, details: 'first device');
  }

  List<Device> get devices {
    require('licensing', 'view');
    return database.query('SELECT * FROM devices ORDER BY joined_at').map((r) => Device.fromRow(r, selfId: identity.deviceId)).toList();
  }

  Device? deviceById(String id) {
    final rows = database.query('SELECT * FROM devices WHERE id=?', [id]);
    return rows.isEmpty ? null : Device.fromRow(rows.first, selfId: identity.deviceId);
  }

  List<Map<String, Object?>> get pairingRequests {
    require('licensing', 'view');
    return database.query("SELECT * FROM pairing_requests WHERE status='pending' ORDER BY created_at DESC");
  }

  void approvePairing(String requestId, {String role = 'peer'}) {
    require('licensing', 'edit');
    if (!isOwner) throw StateError('اعتماد الأجهزة من صلاحية المالك فقط');
    final rows = database.query('SELECT * FROM pairing_requests WHERE id=?', [requestId]);
    if (rows.isEmpty) throw StateError('طلب الاقتران غير موجود');
    final r = rows.first;
    if (r['status'] != 'pending') throw StateError('تمت معالجة هذا الطلب مسبقاً');
    if (DateTime.parse(r['expires_at'] as String).isBefore(DateTime.now().toUtc())) {
      throw StateError('انتهت صلاحية طلب الاقتران');
    }
    final evaluation = licenseEvaluation;
    if (evaluation != null && evaluation.isValid) {
      final active = database.query("SELECT COUNT(*) AS c FROM devices WHERE status='active'").first['c'] as int;
      if (active >= evaluation.claims!.maxRegisteredDevices) {
        throw StateError('بلغت حد الأجهزة في الترخيص (${evaluation.claims!.maxRegisteredDevices}).');
      }
    }
    database.transaction(() {
      database.execute(
        'INSERT INTO devices(id,name,platform,public_key,x_public_key,fingerprint,status,joined_at,approved_by,last_seen,role) VALUES(?,?,?,?,?,?,?,?,?,?,?) '
        'ON CONFLICT(id) DO UPDATE SET status=excluded.status,public_key=excluded.public_key,x_public_key=excluded.x_public_key,fingerprint=excluded.fingerprint,approved_by=excluded.approved_by,joined_at=excluded.joined_at,role=excluded.role',
        [r['device_id'], r['name'], r['platform'], r['public_key'], r['x_public_key'], r['fingerprint'], 'active', now, _currentUserId, now, role],
      );
      database.execute("UPDATE pairing_requests SET status='approved' WHERE id=?", [requestId]);
      database.execute("DELETE FROM device_revocations WHERE device_id=?", [r['device_id']]);
      audit('device.approve', r['device_id'] as String, details: 'fingerprint=${r['fingerprint']}');
      enqueueOperation(entity: 'device', entityId: r['device_id'] as String, action: 'insert', payload: {
        'id': r['device_id'], 'name': r['name'], 'platform': r['platform'], 'public_key': r['public_key'],
        'x_public_key': r['x_public_key'], 'fingerprint': r['fingerprint'], 'status': 'active', 'role': role,
      });
    });
    updated();
  }

  void denyPairing(String requestId) {
    require('licensing', 'edit');
    database.transaction(() {
      database.execute("UPDATE pairing_requests SET status='denied' WHERE id=?", [requestId]);
      audit('device.deny', requestId);
    });
    updated();
  }

  void revokeDevice(String deviceId, String reason) {
    require('licensing', 'edit');
    if (!isOwner) throw StateError('إلغاء الأجهزة من صلاحية المالك فقط');
    if (deviceId == identity.deviceId) throw StateError('لا يمكن إلغاء الجهاز الحالي');
    if (reason.trim().length < 5) throw ArgumentError('سبب الإلغاء مطلوب');
    database.transaction(() {
      database.execute("UPDATE devices SET status='revoked' WHERE id=?", [deviceId]);
      database.execute(
        'INSERT INTO device_revocations(device_id,revoked_at,approved_by,reason) VALUES(?,?,?,?) '
        'ON CONFLICT(device_id) DO UPDATE SET revoked_at=excluded.revoked_at,reason=excluded.reason',
        [deviceId, now, _currentUserId, reason],
      );
      audit('device.revoke', deviceId, details: reason);
      enqueueOperation(entity: 'device', entityId: deviceId, action: 'revoke', payload: {'id': deviceId, 'status': 'revoked', 'reason': reason});
    });
    updated();
  }

  void setCoordinator(String deviceId) {
    require('licensing', 'edit');
    if (!isOwner) throw StateError('تعيين المنسق من صلاحية المالك فقط');
    final device = deviceById(deviceId);
    if (device == null || !device.isActive) throw StateError('الجهاز غير موثوق');
    if (deviceId == coordinatorDeviceId) return;
    // A new term fences the previous coordinator: its older epoch is refused everywhere.
    final epoch = coordinatorEpoch + 1;
    database.transaction(() {
      database.execute("UPDATE settings SET v=? WHERE k='coordinator_device_id'", [deviceId]);
      database.execute(
        "INSERT INTO settings(k,v) VALUES('coordinator_epoch',?) ON CONFLICT(k) DO UPDATE SET v=excluded.v",
        [epoch.toString()],
      );
      database.execute("UPDATE devices SET role='peer'");
      database.execute("UPDATE devices SET role='coordinator' WHERE id=?", [deviceId]);
      audit('sync.coordinator', deviceId, details: 'epoch=$epoch');
      enqueueOperation(entity: 'coordinator', entityId: deviceId, action: 'elect', payload: {
        'coordinator_device_id': deviceId,
        'coordinator_epoch': epoch,
      });
    });
    updated();
  }

  void setSyncEnabled(bool enabled) {
    require('licensing', 'edit');
    database.transaction(() {
      database.execute("UPDATE settings SET v=? WHERE k='sync_enabled'", [enabled ? '1' : '0']);
      audit(enabled ? 'sync.enable' : 'sync.disable', clinicId);
    });
    updated();
  }

  List<Map<String, Object?>> get chairs =>
      database.query("SELECT * FROM clinic_resources WHERE kind='chair' AND active=1 ORDER BY name");

  void addChair(String name) {
    require('settings', 'edit');
    if (name.trim().isEmpty) throw ArgumentError('اسم الكرسي مطلوب');
    database.transaction(() {
      database.execute(
        "INSERT INTO clinic_resources(id,name,kind,branch_id,active) VALUES(?,?,?, ?,1)",
        [newId, name.trim(), 'chair', 'main'],
      );
      audit('resource.create', name);
    });
    updated();
  }

  // ------------------------------------------------------------------ licensing

  static const _embeddedIssuerKey = String.fromEnvironment('CLINIT_LICENSE_PUBKEY');
  static const _productionIssuerRequired = bool.fromEnvironment(
    'CLINIT_REQUIRE_PRODUCTION_ISSUER', defaultValue: kReleaseMode,
  );

  String? get licensePublicKey {
    if (_productionIssuerRequired) {
      return _embeddedIssuerKey.isEmpty ? null : _embeddedIssuerKey;
    }
    final local = getSetting('license_public_key');
    if (local != null && local.isNotEmpty) return local;
    return _embeddedIssuerKey.isEmpty ? null : _embeddedIssuerKey;
  }

  void setLicensePublicKey(String base64Key) {
    require('licensing', 'edit');
    if (_productionIssuerRequired && _embeddedIssuerKey.isEmpty) {
      throw StateError('إصدار الإنتاج يفتقد مفتاح جهة إصدار موثوقاً مضمنًا');
    }
    if (_productionIssuerRequired && base64Key != _embeddedIssuerKey) {
      throw StateError('مفتاح جهة الإصدار في الإنتاج يثبت أثناء البناء فقط؛ استخدم تدويراً موقعاً');
    }
    if (base64Decode(base64Key).length != 32) throw ArgumentError('مفتاح إصدار غير صالح');
    final currentKey = licensePublicKey;
    if (currentKey != null && currentKey.isNotEmpty && currentKey != base64Key) {
      throw StateError('لا يمكن استبدال المفتاح العام المثبت عشوائياً؛ يتطلب تفويضاً موثقاً عبر rolloverLicensePublicKey');
    }
    setSetting('license_public_key', base64Key);
    audit('license.key_install', clinicId);
    updated();
  }

  /// Cryptographic key rollover authorized by the previous issuer key.
  Future<void> rolloverLicensePublicKey({
    required String newPublicKeyBase64,
    required String rolloverProofSignatureBase64,
  }) async {
    require('licensing', 'edit');
    if (_productionIssuerRequired) {
      throw StateError('تدوير مفتاح جهة الإصدار في الإنتاج يتطلب سلسلة تحقق من جذر البناء؛ لم يُفعّل بعد');
    }
    if (base64Decode(newPublicKeyBase64).length != 32) throw ArgumentError('مفتاح إصدار جديد غير صالح');
    final currentKey = licensePublicKey;
    if (currentKey == null) {
      if (_productionIssuerRequired) {
        throw StateError('لا يمكن تدوير مفتاح جهة إصدار مفقود في بناء الإنتاج');
      }
      setLicensePublicKey(newPublicKeyBase64);
      return;
    }
    final message = utf8.encode('CLINIT-KEY-ROLLOVER:$currentKey->$newPublicKeyBase64');
    final valid = await DeviceIdentity.verify(
      publicKeyBase64: currentKey,
      bytes: message,
      signatureBase64: rolloverProofSignatureBase64,
    );
    if (!valid) {
      throw StateError('إثبات استبدال المفتاح العام (Key Rollover) غير صالح أو غير موقع بالمفتاح المعتمد');
    }
    setSetting('license_public_key', newPublicKeyBase64);
    audit('license.key_rollover', clinicId, details: '$currentKey->$newPublicKeyBase64');
    updated();
  }

  Map<String, Object?>? get activeLicenseRow {
    final rows = database.query('SELECT * FROM license_certificates WHERE active=1 ORDER BY revision DESC LIMIT 1');
    return rows.isEmpty ? null : rows.first;
  }

  Future<bool> verifyInstalledLicense() async {
    _verifiedLicenseId = '';
    _verifiedLicensePayload = '';
    _verifiedLicenseSignature = '';
    _verifiedLicenseIssuerKey = '';
    final row = activeLicenseRow;
    final key = licensePublicKey;
    if (row == null || key == null) return false;
    try {
      final payload = row['payload'] as String;
      final signature = row['signature'] as String;
      final claims = LicenseClaims.fromJson(jsonDecode(payload) as Map<String, dynamic>);
      if (claims.clinicId != clinicId || row['clinic_id'] != clinicId ||
          payload != claims.canonicalPayload()) {
        return false;
      }
      final valid = await DeviceIdentity.verify(
        publicKeyBase64: key,
        bytes: utf8.encode(payload),
        signatureBase64: signature,
      );
      if (!valid) return false;
      _verifiedLicenseId = row['id'] as String;
      _verifiedLicensePayload = payload;
      _verifiedLicenseSignature = signature;
      _verifiedLicenseIssuerKey = key;
      return true;
    } catch (_) {
      return false;
    }
  }

  bool get isCommercialLicensed => licenseEvaluation?.isValid ?? false;

  LicenseEvaluation? get licenseEvaluation {
    final row = activeLicenseRow;
    if (row == null) return null;
    final pubKey = licensePublicKey;
    if (pubKey == null) {
      return LicenseEvaluation(
        claims: null,
        problems: const [LicenseProblem.missingIssuerKey],
        warnings: const ['لم يتم تثبيت مفتاح التحقق من جهة الإصدار'],
        blocksNewUsers: false,
        blocksNewDevices: false,
        blocksNewDoctors: false,
      );
    }
    try {
      final claims = LicenseClaims.fromJson(jsonDecode(row['payload'] as String) as Map<String, dynamic>);
      final activeUsers = database.query('SELECT COUNT(*) AS c FROM users WHERE active=1').first['c'] as int;
      final activeDevices = database.query("SELECT COUNT(*) AS c FROM devices WHERE status='active'").first['c'] as int;
      final doctors = database.query("SELECT COUNT(*) AS c FROM users WHERE active=1 AND role IN ('owner','doctor')").first['c'] as int;
      final installed = (database.query('SELECT COALESCE(MAX(revision),0) AS r FROM license_certificates').first['r'] as int);
      final signatureValid = row['signature_valid'] == 1 &&
          _verifiedLicenseId == row['id'] &&
          _verifiedLicensePayload == row['payload'] &&
          _verifiedLicenseSignature == row['signature'] &&
          _verifiedLicenseIssuerKey == pubKey;
      return LicenseRules.evaluate(
        claims: claims,
        signatureValid: signatureValid,
        clinicId: clinicId,
        installedRevision: installed == claims.revision ? 0 : installed,
        activeUsers: activeUsers,
        registeredDevices: activeDevices,
        activeDoctors: doctors,
      );
    } catch (_) {
      return const LicenseEvaluation(
        claims: null,
        problems: [LicenseProblem.malformed],
        warnings: [],
        blocksNewUsers: false,
        blocksNewDevices: false,
        blocksNewDoctors: false,
      );
    }
  }

  /// Imports a signed certificate produced by the offline issuer tool.
  Future<LicenseEvaluation> importLicense(String document) async {
    require('licensing', 'edit');
    final pubKey = licensePublicKey;
    if (pubKey == null) throw StateError('ثبّت مفتاح جهة الإصدار أولاً (ملف عام فقط، لا مفاتيح خاصة)');
    final parsed = jsonDecode(document);
    if (parsed is! Map<String, dynamic>) throw const FormatException('مستند ترخيص غير صالح');
    final payload = parsed['payload'];
    final signature = parsed['signature']?.toString() ?? '';
    if (payload == null || signature.isEmpty) throw const FormatException('الترخيص يفتقد payload أو signature');
    final payloadText = payload is String ? payload : canonicalJson(payload);
    final claims = LicenseClaims.fromJson(jsonDecode(payloadText) as Map<String, dynamic>);
    final valid = await DeviceIdentity.verify(
      publicKeyBase64: pubKey,
      bytes: utf8.encode(claims.canonicalPayload()),
      signatureBase64: signature,
    );
    if (!valid) throw StateError('توقيع الترخيص غير صالح؛ لن يتم تفعيله');
    if (claims.clinicId != clinicId) throw StateError('هذا الترخيص صادر لعيادة أخرى');
    final current = activeLicenseRow;
    if (current != null && claims.revision < (current['revision'] as int)) {
      throw StateError('إصدار الترخيص أقدم من المثبت؛ يرفض لمنع التراجع');
    }
    final activeUsers = database.query('SELECT COUNT(*) AS c FROM users WHERE active=1').first['c'] as int;
    final activeDevices = database.query("SELECT COUNT(*) AS c FROM devices WHERE status='active'").first['c'] as int;
    final doctors = database.query("SELECT COUNT(*) AS c FROM users WHERE active=1 AND role IN ('owner','doctor')").first['c'] as int;
    final evaluation = LicenseRules.evaluate(
      claims: claims,
      signatureValid: true,
      clinicId: clinicId,
      installedRevision: current == null ? 0 : current['revision'] as int,
      activeUsers: activeUsers,
      registeredDevices: activeDevices,
      activeDoctors: doctors,
    );
    database.transaction(() {
      database.execute('UPDATE license_certificates SET active=0');
      database.execute(
        'INSERT INTO license_certificates(id,license_id,clinic_id,payload,signature,issuer_key_id,revision,issued_at,active,signature_valid) VALUES(?,?,?,?,?,?,?,?,1,1)',
        [newId, claims.licenseId, claims.clinicId, claims.canonicalPayload(), signature, claims.issuerKeyId, claims.revision, now],
      );
      database.execute(
        'INSERT INTO license_audit(id,action,detail,created_at) VALUES(?,?,?,?)',
        [newId, 'install', 'revision=${claims.revision} plan=${claims.plan}', now],
      );
      audit('license.install', claims.licenseId, details: 'revision=${claims.revision}');
    });
    await verifyInstalledLicense();
    updated();
    return evaluation;
  }

  List<Map<String, Object?>> get licenseHistory =>
      database.query('SELECT * FROM license_audit ORDER BY created_at DESC LIMIT 100');

  bool moduleEnabled(String module) {
    final e = licenseEvaluation;
    if (e != null) {
      if (!e.isValid) return false; // Fails safe on invalid/forged/unverified certificate
      return e.claims!.allowsModule(module);
    }
    // FREE_25 evaluation tier: core clinical modules and clinic initial specialty
    const freeModules = {'core', 'patients', 'appointments', 'clinical', 'finance', 'settings'};
    final currentSpecialty = getSetting('specialty') ?? 'dental';
    if (freeModules.contains(module) || module == currentSpecialty) return true;
    return false;
  }

  // ------------------------------------------------------------------ backup ledger

  void recordBackupRun({
    required String trigger,
    required String fileRef,
    required String status,
    required int sizeBytes,
    String? error,
    bool verified = false,
  }) {
    database.execute(
      'INSERT INTO backup_runs(id,trigger,file_ref,format_version,status,size_bytes,verified_at,created_at,error) VALUES(?,?,?,?,?,?,?,?,?)',
      [newId, trigger, fileRef, 2, status, sizeBytes, verified ? now : null, now, error ?? ''],
    );
    updated();
  }

  List<BackupRun> get backupRuns {
    require('backup', 'view');
    return database.query('SELECT * FROM backup_runs ORDER BY created_at DESC LIMIT 100').map(BackupRun.fromRow).toList();
  }
}
