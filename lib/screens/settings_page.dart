import 'package:flutter/material.dart';

import '../app.dart';
import '../domain/rules.dart';
import '../storage/clinic_store.dart';
import '../ui/widgets.dart';
import '../ui/adaptive.dart';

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
              if (_currency != store.currency) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEF3C7),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFFF59E0B)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.currency_exchange, color: Color(0xFFB45309), size: 22),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'تنبيه تغيير العملة من ${store.currency} إلى $_currency',
                              style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF92400E), fontSize: 13),
                            ),
                            const SizedBox(height: 2),
                            const Text(
                              'سيُطلب منك إدخال سعر الصرف عند الحفظ لتحويل كافة الفواتير والدفعات والمصاريف السابقة دون خطأ أو تشويه للمبالغ.',
                              style: TextStyle(color: Color(0xFF78350F), fontSize: 11),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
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

  Future<void> _save() async {
    final store = AppScope.of(context).store;
    final currentCurrency = store.currency;
    final isChangingCurrency = _currency != currentCurrency;

    double? factor;
    String? explanation;

    if (isChangingCurrency) {
      final result = await showDialog<_CurrencyExchangeResult>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _CurrencyExchangeDialog(
          fromCurrency: currentCurrency,
          toCurrency: _currency,
        ),
      );

      if (result == null) {
        // User cancelled exchange rate dialog; revert selection
        setState(() => _currency = currentCurrency);
        if (mounted) {
          showSnack(context, 'تم إلغاء تغيير العملة لعدم تحديد سعر الصرف');
        }
        return;
      }

      factor = result.conversionFactor;
      explanation = result.explanation;
    }

    try {
      store.updateClinicInfo(
        name: _name.text,
        currency: _currency,
        conversionFactor: factor,
        exchangeRateExplanation: explanation,
        phone: _phone.text,
        address: _address.text,
        specialty: _specialty,
      );
      store.setActiveSpecialty(_specialty);
      if (mounted) {
        showSnack(
          context,
          isChangingCurrency
              ? 'تم تغيير العملة إلى $_currency وتحويل كافة السجلات المالية بنجاح!'
              : 'تم حفظ الإعدادات',
        );
      }
    } catch (e) {
      if (mounted) {
        showSnack(context, describeError(e), error: true);
      }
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

class _CurrencyExchangeResult {
  final double conversionFactor;
  final String explanation;
  const _CurrencyExchangeResult({
    required this.conversionFactor,
    required this.explanation,
  });
}

class _CurrencyExchangeDialog extends StatefulWidget {
  const _CurrencyExchangeDialog({
    required this.fromCurrency,
    required this.toCurrency,
  });

  final String fromCurrency;
  final String toCurrency;

  @override
  State<_CurrencyExchangeDialog> createState() => _CurrencyExchangeDialogState();
}

class _CurrencyExchangeDialogState extends State<_CurrencyExchangeDialog> {
  // 0: 1 toCurrency = X fromCurrency (e.g. 1 USD = 15000 SYP -> factor = 1 / 15000)
  // 1: 1 fromCurrency = X toCurrency (e.g. 1 EUR = 1.08 USD -> factor = 1.08)
  int _direction = 0;
  final _rate = TextEditingController();
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.toCurrency == 'USD' && widget.fromCurrency == 'SYP') {
      _direction = 0;
      _rate.text = '15000';
    } else if (widget.toCurrency == 'SYP' && widget.fromCurrency == 'USD') {
      _direction = 0;
      _rate.text = '15000';
    } else {
      _direction = 0;
      _rate.text = '1';
    }
  }

  @override
  void dispose() {
    _rate.dispose();
    super.dispose();
  }

  double? get _factor {
    final text = _rate.text.trim().replaceAll(',', '');
    final rate = double.tryParse(text);
    if (rate == null || rate <= 0) return null;
    return _direction == 0 ? (1.0 / rate) : rate;
  }

  String _formatExplanation() {
    final text = _rate.text.trim();
    if (_direction == 0) {
      return '1 ${widget.toCurrency} = $text ${widget.fromCurrency}';
    } else {
      return '1 ${widget.fromCurrency} = $text ${widget.toCurrency}';
    }
  }

  void _submit() {
    final factor = _factor;
    if (factor == null) {
      setState(() => _error = 'يرجى إدخال سعر صرف صالح أكبر من الصفر');
      return;
    }
    Navigator.of(context).pop(_CurrencyExchangeResult(
      conversionFactor: factor,
      explanation: _formatExplanation(),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final factor = _factor;
    final fromLabel = MoneyRules.currencyLabel(widget.fromCurrency);
    final toLabel = MoneyRules.currencyLabel(widget.toCurrency);

    return AlertDialog(
      title: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: const Color(0xFF0F766E).withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(Icons.currency_exchange, color: Color(0xFF0F766E), size: 24),
          ),
          const SizedBox(width: 12),
          const Expanded(
            child: Text(
              'تحديد سعر الصرف لتحويل عملة العيادة',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: dialogWidth(context, max: 480),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFFEF3C7),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFF59E0B)),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.warning_amber_rounded, color: Color(0xFFD97706), size: 22),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'أنت بصدد تغيير العملة من $fromLabel (${widget.fromCurrency}) إلى $toLabel (${widget.toCurrency}).\nلحماية السجلات المالية، سيتم تحويل كافة المبالغ السابقة (فواتير، دفعات، مصاريف، وأسعار الخدمات) آلياً بسعر الصرف المحدد.',
                        style: const TextStyle(fontSize: 12, color: Color(0xFF92400E), height: 1.4),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                'صيغة إدخال سعر الصرف:',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
              ),
              const SizedBox(height: 8),
              InkWell(
                onTap: () => setState(() {
                  _direction = 0;
                  _error = null;
                }),
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: _direction == 0 ? const Color(0xFF0F766E).withValues(alpha: 0.08) : Colors.transparent,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: _direction == 0 ? const Color(0xFF0F766E) : const Color(0xFFE2E8F0),
                      width: _direction == 0 ? 1.5 : 1,
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        _direction == 0 ? Icons.radio_button_checked : Icons.radio_button_off,
                        color: _direction == 0 ? const Color(0xFF0F766E) : const Color(0xFF94A3B8),
                        size: 20,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '1 ${widget.toCurrency} = [سعر الصرف] ${widget.fromCurrency}',
                              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                            ),
                            Text(
                              'مثال شائع: 1 ${widget.toCurrency} يعادل كذا من ${widget.fromCurrency}',
                              style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
              InkWell(
                onTap: () => setState(() {
                  _direction = 1;
                  _error = null;
                }),
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: _direction == 1 ? const Color(0xFF0F766E).withValues(alpha: 0.08) : Colors.transparent,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: _direction == 1 ? const Color(0xFF0F766E) : const Color(0xFFE2E8F0),
                      width: _direction == 1 ? 1.5 : 1,
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        _direction == 1 ? Icons.radio_button_checked : Icons.radio_button_off,
                        color: _direction == 1 ? const Color(0xFF0F766E) : const Color(0xFF94A3B8),
                        size: 20,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '1 ${widget.fromCurrency} = [سعر الصرف] ${widget.toCurrency}',
                              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                            ),
                            Text(
                              'مثال: 1 ${widget.fromCurrency} يعادل كذا من ${widget.toCurrency}',
                              style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _rate,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: _direction == 0
                      ? 'كم ${widget.fromCurrency} يعادل 1 ${widget.toCurrency}؟ *'
                      : 'كم ${widget.toCurrency} يعادل 1 ${widget.fromCurrency}؟ *',
                  hintText: 'مثال: 15000',
                  prefixIcon: const Icon(Icons.price_change_outlined),
                  errorText: _error,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                ),
                onChanged: (_) => setState(() => _error = null),
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFCBD5E1)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Row(
                      children: [
                        Icon(Icons.preview_outlined, size: 16, color: Color(0xFF475569)),
                        SizedBox(width: 6),
                        Text(
                          'معاينة حية لتحويل المبالغ:',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF334155)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    if (factor != null) ...[
                      Text(
                        '• مبلغ 100,000 ${widget.fromCurrency} سيصبح: ${MoneyRules.format((10000000 * factor).round(), currency: widget.toCurrency)}',
                        style: const TextStyle(fontSize: 12, color: Color(0xFF0F766E), fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '• مبلغ 500,000 ${widget.fromCurrency} سيصبح: ${MoneyRules.format((50000000 * factor).round(), currency: widget.toCurrency)}',
                        style: const TextStyle(fontSize: 12, color: Color(0xFF0F766E), fontWeight: FontWeight.bold),
                      ),
                    ] else
                      const Text(
                        'أدخل رقم سعر صرف صالح لعرض المعاينة.',
                        style: TextStyle(fontSize: 11, color: Color(0xFF94A3B8)),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(null),
          child: const Text('إلغاء'),
        ),
        FilledButton.icon(
          onPressed: _submit,
          icon: const Icon(Icons.check_circle_outline, size: 18),
          label: const Text('تأكيد التحويل واعتماد سعر الصرف 💱'),
        ),
      ],
    );
  }
}
