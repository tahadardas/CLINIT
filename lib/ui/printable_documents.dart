import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';

import '../domain/models.dart';
import '../domain/rules.dart';
import '../services/clinical_pdf.dart';
import '../storage/clinic_store.dart';
import 'adaptive.dart';
import 'widgets.dart';

Future<void> _printDocument(
  BuildContext context, {
  required ClinicStore store,
  required String title,
  required String target,
  required Future<Uint8List> Function() generate,
}) async {
  try {
    final bytes = await generate();
    final accepted = await Printing.layoutPdf(
      name: title,
      format: PdfPageFormat.a4,
      dynamicLayout: false,
      onLayout: (_) async => bytes,
    );
    if (!context.mounted) return;
    if (accepted) {
      store.audit('document.print.submitted', target);
      showSnack(context, 'تم تسليم PDF إلى خدمة الطباعة');
      Navigator.pop(context);
    }
  } catch (error) {
    if (context.mounted) showSnack(context, describeError(error), error: true);
  }
}

Future<void> _saveDocument(
  BuildContext context, {
  required ClinicStore store,
  required String fileName,
  required String target,
  required Future<Uint8List> Function() generate,
}) async {
  try {
    final bytes = await generate();
    final saved = await FilePicker.saveFile(
      fileName: fileName,
      bytes: bytes,
      mimeType: 'application/pdf',
      dialogTitle: 'حفظ PDF',
    );
    if (!context.mounted) return;
    if (saved != null) {
      store.audit('document.pdf.exported', target);
      showSnack(context, 'تم حفظ ملف PDF');
    }
  } catch (error) {
    if (context.mounted) showSnack(context, describeError(error), error: true);
  }
}

Widget _previewHeader(BuildContext context, IconData icon, String title) => Row(
      children: [
        Icon(icon, color: const Color(0xFF164E63), size: 24),
        const SizedBox(width: 8),
        Expanded(
          child: Text(title, style: Theme.of(context).textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.bold,
            color: const Color(0xFF164E63),
          )),
        ),
        IconButton(
          icon: const Icon(Icons.close),
          onPressed: () => Navigator.pop(context),
          tooltip: 'إغلاق',
        ),
      ],
    );

Widget _paperPreview(Widget sheet) => SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: SizedBox(width: 560, child: sheet),
    );

/// Shows an authentic, professional medical prescription document preview ready for printing.
Future<void> showPrintablePrescriptionDialog(
  BuildContext context, {
  required ClinicStore store,
  required Map<String, Object?> prescription,
  required List<Map<String, Object?>> items,
  Patient? patient,
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => _PrintablePrescriptionDialog(
      store: store,
      prescription: prescription,
      items: items,
      patient: patient,
    ),
  );
}

class _PrintablePrescriptionDialog extends StatelessWidget {
  const _PrintablePrescriptionDialog({
    required this.store,
    required this.prescription,
    required this.items,
    this.patient,
  });

  final ClinicStore store;
  final Map<String, Object?> prescription;
  final List<Map<String, Object?>> items;
  final Patient? patient;

