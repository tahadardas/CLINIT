import 'package:flutter/material.dart';

import '../app.dart';
import '../clinical/dicom_parser.dart';
import '../domain/models.dart';
import '../services/attachment_import.dart';
import '../ui/widgets.dart';

/// Adds an X-ray / photo / document to a patient's file.
///
/// Uses native pickers that return bytes (Android SAF / Photo Picker / camera, and
/// the Windows file dialog) and imports them straight into the encrypted attachment
/// store; no file path is ever required.
class AddAttachmentDialog extends StatefulWidget {
  const AddAttachmentDialog({super.key, required this.patient, this.importer = const AttachmentImporter()});

  final Patient patient;
  final AttachmentImporter importer;

  @override
  State<AddAttachmentDialog> createState() => _AddAttachmentDialogState();
}

class _AddAttachmentDialogState extends State<AddAttachmentDialog> {
  PickedAttachment? _picked;
  String? _category;
  String? _warning;
  String? _error;
  bool _busy = false;

  Future<void> _pick(AttachmentSource source) async {
    setState(() {
      _busy = true;
      _error = null;
      _warning = null;
    });
    try {
      final picked = await widget.importer.pick(source);
      if (!mounted) return;
      String? warning;
      if (picked != null && picked.kind == AttachmentKind.dicom) {
        try {
          DicomParser.parse(picked.bytes);
        } on DicomUnsupportedException catch (e) {
          warning = '${e.message}\nسيُحفظ الملف الأصلي في ملف المريض لكن لن تتوفر معاينة له.';
        } on FormatException catch (e) {
          warning = 'ملف DICOM غير صالح: ${e.message}';
        }
      }
      setState(() {
        if (picked != null) _picked = picked;
        _warning = warning;
        _busy = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e is AttachmentImportException ? e.message : describeError(e);
        _busy = false;
      });
    }
  }

  Future<void> _save() async {
    final picked = _picked;
    if (picked == null) return;
    final store = AppScope.read(context).store;
    final category = _category ??
        (store.can('attachments_clinical', 'create') ? 'clinical' : 'administrative');
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await store.addAttachmentBytes(
        patientId: widget.patient.id,
        filename: picked.name,
        bytes: picked.bytes,
        mime: picked.kind.mime,
        category: category,
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e is AttachmentImportException ? e.message : describeError(e);
      });
    }
  }

  /// Development fixture kept from the previous dialog: a synthetic DICOM.
  Future<void> _useSyntheticDicom() async {
    final bytes = DicomParser.createSyntheticDicom(
      patientName: widget.patient.name,
      patientId: widget.patient.mrn,
      modality: 'PX',
      rows: 128,
      cols: 128,
    );
    setState(() {
      _picked = PickedAttachment(
        name: 'xray_${DateTime.now().millisecondsSinceEpoch}.dcm',
        bytes: bytes,
        kind: AttachmentKind.dicom,
      );
      _warning = null;
      _error = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final picked = _picked;
    final store = AppScope.of(context).store;
    final canClinical = store.can('attachments_clinical', 'create');
    final canAdministrative = store.can('attachments_administrative', 'create');
    final category = _category ?? (canClinical ? 'clinical' : 'administrative');
    final dicomNeedsClinical = picked?.kind == AttachmentKind.dicom && category != 'clinical';
    final mobile = AttachmentImporter.isMobile;
    return AlertDialog(
      scrollable: true,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      title: const Text('إضافة أشعة أو مرفق', style: TextStyle(fontSize: 16)),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DropdownButtonFormField<String>(
              key: ValueKey(category),
              initialValue: category,
              decoration: const InputDecoration(labelText: 'تصنيف المرفق'),
              items: [
                if (canClinical) const DropdownMenuItem(value: 'clinical', child: Text('سريري / أشعة')),
                if (canAdministrative) const DropdownMenuItem(value: 'administrative', child: Text('إداري')),
              ],
              onChanged: _busy ? null : (value) => setState(() => _category = value),
            ),
            if (dicomNeedsClinical)
              const Text('ملف DICOM يتطلب التصنيف السريري وصلاحية طبية.',
                style: TextStyle(color: Colors.red)),
            const SizedBox(height: 8),
            if (mobile) ...[
              OutlinedButton.icon(
                onPressed: _busy ? null : () => _pick(AttachmentSource.gallery),
                icon: const Icon(Icons.photo_library_outlined),
                label: const Text('اختيار صورة من المعرض'),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: _busy ? null : () => _pick(AttachmentSource.camera),
                icon: const Icon(Icons.photo_camera_outlined),
                label: const Text('التقاط صورة بالكاميرا'),
              ),
              const SizedBox(height: 8),
            ],
            OutlinedButton.icon(
              onPressed: _busy ? null : () => _pick(AttachmentSource.files),
              icon: const Icon(Icons.folder_open_outlined),
              label: Text(mobile ? 'اختيار ملف (DICOM / PDF / صورة)' : 'اختيار ملف من الكمبيوتر'),
            ),
            TextButton.icon(
              onPressed: _busy ? null : _useSyntheticDicom,
              icon: const Icon(Icons.science_outlined, size: 16),
              label: const Text('أشعة DICOM تجريبية'),
            ),
            if (picked != null) ...[
              const Divider(),
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(picked.kind == AttachmentKind.dicom
                    ? Icons.medical_services_outlined
                    : picked.kind.isImage
                        ? Icons.image_outlined
                        : Icons.picture_as_pdf_outlined),
                title: Text(picked.name, maxLines: 2, overflow: TextOverflow.ellipsis),
                subtitle: Text('${(picked.bytes.length / 1024).toStringAsFixed(1)} KB · ${picked.kind.mime}'),
              ),
            ],
            if (_warning != null) ...[
              const SizedBox(height: 8),
              Text(_warning!, style: const TextStyle(color: Color(0xFFB45309), fontSize: 12)),
            ],
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error, fontSize: 12)),
            ],
            if (_busy) const Padding(padding: EdgeInsets.only(top: 12), child: LinearProgressIndicator()),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.pop(context), child: const Text('إلغاء')),
        FilledButton.icon(
          onPressed: _busy || picked == null || dicomNeedsClinical ||
              (!canClinical && !canAdministrative) ? null : _save,
          icon: const Icon(Icons.save_alt, size: 16),
          label: const Text('حفظ المرفق'),
        ),
      ],
    );
  }
}
