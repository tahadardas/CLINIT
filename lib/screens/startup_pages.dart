import 'dart:async';

import 'package:flutter/material.dart';

import '../app.dart';
import '../domain/rules.dart';
import '../services/auth_service.dart';
import '../services/lan_discovery.dart';
import '../storage/clinic_store.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import '../ui/adaptive.dart';

/// First run: either provision a brand new encrypted clinic, or join an existing
/// one by owner-approved pairing. Nothing here writes patient data.
class FirstRunPage extends StatefulWidget {
  const FirstRunPage({super.key});

  @override
  State<FirstRunPage> createState() => _FirstRunPageState();
}

class _FirstRunPageState extends State<FirstRunPage> {
  int _mode = 0;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 32),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(color: t.sidebar, borderRadius: BorderRadius.circular(14)),
                        child: Icon(Icons.local_hospital_outlined, color: t.sidebarInk, size: 30),
                      ),
                      const SizedBox(width: 14),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('CLINIT', style: Theme.of(context).textTheme.headlineMedium),
                          Text(
                            'إدارة العيادات — محلية ومشفرة',
                            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: t.inkMuted),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 26),
                  SegmentedButton<int>(
                    segments: const [
                      ButtonSegment(value: 0, icon: Icon(Icons.add_business_outlined), label: Text('إنشاء عيادة جديدة')),
                      ButtonSegment(value: 1, icon: Icon(Icons.devices_other_outlined), label: Text('الانضمام إلى عيادة قائمة')),
                    ],
                    selected: {_mode},
                    onSelectionChanged: (s) => setState(() => _mode = s.first),
                  ),
                  const SizedBox(height: 20),
                  if (_mode == 0) const _CreateClinicForm() else const _JoinClinicForm(),
                  const SizedBox(height: 18),
                  SectionCard(
                    title: 'قبل أن تبدأ',
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _bullet(context, 'قاعدة البيانات مشفرة على هذا الجهاز، ومفتاحها محفوظ في مخزن أسرار النظام ولا يغادر الجهاز.'),
                        _bullet(context, 'لا يوجد خادم إلزامي: المزامنة تتم مباشرة بين أجهزة العيادة عبر الشبكة المحلية.'),
                        _bullet(context, 'النسخة الاحتياطية تُضغط وتُشفّر بعبارة استرداد تختارها أنت؛ فقدانها يعني فقدان النسخة.'),
                        _bullet(context, 'استخدم بيانات وهمية للتجربة، ولا تُدخل بيانات مرضى حقيقية قبل اكتمال اختبار الاستعادة.'),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _bullet(BuildContext context, String text) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Icon(Icons.check_circle_outline, size: 16, color: context.tokens.primary),
            ),
            const SizedBox(width: 8),
            Expanded(child: Text(text, style: Theme.of(context).textTheme.bodySmall)),
          ],
        ),
      );
}

class _CreateClinicForm extends StatefulWidget {
  const _CreateClinicForm();

  @override
  State<_CreateClinicForm> createState() => _CreateClinicFormState();
}

class _CreateClinicFormState extends State<_CreateClinicForm> {
  final _clinic = TextEditingController();
  final _owner = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  final _phone = TextEditingController();
  final _address = TextEditingController();
  String _currency = 'USD';
  String _specialty = 'dental';
  String _backupPolicy = 'daily_encrypted';
  bool _busy = false;
  String? _error;
  bool _obscure = true;