  @override
  Widget build(BuildContext context) {
    final patientName = (prescription['patient_name'] as String?)?.trim() ?? patient?.name ?? '—';
    final doctorName = (prescription['doctor_name'] as String?)?.trim() ?? store.currentUser?.name ?? 'غير محدد';
    final issuedDate = DateTime.tryParse(prescription['issued_at'] as String? ?? '') ?? DateTime.now();
    final rxId = (prescription['id'] as String? ?? '').length >= 8
        ? (prescription['id'] as String).substring(0, 8).toUpperCase()
        : '—';

    final clinicName = store.clinicName.isNotEmpty ? store.clinicName : 'العيادة';
    final phone = store.clinicPhone;
    final address = store.clinicAddress;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: Container(
          width: dialogWidth(context, max: 620),
          padding: const EdgeInsets.all(24),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Top Action Toolbar
                _previewHeader(context, Icons.print_outlined, 'معاينة الطباعة — وصفة طبية'),
                const SizedBox(height: 12),

                // Medical Sheet Container (A4 Ratio Simulation)
                _paperPreview(Container(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFCBD5E1)),
                    boxShadow: const [
                      BoxShadow(color: Colors.black12, blurRadius: 8, offset: Offset(0, 3)),
                    ],
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Header: Clinic & Doctor info
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  clinicName,
                                  style: const TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.bold,
                                    color: Color(0xFF164E63),
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'د. $doctorName',
                                  style: const TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    color: Color(0xFF0F766E),
                                  ),
                                ),
                                Text(
                                  address,
                                  style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                                ),
                              ],
                            ),
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFF1F5F9),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(color: const Color(0xFFE2E8F0)),
                                ),
                                child: Text(
                                  'RX-#$rxId',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 13,
                                    fontFamily: 'monospace',
                                    color: Color(0xFF1E293B),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'هاتف: $phone',
                                style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                              ),
                            ],
                          ),
                        ],
                      ),
                      const Divider(color: Color(0xFF0F766E), thickness: 2, height: 28),

                      // Patient Details Banner
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: const Color(0xFFE2E8F0)),
                        ),
                        child: Wrap(
                          spacing: 16,
                          runSpacing: 8,
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              'اسم المريض: $patientName',
                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                            ),
                            if (patient != null && patient!.age != null)
                              Text('العمر: ${patient!.age} سنة', style: const TextStyle(fontSize: 12)),
                            if (patient != null && patient!.sex.isNotEmpty)
                              Text('الجنس: ${patient!.sex == 'male' ? 'ذكر' : 'أنثى'}', style: const TextStyle(fontSize: 12)),
                            Text('التاريخ: ${DateFmt.date(issuedDate)}', style: const TextStyle(fontSize: 12)),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),

                      // Rx Symbol
                      Row(
                        children: [
                          Text(
                            '℞',
                            style: TextStyle(
                              fontSize: 32,
                              fontWeight: FontWeight.bold,
                              fontStyle: FontStyle.italic,
                              color: const Color(0xFF164E63),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),

                      // Medications List
                      if (items.isEmpty)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 24),
                          child: Center(
                            child: Text('لا توجد أدوية مسجلة في هذه الوصفة', style: TextStyle(color: Color(0xFF94A3B8))),
                          ),
                        )
                      else
                        Column(
                          children: [
                            for (int i = 0; i < items.length; i++) ...[
                              Padding(
                                padding: const EdgeInsets.symmetric(vertical: 6),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Container(
                                      width: 24,
                                      height: 24,
                                      alignment: Alignment.center,
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF0F766E).withValues(alpha: 0.12),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        '${i + 1}',
                                        style: const TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 12,
                                          color: Color(0xFF0F766E),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            '${items[i]['medication']} ${items[i]['strength'] ?? ''}',
                                            style: const TextStyle(
                                              fontWeight: FontWeight.bold,
                                              fontSize: 14,
                                              color: Color(0xFF0F172A),
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            [
                                              if ((items[i]['dose'] as String? ?? '').isNotEmpty) 'الجرعة: ${items[i]['dose']}',
                                              if ((items[i]['route'] as String? ?? '').isNotEmpty) 'الطريق: ${items[i]['route']}',
                                              if ((items[i]['frequency'] as String? ?? '').isNotEmpty) 'التكرار: ${items[i]['frequency']}',
                                              if ((items[i]['duration'] as String? ?? '').isNotEmpty) 'المدة: ${items[i]['duration']}',
                                              if ((items[i]['instructions'] as String? ?? '').isNotEmpty) '(${items[i]['instructions']})',
                                            ].join(' · '),
                                            style: const TextStyle(fontSize: 12, color: Color(0xFF475569)),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (i < items.length - 1)
                                const Divider(color: Color(0xFFF1F5F9), height: 8),
                            ],
                          ],
                        ),

                      const SizedBox(height: 40),

                      // Footer & Stamp/Signature
                      Wrap(
                        spacing: 20,
                        runSpacing: 16,
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.end,
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('تعليمات الصيدلي:', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                              const Text('لا تُصرف هذه الوصفة إلا بموجب ترخيص معتمد.', style: TextStyle(fontSize: 10, color: Color(0xFF64748B))),
                            ],
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              const Text('توقيع وخاتم الطبيب', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF334155))),
                              const SizedBox(height: 28),
                              Container(
                                width: 140,
                                height: 1,
                                color: const Color(0xFF94A3B8),
                              ),
                              const SizedBox(height: 4),
                              Text(doctorName, style: const TextStyle(fontSize: 11, color: Color(0xFF64748B))),
                            ],
                          ),
                        ],
                      ),
                    ],
                  ),
                )),

                const SizedBox(height: 20),

                // Dialog Buttons
                Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 12,
                  runSpacing: 8,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('إغلاق'),
                    ),
                    OutlinedButton.icon(
                      onPressed: store.can('prescriptions', 'export')
                          ? () => _saveDocument(
                                context,
                                store: store,
                                fileName: 'prescription_${prescription['id'] ?? 'document'}.pdf',
                                target: '${prescription['id'] ?? ''}',
                                generate: () => ClinicalPdf.prescription(
                                  store: store,
                                  prescription: prescription,
                                  items: items,
                                  patient: patient,
                                  action: 'export',
                                ),
                              )
                          : null,
                      icon: const Icon(Icons.picture_as_pdf_outlined),
                      label: const Text('حفظ PDF'),
                    ),
                    FilledButton.icon(
                      onPressed: store.can('prescriptions', 'print')
                          ? () => _printDocument(
                                context,
                                store: store,
                                title: 'وصفة طبية',
                                target: '${prescription['id'] ?? ''}',
                                generate: () => ClinicalPdf.prescription(
                                  store: store,
                                  prescription: prescription,
                                  items: items,
                                  patient: patient,
                                ),
                              )
                          : null,
                      icon: const Icon(Icons.print),
                      label: const Text('طباعة الوصفة'),
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF0F766E),
                        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                      ),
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

