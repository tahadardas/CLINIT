part of 'clinic_store.dart';

/// One billable line. All amounts are integer minor units (REQ-FIN-006).
class InvoiceLineInput {
  const InvoiceLineInput({
    required this.description,
    required this.quantity,
    required this.unitMinor,
    this.discountMinor = 0,
    this.taxBp = 0,
    this.serviceId = '',
  });

  final String description;
  final int quantity;
  final int unitMinor;
  final int discountMinor;
  final int taxBp;
  final String serviceId;
}

/// Billing, collections, refunds, expenses, cash shifts and financial reports.
extension ClinicStoreFinance on ClinicStore {
  // ------------------------------------------------------------------ service catalog

  List<ServiceItem> serviceCatalog({String search = '', bool includeInactive = false}) {
    require('billing', 'view');
    final rows = database.query(
      'SELECT * FROM service_catalog ${includeInactive ? '' : 'WHERE active=1'} ORDER BY code',
    );
    var list = rows.map(ServiceItem.fromRow).toList();
    if (search.trim().isNotEmpty) {
      list = list.where((s) => ArabicSearch.matches(search, [s.name, s.code])).toList();
    }
    return list;
  }

  ServiceItem? serviceById(String id) {
    final rows = database.query('SELECT * FROM service_catalog WHERE id=?', [id]);
    return rows.isEmpty ? null : ServiceItem.fromRow(rows.first);
  }

  ServiceItem addService({
    required String code,
    required String name,
    String specialty = 'dental',
    required int priceMinor,
  }) {
    require('billing', 'edit');
    if (code.trim().isEmpty || name.trim().length < 2) throw ArgumentError('رمز الخدمة واسمها مطلوبان');
    if (priceMinor < 0) throw ArgumentError('السعر لا يمكن أن يكون سالباً');
    final id = newId;
    database.transaction(() {
      database.execute(
        'INSERT INTO service_catalog(id,code,name,specialty,default_price_minor,active) VALUES(?,?,?,?,?,1)',
        [id, code.trim().toUpperCase(), name.trim(), specialty, priceMinor],
      );
      database.execute(
        'INSERT INTO service_price_history(id,service_id,old_price_minor,new_price_minor,currency,changed_by,changed_at,reason) VALUES(?,?,?,?,?,?,?,?)',
        [newId, id, 0, priceMinor, currency, currentUserId, now, 'إنشاء الخدمة'],
      );
      audit('service.create', id, details: 'code=$code price=$priceMinor');
      enqueueOperation(entity: 'service', entityId: id, action: 'insert', payload: {
        'id': id, 'code': code.trim().toUpperCase(), 'name': name.trim(),
        'specialty': specialty, 'default_price_minor': priceMinor, 'active': 1,
      });
    });
    updated();
    return serviceById(id)!;
  }

  ServiceItem addServiceItem({
    required String code,
    required String name,
    String specialty = 'dental',
    required int defaultPriceMinor,
  }) =>
      addService(code: code, name: name, specialty: specialty, priceMinor: defaultPriceMinor);

  void setServicePrice({required String serviceId, required int newPriceMinor, String reason = ''}) =>
      changeServicePrice(serviceId, newPriceMinor, reason: reason);

  void changeServicePrice(String id, int newPriceMinor, {String reason = ''}) {
    require('billing', 'edit');
    if (newPriceMinor < 0) throw ArgumentError('السعر لا يمكن أن يكون سالباً');
    final rows = database.query('SELECT default_price_minor FROM service_catalog WHERE id=?', [id]);
    if (rows.isEmpty) throw StateError('الخدمة غير موجودة');
    final old = rows.first['default_price_minor'] as int;
    if (old == newPriceMinor) return;
    database.transaction(() {
      database.execute('UPDATE service_catalog SET default_price_minor=? WHERE id=?', [newPriceMinor, id]);
      database.execute(
        'INSERT INTO service_price_history(id,service_id,old_price_minor,new_price_minor,currency,changed_by,changed_at,reason) VALUES(?,?,?,?,?,?,?,?)',
        [newId, id, old, newPriceMinor, currency, currentUserId, now, reason],
      );
      audit('service.price', id, details: '$old -> $newPriceMinor');
      enqueueOperation(entity: 'service', entityId: id, action: 'update', payload: {
        'id': id, 'default_price_minor': newPriceMinor,
      });
    });
    updated();
  }

  void setServiceActive(String id, bool active) {
    require('billing', 'edit');
    database.transaction(() {
      database.execute('UPDATE service_catalog SET active=? WHERE id=?', [active ? 1 : 0, id]);
      audit(active ? 'service.activate' : 'service.deactivate', id);
      enqueueOperation(entity: 'service', entityId: id, action: 'update', payload: {'id': id, 'active': active ? 1 : 0});
    });
    updated();
  }

  List<Map<String, Object?>> priceHistory(String serviceId) {
    require('billing', 'view');
    return database.query(
      'SELECT h.*,u.name AS user_name FROM service_price_history h LEFT JOIN users u ON u.id=h.changed_by '
      'WHERE h.service_id=? ORDER BY h.changed_at DESC',
      [serviceId],
    );
  }

