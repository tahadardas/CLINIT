import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../domain/models.dart';
import '../domain/rules.dart';
import '../storage/clinic_store.dart';

/// Builds offline A4 documents from the stored clinical/financial snapshot.
/// No font or patient data is fetched from a network service.
class ClinicalPdf {
  ClinicalPdf._();

  static const _ink = PdfColor.fromInt(0xFF1E293B);
  static const _petrol = PdfColor.fromInt(0xFF164E63);
  static const _teal = PdfColor.fromInt(0xFF0F766E);
  static const _muted = PdfColor.fromInt(0xFF64748B);

  static Future<Uint8List> prescription({
    required ClinicStore store,
    required Map<String, Object?> prescription,
    required List<Map<String, Object?>> items,
    Patient? patient,
    String action = 'print',
  }) async {
    final id = '${prescription['id'] ?? ''}';
    _authorize(store, 'prescriptions', id, action);
    final issuedAt = DateTime.tryParse('${prescription['issued_at'] ?? ''}');
    final body = <pw.Widget>[
      if (id.isNotEmpty) _line('رقم الوصفة', id),
      _line('المريض', '${prescription['patient_name'] ?? patient?.name ?? ''}'),
      _line(
        'الطبيب',
        '${prescription['doctor_name'] ?? store.currentUser?.name ?? ''}',
      ),
      _line('تاريخ الإصدار', issuedAt == null ? '—' : DateFmt.date(issuedAt)),
      pw.SizedBox(height: 14),
      _heading('الأدوية والتعليمات'),
      if (items.isEmpty) _line('الأدوية', 'لا توجد أدوية مسجلة'),
      for (var index = 0; index < items.length; index++)
        _entry(
          '${index + 1}. ${items[index]['medication'] ?? ''} ${items[index]['strength'] ?? ''}',
          [
            for (final field in const [
              'dose',
              'route',
              'frequency',
              'duration',
              'instructions',
            ])
              if ('${items[index][field] ?? ''}'.trim().isNotEmpty)
                '${_medicationFieldLabels[field]}: ${items[index][field]}',
          ].join('  ·  '),
        ),
      if ('${prescription['notes'] ?? ''}'.trim().isNotEmpty)
        _entry('ملاحظات', '${prescription['notes']}'),
      pw.SizedBox(height: 24),
      _signature('توقيع وخاتم الطبيب'),
    ];
    return _build(
      store,
      resource: 'prescriptions',
      target: id,
      action: action,
      title: 'وصفة طبية',
      body: body,
    );
  }

  static const _medicationFieldLabels = <String, String>{
    'dose': 'الجرعة',
    'route': 'الطريق',
    'frequency': 'التكرار',
    'duration': 'المدة',
    'instructions': 'تعليمات',
  };