/// Shows an authentic, professional financial invoice and payment receipt ready for printing.
Future<void> showPrintableInvoiceReceiptDialog(
  BuildContext context, {
  required ClinicStore store,
  required Invoice invoice,
  required List<InvoiceLine> lines,
  required List<Payment> payments,
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => _PrintableInvoiceReceiptDialog(
      store: store,
      invoice: invoice,
      lines: lines,
      payments: payments,
    ),
  );
}

class _PrintableInvoiceReceiptDialog extends StatelessWidget {
  const _PrintableInvoiceReceiptDialog({
    required this.store,
    required this.invoice,
    required this.lines,
    required this.payments,
  });

  final ClinicStore store;
  final Invoice invoice;
  final List<InvoiceLine> lines;
  final List<Payment> payments;

  @override
  Widget build(BuildContext context) {
    final clinicName = store.clinicName.isNotEmpty ? store.clinicName : 'العيادة';
    final phone = store.clinicPhone;
    final address = store.clinicAddress;
    final currency = store.currency;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: Container(
          width: dialogWidth(context, max: 650),
          padding: const EdgeInsets.all(24),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Top Header Toolbar
                _previewHeader(context, Icons.receipt_long_outlined, 'معاينة الطباعة — سند قبض وفاتورة'),
                const SizedBox(height: 12),

                // Invoice Printable Paper Container
                _paperPreview(Container(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFCBD5E1)),
                    boxShadow: const [
                      BoxShadow(color: Colors.black12, blurRadius: 8, offset: Offset(0, 3)),
                    ],
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Clinic Header
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  clinicName,
                                  style: const TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.bold,
                                    color: Color(0xFF164E63),
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(address, style: const TextStyle(fontSize: 11, color: Color(0xFF64748B))),
                                Text('هاتف: $phone', style: const TextStyle(fontSize: 11, color: Color(0xFF64748B))),
                              ],
                            ),
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF0F766E).withValues(alpha: 0.1),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(color: const Color(0xFF0F766E).withValues(alpha: 0.3)),
                                ),
                                child: Text(
                                  'فاتورة: ${invoice.no}',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 13,
                                    color: Color(0xFF0F766E),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'التاريخ: ${DateFmt.dateTime(invoice.issuedAt)}',
                                style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                              ),
                            ],
                          ),
                        ],
                      ),
                      const Divider(color: Color(0xFF164E63), thickness: 2, height: 24),

                      // Patient Info
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: const Color(0xFFE2E8F0)),
                        ),
                        child: Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          spacing: 12,
                          runSpacing: 4,
                          children: [
                            Text('المريض: ${invoice.patientName}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                            Text('الحالة: ${invoice.statusLabel}', style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: invoice.isPaid ? const Color(0xFF059669) : const Color(0xFFD97706),
                            )),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),

                      // Invoice Lines Table
                      Table(
                        columnWidths: const {
                          0: FlexColumnWidth(4),
                          1: FlexColumnWidth(1),
                          2: FlexColumnWidth(2),
                          3: FlexColumnWidth(2),
                        },
                        children: [
                          TableRow(
                            decoration: const BoxDecoration(
                              color: Color(0xFFF1F5F9),
                              border: Border(bottom: BorderSide(color: Color(0xFFCBD5E1), width: 1.5)),
                            ),
                            children: const [
                              Padding(padding: EdgeInsets.all(8), child: Text('البيان / الإجراء الطبي', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
                              Padding(padding: EdgeInsets.all(8), child: Text('العدد', textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
                              Padding(padding: EdgeInsets.all(8), child: Text('السعر الإفرادي', textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
                              Padding(padding: EdgeInsets.all(8), child: Text('الإجمالي', textAlign: TextAlign.left, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
                            ],
                          ),
                          for (final l in lines)
                            TableRow(
                              decoration: const BoxDecoration(
                                border: Border(bottom: BorderSide(color: Color(0xFFF1F5F9))),
                              ),
                              children: [
                                Padding(padding: const EdgeInsets.all(8), child: Text(l.description, style: const TextStyle(fontSize: 12))),
                                Padding(padding: const EdgeInsets.all(8), child: Text('${l.quantity}', textAlign: TextAlign.center, style: const TextStyle(fontSize: 12))),
                                Padding(padding: const EdgeInsets.all(8), child: Text(MoneyRules.format(l.unitMinor, currency: currency), textAlign: TextAlign.center, style: const TextStyle(fontSize: 12))),
                                Padding(padding: const EdgeInsets.all(8), child: Text(MoneyRules.format(l.lineTotalMinor, currency: currency), textAlign: TextAlign.left, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
                              ],
                            ),
                        ],
                      ),
                      const SizedBox(height: 16),

                      // Totals Summary Box
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Container(
                          width: 290,
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF8FAFC),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: const Color(0xFFE2E8F0)),
                          ),
                          child: Column(
                            children: [
                              Row(
                                children: [
                                  const Expanded(child: Text('الإجمالي الصافي:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13))),
                                  Text(MoneyRules.format(invoice.totalMinor, currency: currency), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Color(0xFF164E63))),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Row(
                                children: [
                                  const Expanded(child: Text('المدفوع:', style: TextStyle(fontSize: 12))),
                                  Text(MoneyRules.format(invoice.paidMinor, currency: currency), style: const TextStyle(fontSize: 12, color: Color(0xFF059669))),
                                ],
                              ),
                              const Divider(height: 12),
                              Row(
                                children: [
                                  const Expanded(child: Text('المتبقي بذمة المريض:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13))),
                                  Text(MoneyRules.format(invoice.remainingMinor, currency: currency), style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 13,
                                    color: invoice.remainingMinor > 0 ? const Color(0xFFDC2626) : const Color(0xFF059669),
                                  )),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),

                      if (payments.isNotEmpty) ...[
                        const SizedBox(height: 16),
                        const Text('سجل الدفعات وسندات القبض:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Color(0xFF334155))),
                        const SizedBox(height: 6),
                        for (final p in payments)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: Wrap(
                              alignment: WrapAlignment.spaceBetween,
                              spacing: 8,
                              runSpacing: 4,
                              children: [
                                Text('${p.methodLabel} — سند #${p.receiptNo} (${DateFmt.date(p.createdAt)})', style: const TextStyle(fontSize: 11, color: Color(0xFF64748B))),
                                Text(MoneyRules.format(p.amountMinor, currency: currency), style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                              ],
                            ),
                          ),
                      ],

                      const SizedBox(height: 36),

                      // Signatures Footer
                      Wrap(
                        spacing: 24,
                        runSpacing: 16,
                        alignment: WrapAlignment.spaceBetween,
                        children: [
                          Column(
                            children: [
                              const Text('المحاسب / المستلم', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                              const SizedBox(height: 24),
                              Container(width: 120, height: 1, color: const Color(0xFF94A3B8)),
                            ],
                          ),
                          Column(
                            children: [
                              const Text('توقيع المريض أو الوكيل', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                              const SizedBox(height: 24),
                              Container(width: 120, height: 1, color: const Color(0xFF94A3B8)),
                            ],
                          ),
                        ],
                      ),
                    ],
                  ),
                )),

                const SizedBox(height: 20),

                // Dialog Action Buttons
                Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 12,
                  runSpacing: 8,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('إغلاق'),
                    ),
                    OutlinedButton.icon(
                      onPressed: store.can('billing', 'export')
                          ? () => _saveDocument(
                                context,
                                store: store,
                                fileName: 'invoice_${invoice.no}.pdf',
                                target: invoice.id,
                                generate: () => ClinicalPdf.invoiceReceipt(
                                  store: store,
                                  invoice: invoice,
                                  lines: lines,
                                  payments: payments,
                                  action: 'export',
                                ),
                              )
                          : null,
                      icon: const Icon(Icons.picture_as_pdf_outlined),
                      label: const Text('حفظ PDF'),
                    ),
                    FilledButton.icon(
                      onPressed: store.can('billing', 'print')
                          ? () => _printDocument(
                                context,
                                store: store,
                                title: 'فاتورة ${invoice.no}',
                                target: invoice.id,
                                generate: () => ClinicalPdf.invoiceReceipt(
                                  store: store,
                                  invoice: invoice,
                                  lines: lines,
                                  payments: payments,
                                ),
                              )
                          : null,
                      icon: const Icon(Icons.print),
                      label: const Text('طباعة السند والفاتورة'),
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF0F766E),
                        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                      ),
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

/// Shows an authentic, professional referral letter ready for printing.
Future<void> showPrintableReferralDialog(
  BuildContext context, {
  required ClinicStore store,
  required ClinicalReferral referral,
  Patient? patient,
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => _PrintableReferralDialog(
      store: store,
      referral: referral,
      patient: patient,
    ),
  );
}

class _PrintableReferralDialog extends StatelessWidget {
  const _PrintableReferralDialog({
    required this.store,
    required this.referral,
    this.patient,
  });

  final ClinicStore store;
  final ClinicalReferral referral;
  final Patient? patient;

  @override
  Widget build(BuildContext context) {
    final clinicName = store.clinicName.isNotEmpty ? store.clinicName : 'العيادة';
    final phone = store.clinicPhone;
    final address = store.clinicAddress;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: Container(
          width: dialogWidth(context, max: 620),
          padding: const EdgeInsets.all(24),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _previewHeader(context, Icons.description_outlined, 'معاينة الطباعة — تقرير إحالة طبية'),
                const SizedBox(height: 12),
                _paperPreview(Container(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFCBD5E1)),
                    boxShadow: const [
                      BoxShadow(color: Colors.black12, blurRadius: 8, offset: Offset(0, 3)),
                    ],
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        spacing: 12,
                        runSpacing: 8,
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(clinicName, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Color(0xFF164E63))),
                              Text('د. ${referral.doctorName}', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Color(0xFF0F766E))),
                              Text(address, style: const TextStyle(fontSize: 11, color: Color(0xFF64748B))),
                            ],
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text('التاريخ: ${DateFmt.date(referral.createdAt)}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                              Text('هاتف: $phone', style: const TextStyle(fontSize: 11, color: Color(0xFF64748B))),
                            ],
                          ),
                        ],
                      ),
                      const Divider(color: Color(0xFF0F766E), thickness: 2, height: 28),

                      // To Banner
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF1F5F9),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          'إلى الزميل الطبيب المحترم / المركز الطبي: ${referral.destination}',
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Color(0xFF1E293B)),
                        ),
                      ),
                      const SizedBox(height: 16),

                      // Patient Details
                      Text('بيانات المريض المحال: ${referral.patientName}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                      if (patient != null && patient!.phone.isNotEmpty)
                        Text('هاتف المريض: ${patient!.phone}', style: const TextStyle(fontSize: 12, color: Color(0xFF64748B))),
                      if (referral.specialty.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text('التخصص المطلوب: ${referral.specialty}', style: const TextStyle(fontSize: 13, color: Color(0xFF0F766E), fontWeight: FontWeight.bold)),
                        ),

                      const SizedBox(height: 16),
                      const Text('التشخيص وسبب الإحالة:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                      const SizedBox(height: 4),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: const Color(0xFFE2E8F0)),
                        ),
                        child: Text(referral.reason, style: const TextStyle(fontSize: 13, height: 1.5)),
                      ),

                      if (referral.notes.isNotEmpty) ...[
                        const SizedBox(height: 16),
                        const Text('ملاحظات وتوصيات إضافية:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                        const SizedBox(height: 4),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF8FAFC),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: const Color(0xFFE2E8F0)),
                          ),
                          child: Text(referral.notes, style: const TextStyle(fontSize: 13, height: 1.5)),
                        ),
                      ],

                      const SizedBox(height: 40),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            const Text('توقيع وخاتم الطبيب المحيل', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                            const SizedBox(height: 28),
                            Container(width: 140, height: 1, color: const Color(0xFF94A3B8)),
                            const SizedBox(height: 4),
                            Text(referral.doctorName, style: const TextStyle(fontSize: 11, color: Color(0xFF64748B))),
                          ],
                        ),
                      ),
                    ],
                  ),
                )),
                const SizedBox(height: 20),
                Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 12,
                  runSpacing: 8,
                  children: [
                    TextButton(onPressed: () => Navigator.pop(context), child: const Text('إغلاق')),
                    OutlinedButton.icon(
                      onPressed: store.can('prescriptions', 'export')
                          ? () => _saveDocument(
                                context,
                                store: store,
                                fileName: 'referral_${referral.id}.pdf',
                                target: referral.id,
                                generate: () => ClinicalPdf.referral(
                                  store: store,
                                  referral: referral,
                                  patient: patient,
                                  action: 'export',
                                ),
                              )
                          : null,
                      icon: const Icon(Icons.picture_as_pdf_outlined),
                      label: const Text('حفظ PDF'),
                    ),
                    FilledButton.icon(
                      onPressed: store.can('prescriptions', 'print')
                          ? () => _printDocument(
                                context,
                                store: store,
                                title: 'إحالة طبية',
                                target: referral.id,
                                generate: () => ClinicalPdf.referral(
                                  store: store,
                                  referral: referral,
                                  patient: patient,
                                ),
                              )
                          : null,
                      icon: const Icon(Icons.print),
                      label: const Text('طباعة الإحالة'),
                      style: FilledButton.styleFrom(backgroundColor: const Color(0xFF0F766E)),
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
