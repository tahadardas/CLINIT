import 'dart:io';

import 'package:flutter/material.dart';

import '../app.dart';
import '../domain/models.dart';
import '../domain/rules.dart';
import '../platform/flutter_gateway.dart';
import '../storage/clinic_store.dart';
import '../ui/widgets.dart';
import '../ui/adaptive.dart';

class BackupPage extends StatefulWidget {
  const BackupPage({super.key});

  @override
  State<BackupPage> createState() => _BackupPageState();
}

class _BackupPageState extends State<BackupPage> {
  bool _busy = false;
  String _stage = '';
  double _progress = 0;
  List<FileSystemEntity> _archives = [];

  @override
  void initState() {
    super.initState();
    _loadArchives();
  }

  Future<void> _loadArchives() async {
    final backup = AppScope.read(context).backup;
    final list = await backup.listArchives();
    if (mounted) setState(() => _archives = list);
  }

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context).store;
    final canCreate = store.can('backup', 'create');
    final runs = store.backupRuns;
    final theme = Theme.of(context);

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        SectionCard(
          title: 'النسخ الاحتياطي',
          subtitle: 'نسخ مشفر مضغوط بصيغة .clinicbak',
          actions: [
            if (canCreate)
              FilledButton.icon(
                onPressed: _busy ? null : () => _createBackup(),
                icon: const Icon(Icons.backup_outlined, size: 18),
                label: const Text('نسخة جديدة'),
              ),
          ],
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_busy) ...[
                Text(_stage, style: theme.textTheme.bodySmall),
                const SizedBox(height: 8),
                LinearProgressIndicator(value: _progress > 0 ? _progress : null),
                const SizedBox(height: 12),
              ],
              Text('المجلد: ${_archives.isNotEmpty ? _archives.first.parent.path : "—"}', style: theme.textTheme.bodySmall),
              const SizedBox(height: 8),
              Text('${_archives.length} أرشيف محفوظ', style: theme.textTheme.titleSmall),
            ],
          ),
        ),
        const SizedBox(height: 16),
        if (_archives.isNotEmpty)
          SectionCard(
            title: 'الأرشيفات',
            child: Column(
              children: [
                for (final f in _archives)
                  ListTile(
                    leading: const Icon(Icons.archive_outlined),
                    title: Text(f.uri.pathSegments.last),
                    subtitle: Text(_fileSize(f)),
                    trailing: canCreate
                        ? Wrap(
                            spacing: 4,
                            children: [
                              IconButton(
                                icon: const Icon(Icons.verified_outlined, size: 20),
                                tooltip: 'تحقق',
                                onPressed: _busy ? null : () => _verifyArchive(f.path),
                              ),
                              IconButton(
                                icon: const Icon(Icons.restore, size: 20),
                                tooltip: 'استعادة',
                                onPressed: _busy ? null : () => _restoreArchive(f.path),
                              ),
                            ],
                          )
                        : null,
                  ),
              ],
            ),
          ),
        const SizedBox(height: 16),
        if (runs.isNotEmpty)
          SectionCard(
            title: 'سجل عمليات النسخ',
            subtitle: '${runs.length} عملية',
            child: DataGrid<BackupRun>(
              columns: [
                GridColumn(label: 'التاريخ', cell: (_, r) => Text(DateFmt.dateTime(r.createdAt))),
                GridColumn(label: 'المشغل', cell: (_, r) => Text(r.trigger == 'manual' ? 'يدوي' : 'آلي')),
                GridColumn(label: 'الحالة', cell: (_, r) => FittedBox(
                  fit: BoxFit.scaleDown,
                  child: StatusChip(
                    r.status == 'success' ? 'ناجح' : r.status == 'failed' ? 'فاشل' : r.status,
                    tone: r.status == 'success' ? StatusTone.success : StatusTone.error,
                  ),
                )),
                GridColumn(label: 'الحجم', cell: (_, r) => Text(_formatBytes(r.sizeBytes))),
                GridColumn(label: 'تحقق', cell: (_, r) => Text(r.verifiedAt != null ? '✓' : '—')),
              ],
              rows: runs,
              pageSize: 10,
            ),
          ),
      ],
    );
  }

  Future<void> _createBackup() async {
    final passphrase = await _askPassphrase('إنشاء نسخة احتياطية', 'عبارة الاسترداد (12 حرفاً على الأقل)');
    if (passphrase == null || !mounted) return;
    final backup = AppScope.read(context).backup;
    setState(() { _busy = true; _stage = 'جارٍ إنشاء لقطة...'; _progress = 0; });
    try {
      final result = await backup.createArchive(
        passphrase,
        onProgress: (stage, p) {
          if (mounted) setState(() { _stage = _stageLabel(stage); _progress = p; });
        },
      );
      if (mounted) {
        showSnack(context, 'تمت النسخة: ${result.path.split(Platform.pathSeparator).last} (${_formatBytes(result.sizeBytes)})');
        await _loadArchives();
      }
    } catch (e) {
      if (mounted) showSnack(context, describeError(e), error: true);
    } finally {
      if (mounted) setState(() { _busy = false; _stage = ''; _progress = 0; });
    }
  }

  Future<void> _verifyArchive(String path) async {
    final passphrase = await _askPassphrase('التحقق من الأرشيف', 'عبارة الاسترداد');
    if (passphrase == null || !mounted) return;
    final backup = AppScope.read(context).backup;
    setState(() { _busy = true; _stage = 'جارٍ التحقق...'; _progress = 0; });
    try {
      final manifest = await backup.verifyArchive(
        path,
        passphrase,
        onProgress: (p) { if (mounted) setState(() => _progress = p); },
      );
      if (mounted) {
        showSnack(context, 'الأرشيف سليم — ${manifest.entries.length} مدخل، مخطط v${manifest.schemaVersion}');
      }
    } catch (e) {
      if (mounted) showSnack(context, describeError(e), error: true);
    } finally {
      if (mounted) setState(() { _busy = false; _stage = ''; _progress = 0; });
    }
  }

  Future<void> _restoreArchive(String path) async {
    final confirmed = await confirmAction(
      context,
      title: 'استعادة نسخة احتياطية',
      message: 'سيتم استبدال قاعدة البيانات ومفتاحها ومرفقاتها. يُحفظ أرشيف أمان كامل قبل التبديل. هل أنت متأكد؟',
      confirmLabel: 'استعادة',
    );
    if (confirmed != true || !mounted) return;
    final passphrase = await _askPassphrase('استعادة الأرشيف', 'عبارة الاسترداد');
    if (passphrase == null || !mounted) return;
    final backup = AppScope.read(context).backup;
    setState(() { _busy = true; _stage = 'جارٍ الاستعادة...'; _progress = 0; });
    try {
      final result = await backup.restoreArchive(
        path,
        passphrase,
        gateway: FlutterGateway(),
        onProgress: (p) { if (mounted) setState(() => _progress = p); },
      );
      if (mounted) {
        showSnack(context, 'تمت الاستعادة — ${result.attachmentCount} مرفق. حُفظ أرشيف أمان سابق كامل. أعد تشغيل التطبيق لتحميل البيانات.');
      }
    } catch (e) {
      if (mounted) showSnack(context, describeError(e), error: true);
    } finally {
      if (mounted) setState(() { _busy = false; _stage = ''; _progress = 0; });
    }
  }

  Future<String?> _askPassphrase(String title, String label) async {
    final controller = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: dialogWidth(context, max: 360),
          child: TextField(
            controller: controller,
            obscureText: true,
            decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, controller.text), child: const Text('تأكيد')),
        ],
      ),
    );
    controller.dispose();
    return result;
  }

  String _stageLabel(String stage) => switch (stage) {
    'snapshot' => 'جارٍ إنشاء لقطة...',
    'compress' => 'جارٍ الضغط...',
    'encrypt' => 'جارٍ التشفير...',
    'attachments' => 'جارٍ نسخ المرفقات...',
    'finalize' => 'جارٍ الإنهاء...',
    _ => stage,
  };

  String _fileSize(FileSystemEntity f) {
    try {
      return _formatBytes((f as File).lengthSync());
    } catch (_) {
      return '';
    }
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1048576) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / 1048576).toStringAsFixed(1)} MB';
  }
}