  @override
  void dispose() {
    for (final c in [_clinic, _owner, _password, _confirm, _phone, _address]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    final controller = AppScope.read(context);
    final weakness = PasswordService.validateStrength(_password.text);
    if (_clinic.text.trim().length < 3) {
      setState(() => _error = 'اسم العيادة يجب ألا يقل عن 3 أحرف');
      return;
    }
    if (_owner.text.trim().length < 3) {
      setState(() => _error = 'اسم الطبيب المالك يجب ألا يقل عن 3 أحرف');
      return;
    }
    if (weakness != null) {
      setState(() => _error = weakness);
      return;
    }
    if (_password.text != _confirm.text) {
      setState(() => _error = 'تأكيد كلمة المرور غير مطابق');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await controller.store.configureClinic(
        clinicName: _clinic.text.trim(),
        ownerName: _owner.text.trim(),
        password: _password.text,
        currency: _currency,
        phone: _phone.text.trim(),
        address: _address.text.trim(),
        specialty: _specialty,
        backupPolicy: _backupPolicy,
      );
      _password.clear();
      _confirm.clear();
      await controller.resumeSync();
    } catch (error) {
      if (mounted) setState(() => _error = describeError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final password = _password.text;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FormSection(
          title: 'بيانات العيادة',
          subtitle: 'تظهر في الفواتير والتقارير المطبوعة',
          children: [
            SmartTextField(label: 'اسم العيادة', controller: _clinic, required: true, hint: 'عيادة النور التخصصية'),
            SmartTextField(label: 'اسم الطبيب المالك', controller: _owner, required: true),
            SmartSelect<String>(
              label: 'التخصص الطبي الرئيسي',
              value: _specialty,
              required: true,
              items: const [
                DropdownMenuItem(value: 'dental', child: Text('طب وجراحة الأسنان (Dental) 🦷')),
                DropdownMenuItem(value: 'orthopedics', child: Text('جراحة العظام والمفاصل (Orthopedics) 🦴')),
                DropdownMenuItem(value: 'all', child: Text('مجمع عيادات متعدد التخصصات (Dental + Ortho) 🏥')),
                DropdownMenuItem(value: 'general', child: Text('طب عام وممارس عام (General Practice)')),
                DropdownMenuItem(value: 'pediatric', child: Text('طب الأطفال (Pediatrics)')),
                DropdownMenuItem(value: 'dermatology', child: Text('الجلدية والتجميل (Dermatology)')),
              ],
              onChanged: (v) => setState(() => _specialty = v ?? 'dental'),
            ),
            SmartSelect<String>(
              label: 'سياسة النسخ الاحتياطي',
              value: _backupPolicy,
              required: true,
              items: const [
                DropdownMenuItem(value: 'daily_encrypted', child: Text('يومي مشفر (موصى به)')),
                DropdownMenuItem(value: 'weekly_encrypted', child: Text('أسبوعي مشفر')),
                DropdownMenuItem(value: 'manual_only', child: Text('يدوي فقط عند الطلب')),
              ],
              onChanged: (v) => setState(() => _backupPolicy = v ?? 'daily_encrypted'),
            ),
            SmartTextField(label: 'هاتف العيادة', controller: _phone, kind: FieldKind.phone),
            SmartSelect<String>(
              label: 'العملة',
              value: _currency,
              required: true,
              items: MoneyRules.currencies.entries
                  .map((e) => DropdownMenuItem(value: e.key, child: Text('${e.value} (${e.key})')))
                  .toList(),
              onChanged: (v) => setState(() => _currency = v ?? 'USD'),
              helper: 'العملات ذات المنزلتين العشريتين فقط',
            ),
            SmartTextField(label: 'عنوان العيادة', controller: _address, kind: FieldKind.multiline, maxLines: 2),
          ],
        ),
        const SizedBox(height: 16),
        FormSection(
          title: 'حساب المالك',
          subtitle: 'صلاحيات كاملة على الأجهزة والصلاحيات والنسخ والترخيص',
          columns: 1,
          children: [
            SmartTextField(
              label: 'كلمة مرور المالك',
              controller: _password,
              kind: FieldKind.password,
              required: true,
              enabled: !_busy,
              obscureText: _obscure,
              suffix: IconButton(
                onPressed: () => setState(() => _obscure = !_obscure),
                icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined, size: 20),
                tooltip: _obscure ? 'إظهار' : 'إخفاء',
              ),
            ),
            SmartTextField(
              label: 'تأكيد كلمة المرور',
              controller: _confirm,
              kind: FieldKind.password,
              required: true,
              enabled: !_busy,
              onSubmitted: (_) => _submit(),
            ),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                _requirement(context, '12 حرفاً على الأقل', password.length >= PasswordService.minLength),
                _requirement(context, 'حرف واحد على الأقل', RegExp(r'[A-Za-z\u0600-\u06FF]').hasMatch(password)),
                _requirement(context, 'رقم واحد على الأقل', RegExp(r'\d').hasMatch(password)),
                _requirement(context, 'التأكيد مطابق', password.isNotEmpty && password == _confirm.text),
              ],
            ),
          ],
        ),
        if (_error != null) ...[
          const SizedBox(height: 14),
          _ErrorBanner(message: _error!),
        ],
        const SizedBox(height: 18),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: _busy ? null : _submit,
                icon: _busy
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.lock_outline),
                label: Text(_busy ? 'جارٍ إنشاء العيادة المشفرة…' : 'إنشاء العيادة وتشفيرها'),
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          'يتم توليد مفتاح تشفير عشوائي لهذا الجهاز، ولا يمكن فتح القاعدة على جهاز آخر إلا عبر استعادة نسخة احتياطية.',
          style: Theme.of(context).textTheme.bodySmall?.copyWith(color: t.inkMuted),
        ),
      ],
    );
  }

  Widget _requirement(BuildContext context, String label, bool met) {
    final t = context.tokens;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(met ? Icons.check_circle : Icons.radio_button_unchecked, size: 15, color: met ? t.success : t.inkMuted),
        const SizedBox(width: 5),
        Text(label, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: met ? t.success : t.inkMuted)),
      ],
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message});
  final String message;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: t.errorSoft,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: t.error.withValues(alpha: 0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.error_outline, size: 19, color: t.error),
          const SizedBox(width: 9),
          Expanded(child: Text(message, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: t.error))),
        ],
      ),
    );
  }
}