  // ------------------------------------------------------------------ invoices

  List<Invoice> invoices({
    String search = '',
    String patientId = '',
    String status = '',
    DateTime? from,
    DateTime? to,
    int limit = 500,
  }) {
    require('billing', 'view');
    final where = <String>[];
    final params = <Object?>[];
    if (patientId.isNotEmpty) {
      where.add('i.patient_id=?');
      params.add(patientId);
    }
    if (status.isNotEmpty) {
      where.add('i.status=?');
      params.add(status);
    }
    if (from != null) {
      where.add('i.issued_at>=?');
      params.add(_dayStartUtc(from));
    }
    if (to != null) {
      where.add('i.issued_at<=?');
      params.add(_dayEndUtc(to));
    }
    final rows = database.query(
      'SELECT i.*,p.name AS patient_name FROM invoices i LEFT JOIN patients p ON p.id=i.patient_id '
      '${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}'} ORDER BY i.issued_at DESC LIMIT ?',
      [...params, limit],
    );
    var list = rows.map(Invoice.fromRow).toList();
    if (search.trim().isNotEmpty) {
      list = list.where((v) => ArabicSearch.matches(search, [v.no, v.patientName, v.notes])).toList();
    }
    return list;
  }

  Invoice? invoiceById(String id) {
    require('billing', 'view');
    final rows = database.query(
      'SELECT i.*,p.name AS patient_name FROM invoices i LEFT JOIN patients p ON p.id=i.patient_id WHERE i.id=?',
      [id],
    );
    return rows.isEmpty ? null : Invoice.fromRow(rows.first);
  }

  List<InvoiceLine> invoiceLines(String invoiceId) {
    require('billing', 'view');
    return database.query('SELECT * FROM invoice_lines WHERE invoice_id=? ORDER BY rowid', [invoiceId])
        .map(InvoiceLine.fromRow)
        .toList();
  }

  List<Map<String, Object?>> discountApprovals(String invoiceId) {
    require('billing', 'view');
    return database.query(
      'SELECT d.*,r.name AS requester_name,a.name AS approver_name FROM discount_approvals d '
      'LEFT JOIN users r ON r.id=d.requested_by LEFT JOIN users a ON a.id=d.approved_by '
      'WHERE d.invoice_id=? ORDER BY d.created_at',
      [invoiceId],
    );
  }

  /// Creates a multi-line invoice. An invoice-level discount is spread across lines
  /// proportionally (remainder to the last line) so stored lines reproduce the totals exactly.
  Invoice createInvoice({
    required String patientId,
    required List<InvoiceLineInput> lines,
    int discountBp = 0,
    String discountReason = '',
    String approvedBy = '',
    String notes = '',
    String encounterId = '',
    String doctorId = '',
  }) {
    require('billing', 'create');
    if (lines.isEmpty) throw ArgumentError('الفاتورة تحتاج بنداً واحداً على الأقل');
    if (lines.length > 200) throw ArgumentError('عدد البنود يتجاوز الحد المسموح');
    if (discountBp < 0 || discountBp > 10000) throw ArgumentError('نسبة الخصم غير صالحة');
    final patient = database.query('SELECT id FROM patients WHERE id=?', [patientId]);
    if (patient.isEmpty) throw StateError('المريض غير موجود');
    for (final l in lines) {
      if (l.description.trim().isEmpty) throw ArgumentError('وصف البند مطلوب');
      MoneyRules.lineTotal(unitMinor: l.unitMinor, quantity: l.quantity, discountMinor: l.discountMinor);
      if (l.taxBp < 0 || l.taxBp > 10000) throw ArgumentError('نسبة الضريبة غير صالحة');
    }

    final gross = lines.fold<int>(0, (s, l) => s + l.unitMinor * l.quantity);
    final lineDiscounts = lines.fold<int>(0, (s, l) => s + l.discountMinor);
    final base = gross - lineDiscounts;
    final invoiceDiscount = base <= 0 ? 0 : MoneyRules.discount(base, discountBp);
    final totalDiscount = lineDiscounts + invoiceDiscount;

    var approver = '';
    if (totalDiscount > 0) {
      approver = approvedBy.isEmpty ? currentUserId : approvedBy;
      if (!can('billing', 'edit', userId: approver)) {
        throw StateError('الخصم يتطلب موافقة مستخدم يملك صلاحية تعديل الفواتير');
      }
      if (discountReason.trim().length < 3) throw ArgumentError('سبب الخصم مطلوب');
    }

    // Distribute the invoice discount with integer math; the last line absorbs the remainder.
    final effective = <int>[];
    var remaining = invoiceDiscount;
    for (var i = 0; i < lines.length; i++) {
      final net = lines[i].unitMinor * lines[i].quantity - lines[i].discountMinor;
      final share = i == lines.length - 1 ? remaining : (base <= 0 ? 0 : (invoiceDiscount * net) ~/ base);
      effective.add(lines[i].discountMinor + share);
      remaining -= share;
    }

    var subtotal = 0, discountSum = 0, taxSum = 0;
    final lineTotals = <int>[];
    for (var i = 0; i < lines.length; i++) {
      final l = lines[i];
      final lineTotal = MoneyRules.lineTotal(unitMinor: l.unitMinor, quantity: l.quantity, discountMinor: effective[i]);
      lineTotals.add(lineTotal);
      subtotal += l.unitMinor * l.quantity;
      discountSum += effective[i];
      taxSum += MoneyRules.tax(lineTotal, l.taxBp);
    }
    final total = subtotal - discountSum + taxSum;
    if (total < 0) throw StateError('إجمالي الفاتورة سالب؛ راجع الخصومات');

    final id = newId;
    final commit = initialCommitState();
    database.transaction(() {
      final serial = nextDocumentSerial('invoices', 'no', 'INV');
      final no = documentNumber('INV', serial);
      database.execute(
        'INSERT INTO invoices(id,no,patient_id,issued_at,subtotal_minor,discount_minor,tax_minor,total_minor,paid_minor,status,notes,created_by,version,commit_state,encounter_id,doctor_id) '
        "VALUES(?,?,?,?,?,?,?,?,0,'unpaid',?,?,1,?,?,?)",
        [id, no, patientId, now, subtotal, discountSum, taxSum, total, notes, currentUserId, commit, encounterId, doctorId],
      );
      for (var i = 0; i < lines.length; i++) {
        final l = lines[i];
        database.execute(
          'INSERT INTO invoice_lines(id,invoice_id,description,qty,unit_minor,discount_minor,service_id,tax_bp,line_total_minor) VALUES(?,?,?,?,?,?,?,?,?)',
          [newId, id, l.description.trim(), l.quantity, l.unitMinor, effective[i], l.serviceId, l.taxBp, lineTotals[i]],
        );
      }
      if (totalDiscount > 0) {
        database.execute(
          'INSERT INTO discount_approvals(id,invoice_id,requested_minor,approved_minor,reason,requested_by,approved_by,created_at) VALUES(?,?,?,?,?,?,?,?)',
          [newId, id, totalDiscount, totalDiscount, discountReason.trim(), currentUserId, approver, now],
        );
      }
      audit('invoice.create', id, details: 'no=$no total=$total discount=$discountSum commit=$commit');
      enqueueOperation(entity: 'invoice', entityId: id, action: 'insert', baseVersion: 1, payload: invoicePayload(id));
    });
    updated();
    return invoiceById(id)!;
  }

  Map<String, Object?> invoicePayload(String id) {
    final row = database.query('SELECT * FROM invoices WHERE id=?', [id]).first;
    return {
      ...row,
      'lines': database.query('SELECT * FROM invoice_lines WHERE invoice_id=? ORDER BY rowid', [id]),
    };
  }

  /// Cancels an invoice without deleting its rows or its payment history.
  void voidInvoice(String id, String reason) {
    require('billing', 'edit');
    if (reason.trim().length < 3) throw ArgumentError('سبب الإلغاء مطلوب');
    final rows = database.query('SELECT status,total_minor,paid_minor FROM invoices WHERE id=?', [id]);
    if (rows.isEmpty) throw StateError('الفاتورة غير موجودة');
    if (rows.first['status'] == 'void') throw StateError('الفاتورة ملغاة مسبقاً');
    if ((rows.first['paid_minor'] as int) > 0) {
      throw StateError('لا يمكن إلغاء فاتورة عليها دفعات؛ ألغِ الدفعات أو أصدر رداً أولاً');
    }
    database.transaction(() {
      database.execute("UPDATE invoices SET status='void',notes=?,version=version+1 WHERE id=?", [reason.trim(), id]);
      audit('invoice.void', id, details: reason.trim());
      enqueueOperation(entity: 'invoice', entityId: id, action: 'update', payload: {'id': id, 'status': 'void'});
    });
    updated();
  }

  // ------------------------------------------------------------------ payments

  List<Payment> payments({
    String invoiceId = '',
    String patientId = '',
    DateTime? from,
    DateTime? to,
    bool includeVoid = false,
    int limit = 500,
  }) {
    require('billing', 'view');
    final where = <String>[];
    final params = <Object?>[];
    if (!includeVoid) where.add('p.voided_at IS NULL');
    if (invoiceId.isNotEmpty) {
      where.add('p.invoice_id=?');
      params.add(invoiceId);
    }
    if (patientId.isNotEmpty) {
      where.add('p.patient_id=?');
      params.add(patientId);
    }
    if (from != null) {
      where.add('p.created_at>=?');
      params.add(_dayStartUtc(from));
    }
    if (to != null) {
      where.add('p.created_at<=?');
      params.add(_dayEndUtc(to));
    }
    return database.query(
      'SELECT p.*,i.no AS invoice_no,pa.name AS patient_name,u.name AS user_name FROM payments p '
      'LEFT JOIN invoices i ON i.id=p.invoice_id LEFT JOIN patients pa ON pa.id=p.patient_id '
      'LEFT JOIN users u ON u.id=p.user_id '
      '${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}'} ORDER BY p.created_at DESC LIMIT ?',
      [...params, limit],
    ).map(Payment.fromRow).toList();
  }

  /// Idempotent collection: replaying the same key returns the original receipt (REQ-FIN-003).
  Payment collectPayment({
    required String invoiceId,
    required int amountMinor,
    required String method,
    required String idempotencyKey,
    String shiftId = '',
  }) {
    require('billing', 'collect');
    if (idempotencyKey.trim().isEmpty) throw ArgumentError('مفتاح منع التكرار مطلوب');
    if (!const ['cash', 'card', 'bank', 'insurance'].contains(method)) throw ArgumentError('طريقة الدفع غير صالحة');
    if (amountMinor <= 0) throw ArgumentError('مبلغ الدفع يجب أن يكون موجباً');

    final existing = database.query(
      'SELECT p.*,i.no AS invoice_no,pa.name AS patient_name,u.name AS user_name FROM payments p '
      'LEFT JOIN invoices i ON i.id=p.invoice_id LEFT JOIN patients pa ON pa.id=p.patient_id '
      'LEFT JOIN users u ON u.id=p.user_id WHERE p.idempotency_key=?',
      [idempotencyKey],
    );
    if (existing.isNotEmpty) {
      final prior = Payment.fromRow(existing.first);
      if (prior.invoiceId != invoiceId || prior.amountMinor != amountMinor) {
        throw StateError('مفتاح منع التكرار مستخدم لعملية مختلفة');
      }
      return prior;
    }

    final rows = database.query('SELECT * FROM invoices WHERE id=?', [invoiceId]);
    if (rows.isEmpty) throw StateError('الفاتورة غير موجودة');
    final invoice = Invoice.fromRow({...rows.first, 'patient_name': ''});
    if (invoice.isVoid) throw StateError('لا يمكن تحصيل مبلغ على فاتورة ملغاة');
    if (amountMinor > invoice.remainingMinor) {
      throw StateError('المبلغ يتجاوز الرصيد المتبقي (${MoneyRules.format(invoice.remainingMinor)})');
    }
    if (shiftId.isNotEmpty) {
      final shift = database.query("SELECT id FROM cash_shifts WHERE id=? AND status='open'", [shiftId]);
      if (shift.isEmpty) throw StateError('جلسة الصندوق غير مفتوحة');
    }

    final id = newId;
    final commit = initialCommitState();
    database.transaction(() {
      final serial = nextDocumentSerial('payments', 'receipt_no', 'RCP');
      final receipt = documentNumber('RCP', serial);
      database.execute(
        'INSERT INTO payments(id,invoice_id,amount_minor,method,receipt_no,idempotency_key,user_id,created_at,patient_id,status,commit_state,shift_id) '
        "VALUES(?,?,?,?,?,?,?,?,?,'posted',?,?)",
        [id, invoiceId, amountMinor, method, receipt, idempotencyKey, currentUserId, now, invoice.patientId, commit, shiftId],
      );
      _recomputeInvoiceBalance(invoiceId);
      audit('payment.collect', id, details: 'invoice=$invoiceId amount=$amountMinor method=$method receipt=$receipt commit=$commit');
      enqueueOperation(entity: 'payment', entityId: id, action: 'insert', baseVersion: 1, payload: {
        ...database.query('SELECT * FROM payments WHERE id=?', [id]).first,
      });
    });
    updated();
    return payments(invoiceId: invoiceId, includeVoid: true).firstWhere((p) => p.id == id);
  }

  void voidPayment(String id, String reason) {
    require('billing', 'edit');
    if (reason.trim().length < 3) throw ArgumentError('سبب إلغاء الدفعة مطلوب');
    final rows = database.query('SELECT invoice_id,voided_at FROM payments WHERE id=?', [id]);
    if (rows.isEmpty) throw StateError('الدفعة غير موجودة');
    if (rows.first['voided_at'] != null) throw StateError('الدفعة ملغاة مسبقاً');
    final invoiceId = rows.first['invoice_id'] as String;
    final refunded = (database.query('SELECT COALESCE(SUM(amount_minor),0) AS s FROM refunds WHERE payment_id=?', [id]).first['s'] as int);
    if (refunded > 0) throw StateError('لا يمكن إلغاء دفعة عليها رد؛ ألغِ الرد أولاً');
    database.transaction(() {
      database.execute("UPDATE payments SET voided_at=?,void_reason=?,status='void' WHERE id=?", [now, reason.trim(), id]);
      _recomputeInvoiceBalance(invoiceId);
      audit('payment.void', id, details: reason.trim());
      enqueueOperation(entity: 'payment', entityId: id, action: 'update', payload: {
        'id': id, 'voided_at': now, 'void_reason': reason.trim(), 'status': 'void',
      });
    });
    updated();
  }

  void _recomputeInvoiceBalance(String invoiceId) {
    final collected = (database.query(
      "SELECT COALESCE(SUM(amount_minor),0) AS s FROM payments WHERE invoice_id=? AND voided_at IS NULL AND commit_state='committed'",
      [invoiceId],
    ).first['s'] as int);
    final refunded = (database.query(
      "SELECT COALESCE(SUM(amount_minor),0) AS s FROM refunds WHERE invoice_id=? AND commit_state='committed'",
      [invoiceId],
    ).first['s'] as int);
    final paid = (collected - refunded).clamp(0, 1 << 62).toInt();
    final inv = database.query('SELECT total_minor,paid_minor,status FROM invoices WHERE id=?', [invoiceId]).first;
    if (inv['status'] == 'void') return;
    final total = inv['total_minor'] as int;
    final status = paid <= 0 ? 'unpaid' : (paid >= total ? 'paid' : 'partially_paid');
    if (inv['paid_minor'] != paid || inv['status'] != status) {
      database.execute(
        'UPDATE invoices SET paid_minor=?,status=?,version=version+1 WHERE id=?',
        [paid, status, invoiceId],
      );
    }
  }

  // ------------------------------------------------------------------ refunds

  List<Refund> refundsFor(String invoiceId) {
    require('billing', 'view');
    return database.query(
      'SELECT r.*,i.no AS invoice_no,u.name AS approver_name FROM refunds r '
      'LEFT JOIN invoices i ON i.id=r.invoice_id LEFT JOIN users u ON u.id=r.approved_by '
      'WHERE r.invoice_id=? ORDER BY r.created_at DESC',
      [invoiceId],
    ).map(Refund.fromRow).toList();
  }

  Refund issueRefund({
    required String invoiceId,
    required int amountMinor,
    required String reason,
    required String idempotencyKey,
    String paymentId = '',
  }) {
    require('billing', 'edit');
    if (amountMinor <= 0) throw ArgumentError('مبلغ الرد يجب أن يكون موجباً');
    if (reason.trim().length < 3) throw ArgumentError('سبب الرد مطلوب');
    if (idempotencyKey.trim().isEmpty) throw ArgumentError('مفتاح منع التكرار مطلوب');
    final prior = database.query('SELECT id FROM refunds WHERE idempotency_key=?', [idempotencyKey]);
    if (prior.isNotEmpty) {
      return refundsFor(invoiceId).firstWhere((r) => r.id == prior.first['id']);
    }
    final rows = database.query('SELECT * FROM invoices WHERE id=?', [invoiceId]);
    if (rows.isEmpty) throw StateError('الفاتورة غير موجودة');
    final invoice = Invoice.fromRow({...rows.first, 'patient_name': ''});
    if (amountMinor > invoice.paidMinor) {
      throw StateError('مبلغ الرد يتجاوز صافي المحصل (${MoneyRules.format(invoice.paidMinor)})');
    }
    if (paymentId.isNotEmpty) {
      final p = database.query("SELECT invoice_id FROM payments WHERE id=? AND voided_at IS NULL AND commit_state='committed'", [paymentId]);
      if (p.isEmpty || p.first['invoice_id'] != invoiceId) throw StateError('الدفعة المرتبطة بالرد غير صالحة');
    }
    final id = newId;
    final commit = initialCommitState();
    database.transaction(() {
      database.execute(
        'INSERT INTO refunds(id,invoice_id,payment_id,amount_minor,reason,approved_by,created_at,idempotency_key,commit_state) VALUES(?,?,?,?,?,?,?,?,?)',
        [id, invoiceId, paymentId, amountMinor, reason.trim(), currentUserId, now, idempotencyKey, commit],
      );
      _recomputeInvoiceBalance(invoiceId);
      audit('payment.refund', id, details: 'invoice=$invoiceId amount=$amountMinor commit=$commit');
      enqueueOperation(entity: 'refund', entityId: id, action: 'insert', baseVersion: 1, payload: {
        ...database.query('SELECT * FROM refunds WHERE id=?', [id]).first,
      });
    });
    updated();
    return refundsFor(invoiceId).firstWhere((r) => r.id == id);
  }

  // ------------------------------------------------------------------ expenses

  List<Expense> expenses({DateTime? from, DateTime? to, String category = '', String search = '', int limit = 500, bool includeVoided = false}) {
    require('profits', 'view');
    final where = <String>[if (!includeVoided) 'e.voided_at IS NULL'];
    final params = <Object?>[];
    if (category.isNotEmpty) {
      where.add('e.category=?');
      params.add(category);
    }
    if (from != null) {
      where.add('e.incurred_at>=?');
      params.add(_dayStartUtc(from));
    }
    if (to != null) {
      where.add('e.incurred_at<=?');
      params.add(_dayEndUtc(to));
    }
    if (search.trim().isNotEmpty) {
      where.add('(e.description LIKE ? OR e.vendor LIKE ? OR e.invoice_no LIKE ?)');
      final term = '%${search.trim()}%';
      params.addAll([term, term, term]);
    }
    return database.query(
      'SELECT e.*,u.name AS user_name FROM expenses e LEFT JOIN users u ON u.id=e.created_by '
      '${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')} '}ORDER BY e.incurred_at DESC LIMIT ?',
      [...params, limit],
    ).map(Expense.fromRow).toList();
  }

  Expense addExpense({
    required String category,
    required int amountMinor,
    String description = '',
    DateTime? incurredAt,
    String vendor = '',
    String invoiceNo = '',
    String attachmentId = '',
  }) {
    require('profits', 'edit');
    if (category.trim().isEmpty) throw ArgumentError('تصنيف المصروف مطلوب');
    if (amountMinor < 0) throw ArgumentError('المصروف لا يمكن أن يكون سالباً');
    final id = newId;
    final at = (incurredAt ?? DateTime.now()).toUtc().toIso8601String();
    database.transaction(() {
      database.execute(
        'INSERT INTO expenses(id,category,description,amount_minor,incurred_at,created_by,created_at,vendor,invoice_no,attachment_id) VALUES(?,?,?,?,?,?,?,?,?,?)',
        [id, category.trim(), description.trim(), amountMinor, at, currentUserId, now, vendor.trim(), invoiceNo.trim(), attachmentId.trim()],
      );
      audit('expense.create', id, details: 'category=${category.trim()} amount=$amountMinor vendor=${vendor.trim()}');
      enqueueOperation(entity: 'expense', entityId: id, action: 'insert', payload: {
        'id': id, 'category': category.trim(), 'description': description.trim(),
        'amount_minor': amountMinor, 'incurred_at': at, 'created_by': currentUserId,
        'created_at': now,
        'vendor': vendor.trim(), 'invoice_no': invoiceNo.trim(), 'attachment_id': attachmentId.trim(),
      });
    });
    updated();
    return expenses().firstWhere((e) => e.id == id);
  }

  void deleteExpense(String id, {required String reason}) {
    require('profits', 'edit');
    if (reason.trim().isEmpty) throw ArgumentError('سبب إلغاء المصروف مطلوب');
    final rows = database.query('SELECT voided_at FROM expenses WHERE id=?', [id]);
    if (rows.isEmpty || rows.single['voided_at'] != null) {
      throw StateError('المصروف مفقود أو ملغى مسبقاً');
    }
    database.transaction(() {
      database.execute('UPDATE expenses SET voided_at=?,void_reason=? WHERE id=?', [now, reason.trim(), id]);
      audit('expense.void', id, details: 'reason=${reason.trim()}');
      enqueueOperation(entity: 'expense', entityId: id, action: 'update', payload: {
        'id': id, 'voided_at': now, 'void_reason': reason.trim(),
      });
    });
    updated();
  }

  ({
    int collected,
    int refunded,
    int medicalPurchases,
    int hospitality,
    int labFees,
    int generalExpenses,
    int totalExpenses,
    int netProfit,
  }) clinicProfitBreakdown({DateTime? from, DateTime? to}) {
    final report = profitReport(from: from, to: to);
    final allExp = expenses(from: from, to: to, limit: 1000);
    final med = allExp.where((e) => e.category == 'medical_purchases').fold(0, (s, e) => s + e.amountMinor);
    final hosp = allExp.where((e) => e.category == 'hospitality').fold(0, (s, e) => s + e.amountMinor);
    final lab = allExp.where((e) => e.category == 'lab_fees').fold(0, (s, e) => s + e.amountMinor);
    final other = allExp.where((e) => e.category != 'medical_purchases' && e.category != 'hospitality' && e.category != 'lab_fees').fold(0, (s, e) => s + e.amountMinor);
    final totalSpent = med + hosp + lab + other;
    return (
      collected: report.collected,
      refunded: report.refunded,
      medicalPurchases: med,
      hospitality: hosp,
      labFees: lab,
      generalExpenses: other,
      totalExpenses: totalSpent,
      netProfit: report.collected - report.refunded - totalSpent,
    );
  }

  // ------------------------------------------------------------------ cash shifts

  CashShift? currentShift() {
    require('billing', 'view');
    final rows = database.query(
      "SELECT s.*,u.name AS opener_name FROM cash_shifts s LEFT JOIN users u ON u.id=s.opened_by "
      "WHERE s.status='open' ORDER BY s.opened_at DESC LIMIT 1",
    );
    return rows.isEmpty ? null : CashShift.fromRow(rows.first);
  }

  List<CashShift> cashShifts({int limit = 60}) {
    require('billing', 'view');
    return database.query(
      'SELECT s.*,u.name AS opener_name FROM cash_shifts s LEFT JOIN users u ON u.id=s.opened_by '
      'ORDER BY s.opened_at DESC LIMIT ?',
      [limit],
    ).map(CashShift.fromRow).toList();
  }

  CashShift openShift({int openingMinor = 0, String note = ''}) {
    require('billing', 'create');
    if (openingMinor < 0) throw ArgumentError('الرصيد الافتتاحي لا يمكن أن يكون سالباً');
    if (currentShift() != null) throw StateError('توجد جلسة صندوق مفتوحة؛ أغلقها أولاً');
    final id = newId;
    database.transaction(() {
      database.execute(
        "INSERT INTO cash_shifts(id,opened_by,opened_at,opening_minor,expected_minor,note,status) VALUES(?,?,?,?,?,?,'open')",
        [id, currentUserId, now, openingMinor, openingMinor, note],
      );
      audit('shift.open', id, details: 'opening=$openingMinor');
      enqueueOperation(
        entity: 'cash_shift',
        entityId: id,
        action: 'insert',
        baseVersion: 1,
        payload: {
          'id': id,
          'opened_by': currentUserId,
          'opened_at': now,
          'opening_minor': openingMinor,
          'expected_minor': openingMinor,
          'note': note,
          'status': 'open',
        },
      );
    });
    updated();
    return currentShift()!;
  }

  /// Expected cash = opening + cash collections - cash refunds inside the shift window.
  CashShift closeShift({required int countedMinor, String note = ''}) {
    require('billing', 'create');
    if (countedMinor < 0) throw ArgumentError('المبلغ المعدود لا يمكن أن يكون سالباً');
    final shift = currentShift();
    if (shift == null) throw StateError('لا توجد جلسة مفتوحة');
    final collected = (database.query(
      "SELECT COALESCE(SUM(amount_minor),0) AS s FROM payments WHERE shift_id=? AND method='cash' AND voided_at IS NULL AND commit_state='committed'",
      [shift.id],
    ).first['s'] as int);
    final expected = shift.openingMinor + collected;
    database.transaction(() {
      database.execute(
        "UPDATE cash_shifts SET closed_at=?,expected_minor=?,counted_minor=?,note=?,status='closed' WHERE id=?",
        [now, expected, countedMinor, note, shift.id],
      );
      audit('shift.close', shift.id, details: 'expected=$expected counted=$countedMinor variance=${countedMinor - expected}');
      enqueueOperation(
        entity: 'cash_shift',
        entityId: shift.id,
        action: 'update',
        payload: {
          'id': shift.id,
          'closed_at': now,
          'expected_minor': expected,
          'counted_minor': countedMinor,
          'note': note,
          'status': 'closed',
        },
      );
    });
    updated();
    return cashShifts().firstWhere((s) => s.id == shift.id);
  }

  // ------------------------------------------------------------------ reports

  DashboardStats dashboardStats() {
    require('dashboard', 'view');
    final today = DateTime.now();
    final start = _dayStartUtc(today);
    final end = _dayEndUtc(today);
    final finance = can('billing', 'view');
    final outstanding = finance
        ? (database.query("SELECT COALESCE(SUM(total_minor-paid_minor),0) AS s FROM invoices WHERE status!='void'").first['s'] as int)
        : 0;
    final collected = finance
        ? (database.query(
            "SELECT COALESCE(SUM(amount_minor),0) AS s FROM payments WHERE voided_at IS NULL AND commit_state='committed' AND created_at>=? AND created_at<=?",
            [start, end],
          ).first['s'] as int)
        : 0;
    return DashboardStats(
      patients: (database.query('SELECT COUNT(*) AS c FROM patients WHERE active=1').first['c'] as int),
      todayAppointments: (database.query(
        "SELECT COUNT(*) AS c FROM appointments WHERE start_at>=? AND start_at<=? AND status NOT IN ('cancelled','no_show')",
        [start, end],
      ).first['c'] as int),
      waiting: (database.query("SELECT COUNT(*) AS c FROM waiting_queue WHERE status='waiting'").first['c'] as int),
      outstandingMinor: outstanding,
      collectedTodayMinor: collected,
      pendingOps: pendingOperationCount,
      conflicts: (database.query("SELECT COUNT(*) AS c FROM sync_conflicts WHERE status='open'").first['c'] as int),
      dentalFindings: (database.query('SELECT COUNT(*) AS c FROM dental_findings').first['c'] as int),
    );
  }

  List<({String label, int value})> collectionSeries({int days = 14}) {
    require('billing', 'view');
    final from = DateTime.now().subtract(Duration(days: days));
    final rows = database.query(
      "SELECT amount_minor,created_at FROM payments WHERE voided_at IS NULL AND commit_state='committed' AND created_at>=?",
      [_dayStartUtc(from)],
    );
    final byDay = ReportRules.groupByDay(rows.map((r) => (
          at: DateTime.parse(r['created_at'] as String).toLocal(),
          amount: r['amount_minor'] as int,
        )));
    return ReportRules.lastDays(byDay, days: days);
  }

  /// REQ-FIN-005: one-day operational + financial summary.
  Map<String, Object?> dailyReport(DateTime day) {
    require('dashboard', 'view');
    final start = _dayStartUtc(day);
    final end = _dayEndUtc(day);
    final finance = can('billing', 'view');
    int scalar(String sql, List<Object?> params) => (database.query(sql, params).first.values.first as int);
    final issued = database.query(
      "SELECT total_minor,paid_minor,status FROM invoices WHERE issued_at>=? AND issued_at<=?",
      [start, end],
    );
    final collectedRows = database.query(
      "SELECT amount_minor,created_at FROM payments WHERE voided_at IS NULL AND commit_state='committed' AND created_at>=? AND created_at<=?",
      [start, end],
    );
    final refunded = scalar(
      "SELECT COALESCE(SUM(amount_minor),0) FROM refunds WHERE commit_state='committed' AND created_at>=? AND created_at<=?",
      [start, end],
    );
    final appts = database.query(
      'SELECT status,COUNT(*) AS c FROM appointments WHERE start_at>=? AND start_at<=? GROUP BY status',
      [start, end],
    );
    return {
      'day': DateFmt.date(day),
      'new_patients': scalar('SELECT COUNT(*) FROM patients WHERE created_at>=? AND created_at<=?', [start, end]),
      'appointments': {for (final r in appts) r['status'] as String: r['c'] as int},
      'invoices_issued': issued.where((r) => r['status'] != 'void').length,
      'billed_minor': finance ? issued.where((r) => r['status'] != 'void').fold<int>(0, (s, r) => s + (r['total_minor'] as int)) : 0,
      'collected_minor': finance ? collectedRows.fold<int>(0, (s, r) => s + (r['amount_minor'] as int)) : 0,
      'refunded_minor': finance ? refunded : 0,
      'outstanding_minor': finance
          ? scalar("SELECT COALESCE(SUM(total_minor-paid_minor),0) FROM invoices WHERE status!='void'", const [])
          : 0,
      'procedures_completed': scalar(
        "SELECT COUNT(*) FROM dental_procedures WHERE status='completed' AND completed_at>=? AND completed_at<=?",
        [start, end],
      ),
      'encounters_signed': scalar(
        'SELECT COUNT(*) FROM encounters WHERE is_signed=1 AND signed_at>=? AND signed_at<=?',
        [start, end],
      ),
    };
  }

  List<({String doctorId, String doctorName, int procedures, int productionMinor})> productionByDoctor({
    DateTime? from,
    DateTime? to,
  }) {
    require('profits', 'view');
    final where = <String>["d.status='completed'"];
    final params = <Object?>[];
    if (from != null) {
      where.add('d.completed_at>=?');
      params.add(_dayStartUtc(from));
    }
    if (to != null) {
      where.add('d.completed_at<=?');
      params.add(_dayEndUtc(to));
    }
    return database.query(
      'SELECT d.doctor_id,u.name AS doctor_name,COUNT(*) AS procedures,COALESCE(SUM(d.price_minor),0) AS production '
      'FROM dental_procedures d LEFT JOIN users u ON u.id=d.doctor_id '
      'WHERE ${where.join(' AND ')} GROUP BY d.doctor_id ORDER BY production DESC',
      params,
    ).map((r) => (
          doctorId: r['doctor_id'] as String,
          doctorName: (r['doctor_name'] as String?) ?? 'غير محدد',
          procedures: r['procedures'] as int,
          productionMinor: r['production'] as int,
        )).toList();
  }

  /// Cash-basis profitability estimate. Never exposed to roles without profits:view (REQ-FIN-004).
  ({int collected, int refunded, int expenses, int net, int billed, int outstanding}) profitReport({
    DateTime? from,
    DateTime? to,
  }) {
    require('profits', 'view');
    final params = <Object?>[];
    final where = <String>[];
    if (from != null) {
      where.add('created_at>=?');
      params.add(_dayStartUtc(from));
    }
    if (to != null) {
      where.add('created_at<=?');
      params.add(_dayEndUtc(to));
    }
    final clause = where.isEmpty
        ? "WHERE commit_state='committed'"
        : "WHERE ${where.join(' AND ')} AND commit_state='committed'";
    final collectedClause = where.isEmpty
        ? "WHERE voided_at IS NULL AND commit_state='committed'"
        : "WHERE ${where.join(' AND ')} AND voided_at IS NULL AND commit_state='committed'";
    final collected = (database.query('SELECT COALESCE(SUM(amount_minor),0) AS s FROM payments $collectedClause', params).first['s'] as int);
    final refunded = (database.query('SELECT COALESCE(SUM(amount_minor),0) AS s FROM refunds $clause', params).first['s'] as int);
    final expenseWhere = <String>['voided_at IS NULL'];
    final expenseParams = <Object?>[];
    if (from != null) {
      expenseWhere.add('incurred_at>=?');
      expenseParams.add(_dayStartUtc(from));
    }
    if (to != null) {
      expenseWhere.add('incurred_at<=?');
      expenseParams.add(_dayEndUtc(to));
    }
    final spent = (database.query(
      'SELECT COALESCE(SUM(amount_minor),0) AS s FROM expenses ${expenseWhere.isEmpty ? '' : 'WHERE ${expenseWhere.join(' AND ')}'}',
      expenseParams,
    ).first['s'] as int);
    final billed = (database.query(
      "SELECT COALESCE(SUM(total_minor),0) AS s FROM invoices WHERE status!='void'",
    ).first['s'] as int);
    final outstanding = (database.query(
      "SELECT COALESCE(SUM(total_minor-paid_minor),0) AS s FROM invoices WHERE status!='void'",
    ).first['s'] as int);
    final net = collected - refunded;
    return (
      collected: collected,
      refunded: refunded,
      expenses: spent,
      net: net,
      billed: billed,
      outstanding: outstanding,
    );
  }

  int patientBalanceMinor(String patientId) {
    require('billing', 'view');
    return (database.query(
      "SELECT COALESCE(SUM(total_minor-paid_minor),0) AS s FROM invoices WHERE patient_id=? AND status!='void'",
      [patientId],
    ).first['s'] as int);
  }

  String _dayStartUtc(DateTime day) =>
      DateTime(day.year, day.month, day.day).toUtc().toIso8601String();

  String _dayEndUtc(DateTime day) =>
      DateTime(day.year, day.month, day.day, 23, 59, 59, 999).toUtc().toIso8601String();
}