  static Future<Uint8List> invoiceReceipt({
    required ClinicStore store,
    required Invoice invoice,
    required List<InvoiceLine> lines,
    required List<Payment> payments,
    String action = 'print',
  }) async {
    _authorize(store, 'billing', invoice.id, action);
    final currency = store.currency;
    final body = <pw.Widget>[
      _line('رقم الفاتورة', invoice.no),
      _line('المريض', invoice.patientName),
      _line('تاريخ الإصدار', DateFmt.date(invoice.issuedAt)),
      _line(
        'الحالة',
        '${invoice.statusLabel}${invoice.isPendingCommit ? ' · قيد التسوية' : ''}',
      ),
      pw.SizedBox(height: 12),
      _heading('بنود الفاتورة'),
      for (final line in lines)
        _entry(
          line.description,
          '${line.quantity} × ${MoneyRules.format(line.unitMinor, currency: currency)}   =   ${MoneyRules.format(line.lineTotalMinor, currency: currency)}',
        ),
      pw.SizedBox(height: 8),
      _line(
        'المجموع قبل الخصم والضريبة',
        MoneyRules.format(invoice.subtotalMinor, currency: currency),
      ),
      if (invoice.discountMinor != 0)
        _line(
          'الخصم',
          MoneyRules.format(invoice.discountMinor, currency: currency),
        ),
      if (invoice.taxMinor != 0)
        _line(
          'الضريبة',
          MoneyRules.format(invoice.taxMinor, currency: currency),
        ),
      _line(
        'الإجمالي',
        MoneyRules.format(invoice.totalMinor, currency: currency),
      ),
      _line(
        'المدفوع',
        MoneyRules.format(invoice.paidMinor, currency: currency),
      ),
      _line(
        'المتبقي',
        MoneyRules.format(invoice.remainingMinor, currency: currency),
      ),
      if (invoice.notes.trim().isNotEmpty) _entry('ملاحظات', invoice.notes),
      pw.SizedBox(height: 14),
      _heading('سندات القبض'),
      if (payments.isEmpty) _line('الدفعات', 'لا توجد دفعات مسجلة'),
      for (final payment in payments)
        _entry(
          'سند ${payment.receiptNo} · ${DateFmt.date(payment.createdAt)}',
          '${payment.methodLabel} · ${MoneyRules.format(payment.amountMinor, currency: currency)}'
              '${payment.isVoid ? ' · ملغى' : ''}'
              '${payment.isPendingCommit ? ' · قيد التسوية' : ''}'
              '${payment.userName.isNotEmpty ? ' · ${payment.userName}' : ''}',
        ),
      pw.SizedBox(height: 24),
      _signature('المحاسب / المستلم'),
    ];
    return _build(
      store,
      resource: 'billing',
      target: invoice.id,
      action: action,
      title: 'فاتورة وسند قبض',
      body: body,
    );
  }

  static Future<Uint8List> referral({
    required ClinicStore store,
    required ClinicalReferral referral,
    Patient? patient,
    String action = 'print',
  }) async {
    _authorize(store, 'prescriptions', referral.id, action);
    final body = <pw.Widget>[
      _line('رقم الإحالة', referral.id),
      _line('تاريخ الإحالة', DateFmt.date(referral.createdAt)),
      _line('الطبيب المحيل', referral.doctorName),
      _line(
        'المريض',
        referral.patientName.isNotEmpty
            ? referral.patientName
            : patient?.name ?? '',
      ),
      _line('جهة الإحالة', referral.destination),
      if (referral.specialty.isNotEmpty) _line('التخصص', referral.specialty),
      _line('حالة الوثيقة', referral.statusLabel),
      if (referral.signedAt != null)
        _line('تاريخ الاعتماد', DateFmt.date(referral.signedAt!)),
      pw.SizedBox(height: 16),
      _heading('التشخيص وسبب الإحالة'),
      _entry('', referral.reason),
      if (referral.notes.trim().isNotEmpty) ...[
        pw.SizedBox(height: 12),
        _heading('ملاحظات وتوصيات'),
        _entry('', referral.notes),
      ],
      pw.SizedBox(height: 24),
      _signature(
        referral.isSigned ? 'توقيع وخاتم الطبيب المحيل' : 'مسودة غير معتمدة',
      ),
    ];
    return _build(
      store,
      resource: 'prescriptions',
      target: referral.id,
      action: action,
      title: 'تقرير إحالة طبية',
      body: body,
    );
  }

  static void _authorize(
    ClinicStore store,
    String resource,
    String target,
    String action,
  ) {
    if (action != 'print' && action != 'export') {
      throw ArgumentError.value(action, 'action');
    }
    if (!store.can(resource, 'view')) {
      store.audit('document.$action.denied', target);
      store.require(resource, 'view');
    }
    if (!store.can(resource, action)) {
      store.audit('document.$action.denied', target);
      store.require(resource, action);
    }
  }