class _JoinClinicForm extends StatefulWidget {
  const _JoinClinicForm();

  @override
  State<_JoinClinicForm> createState() => _JoinClinicFormState();
}

class _JoinClinicFormState extends State<_JoinClinicForm> {
  final _host = TextEditingController();
  final _port = TextEditingController(text: '47620');
  LanDiscovery? _discovery;
  StreamSubscription<List<DiscoveredPeer>>? _subscription;
  List<DiscoveredPeer> _found = const [];
  bool _browsing = false;
  bool _busy = false;
  String? _error;
  String? _notice;
  DiscoveredPeer? _target;
  bool _pairingPending = false;

  @override
  void dispose() {
    _host.dispose();
    _port.dispose();
    unawaited(_stopBrowsing());
    super.dispose();
  }

  Future<void> _stopBrowsing() async {
    await _subscription?.cancel();
    _subscription = null;
    final discovery = _discovery;
    _discovery = null;
    if (discovery != null) await discovery.stop();
    if (mounted) setState(() => _browsing = false);
  }

  Future<void> _browse() async {
    final controller = AppScope.read(context);
    setState(() {
      _browsing = true;
      _error = null;
      _found = const [];
    });
    try {
      final discovery = LanDiscovery(
        deviceId: controller.store.identity.deviceId,
        alias: '',
        fingerprint: controller.store.identity.fingerprint,
        protocolVersion: ClinicStore.protocolVersion,
        port: 0,
        announceSelf: false,
      );
      _discovery = discovery;
      _subscription = discovery.peers.listen((peers) {
        if (mounted) setState(() => _found = peers);
      });
      await discovery.start();
      final peers = await discovery.browse(timeout: const Duration(seconds: 3));
      if (mounted) setState(() => _found = peers);
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = 'اكتشاف الشبكة غير متاح: ${describeError(error)}';
          _browsing = false;
        });
      }
    }
  }

  Future<void> _connect(String host, int port, {DiscoveredPeer? peer}) async {
    final controller = AppScope.read(context);
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
      _target = peer;
    });
    try {
      final result = await controller.sync.syncWith(host, port, expectedDeviceId: peer?.deviceId);
      if (!mounted) return;
      if (controller.store.configured) {
        await _stopBrowsing();
        await controller.resumeSync();
        if (!mounted) return;
        setState(() {
          _notice = 'تم استلام هوية العيادة والحسابات. سجّل الدخول بحسابك.';
          _pairingPending = false;
        });
        return;
      }
      if (result.pairingPending) {
        setState(() {
          _pairingPending = true;
          _notice = 'طلب الاقتران أُرسل. اعرض الرمز أدناه على مالك العيادة ليصادق عليه في شاشة الأجهزة.';
        });
        return;
      }
      final fingerprint = _fingerprintIn(result.error);
      if (fingerprint != null) {
        final confirmed = await _confirmFingerprint(
          alias: peer?.alias ?? 'الجهاز المقابل',
          host: host,
          port: port,
          fingerprint: fingerprint,
        );
        if (!mounted) return;
        if (confirmed) {
          final deviceId = (result.peerDeviceId.isNotEmpty ? result.peerDeviceId : null) ??
              _deviceIdForFingerprint(fingerprint) ??
              peer?.deviceId;
          if (deviceId == null || deviceId.isEmpty) {
            setState(() => _error = 'تعذر تحديد هوية الجهاز المقابل؛ أعد المحاولة');
            return;
          }
          controller.sync.confirmFingerprint(deviceId, fingerprint);
          await _connect(host, port, peer: peer);
          return;
        }
        setState(() => _error = 'أُلغي التحقق من البصمة؛ لم يتم الاتصال');
        return;
      }
      setState(() => _error = result.error.isEmpty ? 'تعذر الانضمام إلى العيادة' : result.error);
    } catch (error) {
      if (mounted) setState(() => _error = describeError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String? _deviceIdForFingerprint(String fingerprint) {
    for (final peer in AppScope.read(context).sync.peers) {
      if (peer.fingerprint == fingerprint) return peer.deviceId;
    }
    return null;
  }

  static final _fingerprintPattern = RegExp(r'([0-9A-F]{4}(?: [0-9A-F]{4}){3})\s*$');

  String? _fingerprintIn(String message) => _fingerprintPattern.firstMatch(message)?.group(1);

  Future<bool> _confirmFingerprint({
    required String alias,
    required String host,
    required int port,
    required String fingerprint,
  }) async {
    final t = context.tokens;
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('تحقق من بصمة الجهاز'),
        content: SizedBox(
          width: dialogWidth(context, max: 460),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('اطلب من مالك العيادة قراءة البصمة الظاهرة على جهازه، وطابقها حرفياً قبل المتابعة.'),
              const SizedBox(height: 14),
              Text('$alias — $host:$port', style: Theme.of(dialogContext).textTheme.bodySmall),
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(color: t.canvas, borderRadius: BorderRadius.circular(10), border: Border.all(color: t.border)),
                child: LtrText(fingerprint, selectable: true, style: Theme.of(dialogContext).textTheme.titleMedium),
              ),
              const SizedBox(height: 12),
              Text(
                'اسم الشبكة وعنوان IP ليسا دليل ثقة؛ البصمة وحدها هي المفتاح.',
                style: Theme.of(dialogContext).textTheme.bodySmall?.copyWith(color: t.warning),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('البصمة مطابقة')),
        ],
      ),
    );
    return result ?? false;
  }

  Future<void> _connectManual() async {
    final host = _host.text.trim();
    final port = int.tryParse(_port.text.trim());
    if (host.isEmpty) {
      setState(() => _error = 'أدخل عنوان الجهاز المضيف');
      return;
    }
    if (port == null || port < 1 || port > 65535) {
      setState(() => _error = 'منفذ غير صالح');
      return;
    }
    await _connect(host, port);
  }

  @override
  Widget build(BuildContext context) {
    final controller = AppScope.of(context);
    final t = context.tokens;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionCard(
          title: 'هذا الجهاز',
          subtitle: 'هويته مستقلة ومفتاحه لا يغادر الجهاز',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _kv(context, 'اسم الجهاز', controller.store.identity.name),
              _kv(context, 'المنصة', controller.store.identity.platform),
              _kv(context, 'بصمة المفتاح', controller.store.identity.fingerprint, mono: true),
            ],
          ),
        ),
        const SizedBox(height: 16),
        SectionCard(
          title: 'العثور على عيادة',
          subtitle: 'يجب أن تكون المزامنة مفعلة على الجهاز المضيف',
          actions: [
            OutlinedButton.icon(
              onPressed: _browsing || _busy ? null : _browse,
              icon: _browsing
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.wifi_find_outlined),
              label: Text(_browsing ? 'جارٍ البحث…' : 'ابحث في الشبكة'),
            ),
            if (_browsing)
              TextButton(onPressed: _busy ? null : _stopBrowsing, child: const Text('إيقاف')),
          ],
          child: _found.isEmpty
              ? EmptyState(
                  message: _browsing ? 'جارٍ الاستماع إلى إعلانات الأجهزة…' : 'لم يتم العثور على أجهزة بعد',
                  icon: Icons.lan_outlined,
                )
              : Column(
                  children: [
                    for (final peer in _found)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: ListTile(
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: BorderSide(color: t.border)),
                          tileColor: t.card,
                          leading: Icon(Icons.desktop_windows_outlined, color: t.primary),
                          title: Text(peer.alias.isEmpty ? 'عيادة بدون اسم' : peer.alias),
                          subtitle: LtrText('${peer.host}:${peer.port} · ${peer.fingerprint}', style: Theme.of(context).textTheme.bodySmall),
                          trailing: FilledButton(
                            onPressed: _busy ? null : () => _connect(peer.host, peer.port, peer: peer),
                            child: const Text('اقتران'),
                          ),
                        ),
                      ),
                  ],
                ),
        ),
        const SizedBox(height: 16),
        FormSection(
          title: 'اتصال يدوي',
          subtitle: 'بديل عندما يحجب الشبكةُ البثَّ المتعدد',
          children: [
            SmartTextField(label: 'عنوان الجهاز المضيف', controller: _host, required: true, hint: '192.168.1.20', enabled: !_busy),
            SmartTextField(label: 'المنفذ', controller: _port, kind: FieldKind.number, required: true, enabled: !_busy),
          ],
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: _busy ? null : _connectManual,
          icon: const Icon(Icons.link),
          label: const Text('اتصال بالعنوان اليدوي'),
          style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(46)),
        ),
        if (_pairingPending) ...[
          const SizedBox(height: 16),
          SectionCard(
            title: 'رمز الاقتران',
            subtitle: 'صالح لعشر دقائق؛ قارنه على شاشة المالك قبل الموافقة',
            child: Column(
              children: [
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(vertical: 18),
                  decoration: BoxDecoration(color: t.selection, borderRadius: BorderRadius.circular(12)),
                  child: Center(
                    child: LtrText(
                      controller.sync.pairingCode,
                      style: Theme.of(context).textTheme.displaySmall?.copyWith(letterSpacing: 10, color: t.primary),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                FilledButton.icon(
                  onPressed: _busy ? null : () => _retryPairing(),
                  icon: const Icon(Icons.refresh),
                  label: const Text('تحقق من موافقة المالك'),
                ),
              ],
            ),
          ),
        ],
        if (_notice != null) ...[
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: t.infoSoft, borderRadius: BorderRadius.circular(10)),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.info_outline, size: 19, color: t.info),
                const SizedBox(width: 9),
                Expanded(child: Text(_notice!, style: Theme.of(context).textTheme.bodySmall)),
              ],
            ),
          ),
        ],
        if (_error != null) ...[const SizedBox(height: 14), _ErrorBanner(message: _error!)],
      ],
    );
  }

  Future<void> _retryPairing() async {
    final target = _target;
    final host = target?.host ?? _host.text.trim();
    final port = target?.port ?? int.tryParse(_port.text.trim()) ?? 47620;
    if (host.isEmpty) {
      setState(() => _error = 'أعد الاتصال بالجهاز المضيف');
      return;
    }
    await _connect(host, port, peer: target);
  }

  Widget _kv(BuildContext context, String label, String value, {bool mono = false}) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(width: fieldWidth(context, 120), child: Text(label, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: context.tokens.inkMuted))),
            Expanded(child: mono ? LtrText(value, selectable: true) : Text(value)),
          ],
        ),
      );
}

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _password = TextEditingController();
  String? _userId;
  bool _busy = false;
  bool _obscure = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    final candidates = AppScope.read(context).store.loginCandidates;
    _userId = candidates.isEmpty ? null : candidates.first.id;
  }

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final userId = _userId;
    if (userId == null) {
      setState(() => _error = 'لا توجد حسابات نشطة على هذا الجهاز');
      return;
    }
    if (_password.text.isEmpty) {
      setState(() => _error = 'أدخل كلمة المرور');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await AppScope.read(context).signIn(userId, _password.text);
      _password.clear();
    } catch (error) {
      if (mounted) setState(() => _error = describeError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = AppScope.of(context);
    final store = controller.store;
    final t = context.tokens;
    final candidates = store.loginCandidates;
    final device = store.deviceById(store.identity.deviceId);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 470),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Icon(Icons.health_and_safety_outlined, size: 46, color: t.primary),
                  const SizedBox(height: 12),
                  Text(store.clinicName, textAlign: TextAlign.center, style: Theme.of(context).textTheme.headlineSmall),
                  const SizedBox(height: 4),
                  Text(
                    'تسجيل الدخول إلى الجهاز المحلي',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(color: t.inkMuted),
                  ),
                  const SizedBox(height: 24),
                  SectionCard(
                    title: 'الحساب',
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SmartSelect<String>(
                          label: 'المستخدم',
                          value: candidates.any((c) => c.id == _userId) ? _userId : null,
                          required: true,
                          enabled: !_busy,
                          items: candidates
                              .map((c) => DropdownMenuItem(value: c.id, child: Text('${c.name} — ${roleLabels[c.role] ?? c.role}')))
                              .toList(),
                          onChanged: (v) => setState(() {
                            _userId = v;
                            _error = null;
                          }),
                          emptyLabel: 'لا توجد حسابات نشطة',
                        ),
                        const SizedBox(height: 14),
                        SmartTextField(
                          label: 'كلمة المرور',
                          controller: _password,
                          kind: FieldKind.password,
                          required: true,
                          enabled: !_busy,
                          obscureText: _obscure,
                          onSubmitted: (_) => _submit(),
                          suffix: IconButton(
                            onPressed: () => setState(() => _obscure = !_obscure),
                            icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined, size: 20),
                            tooltip: _obscure ? 'إظهار' : 'إخفاء',
                          ),
                        ),
                        if (_error != null) ...[const SizedBox(height: 14), _ErrorBanner(message: _error!)],
                        const SizedBox(height: 18),
                        FilledButton.icon(
                          onPressed: _busy || candidates.isEmpty ? null : _submit,
                          icon: _busy
                              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                              : const Icon(Icons.login),
                          label: Text(_busy ? 'جارٍ التحقق…' : 'دخول'),
                          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          'بعد ${PasswordService.maxFailedAttempts} محاولات فاشلة يُقفل الحساب ${PasswordService.lockoutMinutes} دقيقة.',
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(color: t.inkMuted),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  SectionCard(
                    title: 'حالة الجهاز',
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _row(context, Icons.badge_outlined, store.identity.name),
                        _row(
                          context,
                          device?.isActive ?? false ? Icons.verified_user_outlined : Icons.gpp_maybe_outlined,
                          device == null ? 'غير مسجل في العيادة' : device.statusLabel,
                        ),
                        _row(
                          context,
                          store.syncEnabled ? Icons.sync_outlined : Icons.sync_disabled_outlined,
                          store.syncEnabled ? 'المزامنة مفعلة' : 'المزامنة معطلة',
                        ),
                        if (store.licenseEvaluation != null && !store.licenseEvaluation!.isValid)
                          _row(context, Icons.workspace_premium_outlined, 'الترخيص يحتاج مراجعة'),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _row(BuildContext context, IconData icon, String text) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(
          children: [
            Icon(icon, size: 17, color: context.tokens.inkMuted),
            const SizedBox(width: 8),
            Expanded(child: Text(text, style: Theme.of(context).textTheme.bodySmall)),
          ],
        ),
      );
}