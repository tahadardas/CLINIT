import 'package:flutter/material.dart';

import '../app.dart';
import '../domain/rules.dart';
import '../storage/clinic_store.dart';
import '../ui/widgets.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _address = TextEditingController();
  String _currency = 'USD';
  String _specialty = 'all';
  bool _initialized = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialized) {
      final store = AppScope.of(context).store;
      _name.text = store.clinicName;
      _phone.text = store.clinicPhone;
      _address.text = store.clinicAddress;
      _currency = store.currency;
      _specialty = store.clinicSpecialty;
      _initialized = true;
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _address.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context).store;
    final canEdit = store.can('settings', 'edit');
    final theme = Theme.of(context);

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        SectionCard(
          title: 'إعدادات العيادة',
          subtitle: 'المعلومات الأساسية والعملة',
          actions: [
            if (canEdit)
              FilledButton.icon(
                onPressed: _save,
                icon: const Icon(Icons.save_outlined, size: 18),
                label: const Text('حفظ'),
              ),
          ],
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SmartTextField(label: 'اسم العيادة', controller: _name, enabled: canEdit, required: true),
              const SizedBox(height: 12),
              SmartTextField(label: 'الهاتف', controller: _phone, enabled: canEdit, kind: FieldKind.phone),
              const SizedBox(height: 12),
              SmartTextField(label: 'العنوان', controller: _address, enabled: canEdit),
              const SizedBox(height: 12),
              SmartSelect<String>(
                label: 'العملة',
                value: _currency,
                enabled: canEdit,
                items: MoneyRules.currencies.entries
                    .map((e) => DropdownMenuItem(value: e.key, child: Text('${e.value} (${e.key})')))
                    .toList(),
                onChanged: (v) => setState(() => _currency = v ?? 'USD'),
              ),
              const SizedBox(height: 12),
              SmartSelect<String>(
                label: 'التخصص الطبي المعتمد للعيادة',
                value: _specialty,
                enabled: canEdit,
                items: const [
                  DropdownMenuItem(value: 'dental', child: Text('عيادة طب وجراحة الأسنان فقط 🦷')),
                  DropdownMenuItem(value: 'orthopedics', child: Text('عيادة جراحة العظام والمفاصل فقط 🦴')),
                  DropdownMenuItem(value: 'all', child: Text('مجمع عيادات متعدد التخصصات (الأسنان + العظام) 🏥')),
                ],
                onChanged: (v) => setState(() => _specialty = v ?? 'all'),
              ),
              const SizedBox(height: 16),
              Text('معرف العيادة: ${store.clinicId}', style: theme.textTheme.bodySmall),
              Text('إصدار السياسة: ${store.policyVersion}', style: theme.textTheme.bodySmall),
            ],
          ),
        ),
        const SizedBox(height: 16),
        SectionCard(
          title: 'الكراسي والموارد',
          subtitle: '${store.chairs.length} كرسي',
          actions: [
            if (canEdit)
              OutlinedButton.icon(
                onPressed: () => _addChair(),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('إضافة كرسي'),
              ),
          ],
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final c in store.chairs)
                Chip(label: Text(c['name'] as String? ?? '')),
            ],
          ),
        ),
        const SizedBox(height: 16),
        SectionCard(
          title: 'حول النظام',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('CLINIT — نظام إدارة العيادات', style: theme.textTheme.titleSmall),
              const SizedBox(height: 4),
              Text('الإصدار 1.0.0 — Flutter + Dart', style: theme.textTheme.bodySmall),
              Text('تشفير SQLite per-device — مزامنة LAN مباشرة', style: theme.textTheme.bodySmall),
              Text('الجهاز: ${store.identity.name} (${store.identity.platform})', style: theme.textTheme.bodySmall),
            ],
          ),
        ),
      ],
    );
  }

  void _save() {
    final store = AppScope.of(context).store;
    try {
      store.updateClinicInfo(
        name: _name.text,
        currency: _currency,
        phone: _phone.text,
        address: _address.text,
        specialty: _specialty,
      );
      store.setActiveSpecialty(_specialty);
      showSnack(context, 'تم حفظ الإعدادات');
    } catch (e) {
      showSnack(context, describeError(e), error: true);
    }
  }

  Future<void> _addChair() async {
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => const _AddChairDialog(),
    );
    if (name != null && name.trim().isNotEmpty && mounted) {
      try {
        AppScope.of(context).store.addChair(name.trim());
        setState(() {});
      } catch (e) {
        if (mounted) showSnack(context, describeError(e), error: true);
      }
    }
  }
}

class _AddChairDialog extends StatefulWidget {
  const _AddChairDialog();

  @override
  State<_AddChairDialog> createState() => _AddChairDialogState();
}

class _AddChairDialogState extends State<_AddChairDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('إضافة كرسي'),
      content: SmartTextField(label: 'اسم الكرسي', controller: _controller, required: true),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
        FilledButton(
          onPressed: () => Navigator.pop(context, _controller.text.trim()),
          child: const Text('إضافة'),
        ),
      ],
    );
  }
}