  static Future<Uint8List> _build(
    ClinicStore store, {
    required String resource,
    required String target,
    required String action,
    required String title,
    required List<pw.Widget> body,
  }) async {
    final regularData = await rootBundle.load('assets/fonts/Amiri-Regular.ttf');
    final boldData = await rootBundle.load('assets/fonts/Amiri-Bold.ttf');
    final regular = pw.Font.ttf(regularData);
    final bold = pw.Font.ttf(boldData);
    final clinicName = store.clinicName.trim().isEmpty
        ? 'العيادة'
        : store.clinicName;
    final document = pw.Document(
      title: title,
      author: clinicName,
      subject: 'وثيقة طبية',
    );
    document.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.fromLTRB(42, 48, 42, 48),
        textDirection: pw.TextDirection.rtl,
        theme: pw.ThemeData.withFont(base: regular, bold: bold),
        header: (_) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(
              clinicName,
              style: pw.TextStyle(font: bold, fontSize: 17, color: _petrol),
            ),
            if (store.clinicAddress.trim().isNotEmpty)
              pw.Text(
                store.clinicAddress,
                style: const pw.TextStyle(fontSize: 10, color: _muted),
              ),
            if (store.clinicPhone.trim().isNotEmpty)
              pw.Text(
                store.clinicPhone,
                style: const pw.TextStyle(fontSize: 10, color: _muted),
              ),
            pw.Divider(color: _teal, thickness: 1.5),
            pw.SizedBox(height: 8),
            pw.Text(
              title,
              style: pw.TextStyle(font: bold, fontSize: 15, color: _ink),
            ),
            pw.SizedBox(height: 12),
          ],
        ),
        footer: (context) => pw.Column(
          children: [
            pw.Divider(color: _muted),
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text(
                  clinicName,
                  style: const pw.TextStyle(fontSize: 9, color: _muted),
                ),
                pw.Text(
                  '${context.pageNumber} / ${context.pagesCount}',
                  textDirection: pw.TextDirection.ltr,
                  style: const pw.TextStyle(fontSize: 9, color: _muted),
                ),
              ],
            ),
          ],
        ),
        build: (_) => body,
      ),
    );
    final bytes = await document.save();
    store.audit('document.pdf.generated', target, details: '$resource:$action');
    return bytes;
  }

  static pw.Widget _heading(String text) => pw.Container(
    padding: const pw.EdgeInsets.symmetric(vertical: 5),
    child: pw.Text(
      text,
      style: const pw.TextStyle(
        fontSize: 12,
        fontWeight: pw.FontWeight.bold,
        color: _petrol,
      ),
    ),
  );

  static pw.Widget _line(String label, String value) => pw.Container(
    padding: const pw.EdgeInsets.symmetric(vertical: 4),
    child: pw.Text(
      '$label: $value',
      style: const pw.TextStyle(fontSize: 11, color: _ink),
    ),
  );

  static pw.Widget _entry(String title, String detail) => pw.Inseparable(
    child: pw.Container(
      width: double.infinity,
      margin: const pw.EdgeInsets.only(bottom: 5),
      padding: const pw.EdgeInsets.all(8),
      decoration: pw.BoxDecoration(
        color: PdfColor.fromInt(0xFFF5F8FA),
        border: pw.Border(
          bottom: pw.BorderSide(color: PdfColor.fromInt(0xFFE2E8F0)),
        ),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          if (title.isNotEmpty)
            pw.Text(
              title,
              style: const pw.TextStyle(
                fontSize: 11,
                fontWeight: pw.FontWeight.bold,
              ),
            ),
          if (detail.isNotEmpty)
            pw.Text(
              detail,
              style: const pw.TextStyle(fontSize: 10, color: _ink),
            ),
        ],
      ),
    ),
  );

  static pw.Widget _signature(String label) => pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    children: [
      pw.Text(label, style: const pw.TextStyle(fontSize: 11, color: _muted)),
      pw.SizedBox(height: 24),
      pw.Container(width: 150, height: 1, color: _muted),
    ],
  );
}
