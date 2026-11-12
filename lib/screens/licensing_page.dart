import 'package:flutter/material.dart';

import '../app.dart';
import '../domain/license.dart';
import '../domain/rules.dart';
import '../storage/clinic_store.dart';
import '../ui/widgets.dart';
import '../ui/adaptive.dart';

class LicensingPage extends StatefulWidget {
  const LicensingPage({super.key});

  @override
  State<LicensingPage> createState() => _LicensingPageState();
}

class _LicensingPageState extends State<LicensingPage> {
  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context).store;
    final evaluation = store.licenseEvaluation;
    final canEdit = store.can('licensing', 'edit');
    final theme = Theme.of(context);
    final history = store.licenseHistory;

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        SectionCard(
          title: 'حالة الترخيص',
          subtitle: evaluation?.stateLabel ?? 'لا يوجد ترخيص مثبت',
          actions: [
            if (canEdit)
              FilledButton.icon(
                onPressed: () => _showImportDialog(),
                icon: const Icon(Icons.upload_file_outlined, size: 18),
                label: const Text('استيراد ترخيص'),
              ),
          ],
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (evaluation == null)
                const Text('لم يتم تثبيت ترخيص بعد. النظام يعمل بوضع التقييم الكامل.')
              else ...[
                Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  children: [
                    StatusChip(evaluation.stateLabel, tone: evaluation.isValid ? StatusTone.success : StatusTone.error),
                    if (evaluation.claims != null) ...[
                      StatusChip('الخطة: ${evaluation.claims!.plan}', tone: StatusTone.info),
                      StatusChip('الإصدار: ${evaluation.claims!.revision}', tone: StatusTone.neutral),
                    ],
                  ],
                ),
                if (evaluation.claims != null) ...[
                  const SizedBox(height: 16),
                  _claimsGrid(theme, evaluation.claims!, store),
                ],
                if (evaluation.problems.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  for (final p in evaluation.problems)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text(_problemLabel(p), style: TextStyle(color: theme.colorScheme.error, fontSize: 13)),
                    ),
                ],
                if (evaluation.warnings.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  for (final w in evaluation.warnings)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text(w, style: TextStyle(color: theme.colorScheme.tertiary, fontSize: 13)),
                    ),
                ],
              ],
              if (canEdit) ...[
                const SizedBox(height: 16),
                OutlinedButton.icon(
                  onPressed: () => _showKeyDialog(),
                  icon: const Icon(Icons.vpn_key_outlined, size: 18),
                  label: const Text('تثبيت مفتاح جهة الإصدار'),
                ),
                const SizedBox(height: 4),
                Text(
                  store.licensePublicKey != null ? 'المفتاح العام مثبت ✓' : 'لم يثبت المفتاح العام بعد',
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),
        if (history.isNotEmpty)
          SectionCard(
            title: 'سجل التراخيص',
            subtitle: '${history.length} عملية',
            child: Column(
              children: [
                for (final h in history.take(20))
                  ListTile(
                    dense: true,
                    leading: const Icon(Icons.history, size: 20),
                    title: Text(h['action'] as String? ?? ''),
                    subtitle: Text(h['detail'] as String? ?? ''),
                    trailing: Text(
                      DateFmt.dateTime(DateTime.parse(h['created_at'] as String)),
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _claimsGrid(ThemeData theme, LicenseClaims claims, ClinicStore store) {
    final items = <(String, String)>[
      ('حامل الترخيص', claims.holder),
      ('المعرف', claims.licenseId),
      ('ساري من', claims.validFrom),
      ('ساري حتى', claims.validUntil ?? 'دائم'),
      ('حد المستخدمين', '${claims.maxActiveUsers}'),
      ('حد الأجهزة', '${claims.maxRegisteredDevices}'),
      ('حد الأطباء', '${claims.maxDoctors}'),
      ('الوحدات', claims.enabledModules.isEmpty ? 'core' : claims.enabledModules.join(', ')),
    ];
    return Wrap(
      spacing: 24,
      runSpacing: 8,
      children: [
        for (final (label, value) in items)
          SizedBox(
            width: fieldWidth(context, 200),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: theme.textTheme.bodySmall),
                Text(value, style: theme.textTheme.titleSmall),
              ],
            ),
          ),
      ],
    );
  }

  Future<void> _showImportDialog() async {
    final controller = TextEditingController();
    String? error;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('استيراد ترخيص'),
          content: SizedBox(
            width: dialogWidth(context, max: 480),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('الصق مستند الترخيص JSON الموقع من جهة الإصدار:'),
                const SizedBox(height: 12),
                TextField(
                  controller: controller,
                  maxLines: 8,
                  decoration: const InputDecoration(
                    hintText: '{"payload": {...}, "signature": "..."}',
                    border: OutlineInputBorder(),
                  ),
                ),
                if (error != null) ...[
                  const SizedBox(height: 8),
                  Text(error!, style: TextStyle(color: Theme.of(ctx).colorScheme.error, fontSize: 12)),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
            FilledButton(
              onPressed: () async {
                try {
                  await AppScope.of(ctx).store.importLicense(controller.text);
                  if (ctx.mounted) Navigator.pop(ctx, true);
                } catch (e) {
                  setDialogState(() => error = describeError(e));
                }
              },
              child: const Text('تفعيل'),
            ),
          ],
        ),
      ),
    );
    controller.dispose();
    if (confirmed == true && mounted) {
      showSnack(context, 'تم تفعيل الترخيص بنجاح');
      setState(() {});
    }
  }

  Future<void> _showKeyDialog() async {
    final controller = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تثبيت مفتاح جهة الإصدار'),
        content: SizedBox(
          width: dialogWidth(context, max: 400),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('المفتاح العام (Base64، 32 بايت) — لا تضع المفتاح الخاص أبداً.'),
              const SizedBox(height: 12),
              TextField(
                controller: controller,
                maxLines: 2,
                decoration: const InputDecoration(border: OutlineInputBorder(), hintText: 'Base64 public key'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('تثبيت')),
        ],
      ),
    );
    if (confirmed == true && controller.text.trim().isNotEmpty && mounted) {
      try {
        AppScope.of(context).store.setLicensePublicKey(controller.text.trim());
        showSnack(context, 'تم تثبيت المفتاح العام');
        setState(() {});
      } catch (e) {
        if (mounted) showSnack(context, describeError(e), error: true);
      }
    }
    controller.dispose();
  }

  String _problemLabel(LicenseProblem p) => switch (p) {
    LicenseProblem.malformed => 'بنية الترخيص غير صالحة',
    LicenseProblem.unsupportedFormat => 'إصدار تنسيق غير مدعوم',
    LicenseProblem.invalidSignature => 'التوقيع الرقمي غير صالح',
    LicenseProblem.clinicMismatch => 'الترخيص صادر لعيادة أخرى',
    LicenseProblem.expired => 'انتهت صلاحية الترخيص',
    LicenseProblem.notYetValid => 'الترخيص غير ساري بعد',
    LicenseProblem.revisionReplay => 'إصدار أقدم من المثبت — مرفوض',
    LicenseProblem.missingIssuerKey => 'مفتاح جهة الإصدار غير مثبت',
  };
}