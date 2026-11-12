import 'package:flutter/material.dart';

import '../app.dart';
import '../services/auth_service.dart';
import '../storage/clinic_store.dart';
import '../ui/routes.dart';
import '../ui/sync_status.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import '../ui/adaptive.dart';

/// Medical Premium shell: petrol navigation on the right, canvas content, and a
/// persistent replication/commit banner. Menu visibility is derived from the same
/// permission keys the DAO enforces.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  final _scaffoldKey = GlobalKey<ScaffoldState>();

  void _go(String id) {
    AppScope.read(context).openRoute(id);
    if (_scaffoldKey.currentState?.isDrawerOpen ?? false) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final controller = AppScope.of(context);
    final routes = visibleRoutes(controller);
    if (routes.isEmpty) {
      return Scaffold(
        body: ErrorView(
          title: 'لا توجد شاشات مصرح بها',
          message: 'حسابك لا يملك صلاحية عرض أي قسم. راجع مالك العيادة لضبط الصلاحيات.',
        ),
      );
    }
    final active = routes.firstWhere((r) => r.id == controller.routeId, orElse: () => routes.first);
    final wide = context.isWide;
    final rail = !wide && context.isTablet;

    final sidebar = _Sidebar(
      routes: routes,
      activeId: active.id,
      onSelect: _go,
      compact: rail,
    );

    return Scaffold(
      key: _scaffoldKey,
      drawer: wide || rail ? null : Drawer(width: 272, child: sidebar),
      body: SafeArea(
        child: Row(
          children: [
            if (wide) SizedBox(width: fieldWidth(context, 264), child: sidebar),
            if (rail) SizedBox(width: fieldWidth(context, 78), child: sidebar),
            Expanded(
              child: Column(
                children: [
                  _TopBar(
                    title: active.title,
                    showMenu: !wide && !rail,
                    onMenu: () => _scaffoldKey.currentState?.openDrawer(),
                  ),
                  const _AlertBanners(),
                  Expanded(
                    child: ColoredBox(
                      color: context.tokens.canvas,
                      child: KeyedSubtree(key: ValueKey(active.id), child: active.builder(context)),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Sidebar extends StatelessWidget {
  const _Sidebar({required this.routes, required this.activeId, required this.onSelect, this.compact = false});

  final List<ClinicRoute> routes;
  final String activeId;
  final ValueChanged<String> onSelect;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final controller = AppScope.of(context);
    final t = context.tokens;
    final store = controller.store;
    return ColoredBox(
      color: t.sidebar,
      child: Column(
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(compact ? 10 : 18, 18, compact ? 10 : 18, 14),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(color: t.sidebarSelected, borderRadius: BorderRadius.circular(10)),
                  child: Icon(Icons.local_hospital_outlined, color: t.sidebarInk, size: 22),
                ),
                if (!compact) ...[
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('CLINIT', style: Theme.of(context).textTheme.titleMedium?.copyWith(color: t.sidebarInk)),
                        Text(
                          store.clinicName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(color: t.sidebarMuted),
                        ),
                        const SizedBox(height: 3),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                          decoration: BoxDecoration(
                            color: t.sidebarSelected.withValues(alpha: 0.6),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            store.activeSpecialty == 'dental'
                                ? 'عيادة الأسنان 🦷'
                                : (store.activeSpecialty == 'orthopedics'
                                    ? 'عيادة العظام 🦴'
                                    : 'مجمع العيادات 🏥'),
                            style: TextStyle(
                              color: t.sidebarInk,
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
          Divider(height: 1, color: t.sidebarInk.withValues(alpha: 0.12)),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
              children: [
                for (final group in routeGroups)
                  if (routes.any((r) => r.group == group)) ...[
                    if (!compact)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(10, 12, 10, 6),
                        child: Text(
                          group,
                          style: Theme.of(context).textTheme.labelSmall?.copyWith(color: t.sidebarMuted, letterSpacing: 0.4),
                        ),
                      )
                    else
                      const SizedBox(height: 10),
                    for (final route in routes.where((r) => r.group == group))
                      _SidebarItem(
                        route: route,
                        selected: route.id == activeId,
                        compact: compact,
                        badge: route.badge?.call(controller) ?? 0,
                        onTap: () => onSelect(route.id),
                      ),
                  ],
              ],
            ),
          ),
          Divider(height: 1, color: t.sidebarInk.withValues(alpha: 0.12)),
          Padding(
            padding: EdgeInsets.all(compact ? 8 : 14),
            child: compact
                ? Tooltip(
                    message: '${store.currentUser?.name ?? ''} — ${store.currentUser?.roleLabel ?? ''}',
                    child: Icon(Icons.account_circle_outlined, color: t.sidebarMuted, size: 26),
                  )
                : Row(
                    children: [
                      Icon(Icons.account_circle_outlined, color: t.sidebarMuted, size: 28),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              store.currentUser?.name ?? '',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: t.sidebarInk),
                            ),
                            Text(
                              store.currentUser?.roleLabel ?? '',
                              style: Theme.of(context).textTheme.labelSmall?.copyWith(color: t.sidebarMuted),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

class _SidebarItem extends StatelessWidget {
  const _SidebarItem({
    required this.route,
    required this.selected,
    required this.compact,
    required this.badge,
    required this.onTap,
  });

  final ClinicRoute route;
  final bool selected;
  final bool compact;
  final int badge;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final ink = selected ? t.sidebarInk : t.sidebarMuted;
    final item = Material(
      color: selected ? t.sidebarSelected : Colors.transparent,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Container(
          height: 44,
          padding: EdgeInsets.symmetric(horizontal: compact ? 0 : 12),
          alignment: compact ? Alignment.center : Alignment.centerRight,
          child: compact
              ? Icon(route.icon, size: 22, color: ink)
              : Row(
                  children: [
                    Icon(route.icon, size: 20, color: ink),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Text(
                        route.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              color: ink,
                              fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                            ),
                      ),
                    ),
                    if (badge > 0)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(color: t.primary, borderRadius: BorderRadius.circular(20)),
                        child: Text(
                          '$badge',
                          style: Theme.of(context).textTheme.labelSmall?.copyWith(color: t.onPrimary),
                        ),
                      ),
                  ],
                ),
        ),
      ),
    );
    if (!compact) return Padding(padding: const EdgeInsets.only(bottom: 2), child: item);
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Tooltip(message: route.title, child: item),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({required this.title, required this.showMenu, required this.onMenu});

  final String title;
  final bool showMenu;
  final VoidCallback onMenu;

  @override
  Widget build(BuildContext context) {
    final controller = AppScope.of(context);
    final t = context.tokens;
    final user = controller.store.currentUser;
    return Container(
      constraints: const BoxConstraints(minHeight: 64),
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: t.card,
        border: Border(bottom: BorderSide(color: t.border)),
      ),
      child: Row(
        children: [
          if (showMenu)
            IconButton(onPressed: onMenu, icon: const Icon(Icons.menu), tooltip: 'القائمة'),
          if (showMenu) const SizedBox(width: 4),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleMedium),
                Text(
                  '${controller.store.clinicName} · ${user?.roleLabel ?? ''}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(color: t.inkMuted),
                ),
              ],
            ),
          ),
          if (!showMenu && controller.activePatient != null) ...[
            const SizedBox(width: 8),
            Flexible(
              child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: const Color(0xFF0F766E).withValues(alpha: 0.1),
                border: Border.all(color: const Color(0xFF0F766E).withValues(alpha: 0.3)),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.person, size: 16, color: Color(0xFF0F766E)),
                  const SizedBox(width: 6),
                  Text(
                    '${controller.activePatient!.name} (${controller.activePatient!.mrn})',
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF0F766E)),
                  ),
                  const SizedBox(width: 4),
                  InkWell(
                    onTap: () => controller.setActivePatient(null),
                    child: const Icon(Icons.close, size: 14, color: Color(0xFF0F766E)),
                  ),
                ],
              ),
            ),
            ),
            ),
          ],
          if (!showMenu) ...[
            const SizedBox(width: 8),
            Flexible(child: FittedBox(fit: BoxFit.scaleDown, child: _SpecialtySelector(controller: controller))),
          ],
          const SizedBox(width: 8),
          Flexible(
            flex: 2,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerEnd,
              child: const SyncStatus(compact: true),
            ),
          ),
          const SizedBox(width: 4),
          if (!showMenu)
            IconButton(
              onPressed: () => controller.setThemeMode(
                controller.themeMode == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark,
              ),
              icon: Icon(controller.themeMode == ThemeMode.dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined),
              tooltip: controller.themeMode == ThemeMode.dark ? 'الوضع الفاتح' : 'الوضع الداكن',
            ),
          PopupMenuButton<String>(
            tooltip: 'الحساب',
            icon: Icon(Icons.account_circle_outlined, color: t.primary),
            onSelected: (value) => _onSelected(context, value),
            itemBuilder: (context) => [
              PopupMenuItem(
                enabled: false,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(user?.name ?? '', style: Theme.of(context).textTheme.bodyMedium),
                    Text(user?.roleLabel ?? '', style: Theme.of(context).textTheme.labelSmall),
                  ],
                ),
              ),
              const PopupMenuDivider(),
              const PopupMenuItem(value: 'password', child: Text('تغيير كلمة المرور')),
              if (showMenu)
                PopupMenuItem(
                  value: 'theme_toggle',
                  child: Text(controller.themeMode == ThemeMode.dark ? 'الوضع الفاتح' : 'الوضع الداكن'),
                ),
              const PopupMenuItem(value: 'theme_system', child: Text('مظهر النظام')),
              const PopupMenuDivider(),
              const PopupMenuItem(value: 'logout', child: Text('تسجيل الخروج')),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _onSelected(BuildContext context, String value) async {
    final controller = AppScope.read(context);
    switch (value) {
      case 'password':
        await showDialog<void>(context: context, builder: (_) => const _ChangePasswordDialog());
      case 'theme_toggle':
        controller.setThemeMode(controller.themeMode == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark);
      case 'theme_system':
        controller.setThemeMode(ThemeMode.system);
      case 'logout':
        final confirmed = await confirmAction(
          context,
          title: 'تسجيل الخروج',
          message: 'سيتم إنهاء الجلسة على هذا الجهاز. تبقى البيانات مشفرة ومحفوظة محلياً.',
          confirmLabel: 'خروج',
        );
        if (confirmed) controller.signOut();
    }
  }
}

class _SpecialtySelector extends StatelessWidget {
  const _SpecialtySelector({required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final store = controller.store;
    final active = store.activeSpecialty;

    final (label, icon, color) = switch (active) {
      'dental' => ('عيادة الأسنان', Icons.medical_services_outlined, const Color(0xFF0F766E)),
      'orthopedics' => ('عيادة العظام', Icons.accessibility_new_rounded, const Color(0xFF164E63)),
      _ => ('مجمع العيادات', Icons.local_hospital_outlined, const Color(0xFF0284C7)),
    };

    final isCompact = !context.isWide && !context.isTablet;

    return PopupMenuButton<String>(
      tooltip: 'تبديل قسم / تخصص العيادة',
      initialValue: active,
      onSelected: (val) {
        store.setActiveSpecialty(val);
        if (val == 'orthopedics') {
          controller.openRoute('/orthopedics');
        } else if (val == 'dental') {
          controller.openRoute('/dental');
        }
      },
      itemBuilder: (context) => [
        const PopupMenuItem(
          enabled: false,
          child: Text(
            'اختيار قسم العيادة النشط',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
          ),
        ),
        const PopupMenuDivider(),
        PopupMenuItem(
          value: 'dental',
          child: Row(
            children: [
              const Icon(Icons.medical_services_outlined, color: Color(0xFF0F766E), size: 18),
              const SizedBox(width: 8),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('عيادة طب وجراحة الأسنان 🦷', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                    Text('مخطط الأسنان، المعالجات، ومخابر الأسنان', style: TextStyle(fontSize: 11, color: Colors.grey)),
                  ],
                ),
              ),
              if (active == 'dental')
                const Icon(Icons.check_circle, color: Color(0xFF0F766E), size: 16),
            ],
          ),
        ),
        PopupMenuItem(
          value: 'orthopedics',
          child: Row(
            children: [
              const Icon(Icons.accessibility_new_rounded, color: Color(0xFF164E63), size: 18),
              const SizedBox(width: 8),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('عيادة جراحة العظام والمفاصل 🦴', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                    Text('المخطط الهيكلي، تشخيص الكسور، والعمليات', style: TextStyle(fontSize: 11, color: Colors.grey)),
                  ],
                ),
              ),
              if (active == 'orthopedics')
                const Icon(Icons.check_circle, color: Color(0xFF164E63), size: 16),
            ],
          ),
        ),
        PopupMenuItem(
          value: 'all',
          child: Row(
            children: [
              const Icon(Icons.local_hospital_outlined, color: Color(0xFF0284C7), size: 18),
              const SizedBox(width: 8),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('مجمع عيادات (كافة الأقسام) 🏥', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                    Text('عرض عيادة الأسنان وعيادة العظام معاً', style: TextStyle(fontSize: 11, color: Colors.grey)),
                  ],
                ),
              ),
              if (active == 'all' || active == 'multi')
                const Icon(Icons.check_circle, color: Color(0xFF0284C7), size: 16),
            ],
          ),
        ),
      ],
      child: isCompact
          ? Container(
              padding: const EdgeInsets.all(7),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: color.withValues(alpha: 0.35)),
              ),
              child: Icon(icon, color: color, size: 18),
            )
          : Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: color.withValues(alpha: 0.35)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, color: color, size: 16),
                  const SizedBox(width: 6),
                  Text(
                    label,
                    style: TextStyle(
                      color: color,
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(Icons.arrow_drop_down, color: color, size: 18),
                ],
              ),
            ),
    );
  }
}

class _AlertBanners extends StatelessWidget {
  const _AlertBanners();

  @override
  Widget build(BuildContext context) {
    final controller = AppScope.of(context);
    final store = controller.store;
    final banners = <Widget>[];

    if (!store.isCommitAuthority && store.pendingCommitCount > 0) {
      banners.add(_banner(
        context,
        tone: StatusTone.warning,
        icon: Icons.hourglass_top_outlined,
        message: '${store.pendingCommitCount} عملية مالية أو حجز بانتظار اعتماد المنسق. لا تعتبر معتمدة حتى يصل التأكيد.',
      ));
    }
    if (controller.sync.conflictCount > 0) {
      banners.add(_banner(
        context,
        tone: StatusTone.error,
        icon: Icons.call_split_outlined,
        message: '${controller.sync.conflictCount} تعارض مزامنة مفتوح يحتاج قراراً من المالك.',
        action: TextButton(onPressed: () => showSyncPanel(context), child: const Text('مراجعة')),
      ));
    }
    final device = store.deviceById(store.identity.deviceId);
    if (store.configured && device != null && !device.isActive) {
      banners.add(_banner(
        context,
        tone: StatusTone.warning,
        icon: Icons.gpp_maybe_outlined,
        message: 'هذا الجهاز ${device.statusLabel}؛ المزامنة مقيدة حتى يعتمده المالك.',
      ));
    }
    final evaluation = store.licenseEvaluation;
    if (evaluation != null && !evaluation.isValid) {
      banners.add(_banner(
        context,
        tone: StatusTone.warning,
        icon: Icons.workspace_premium_outlined,
        message: 'الترخيص ${evaluation.stateLabel}. راجع شاشة الترخيص قبل إضافة مستخدمين أو أجهزة.',
      ));
    }
    if (banners.isEmpty) return const SizedBox.shrink();
    return Column(children: [for (final b in banners) b]);
  }

  Widget _banner(
    BuildContext context, {
    required StatusTone tone,
    required IconData icon,
    required String message,
    Widget? action,
  }) {
    final t = context.tokens;
    final color = switch (tone) {
      StatusTone.error => t.error,
      StatusTone.warning => t.warning,
      _ => t.info,
    };
    final background = switch (tone) {
      StatusTone.error => t.errorSoft,
      StatusTone.warning => t.warningSoft,
      _ => t.infoSoft,
    };
    return Container(
      width: double.infinity,
      color: background,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
      child: Row(
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 9),
          Expanded(child: Text(message, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: t.ink))),
          ?action,
        ],
      ),
    );
  }
}

class _ChangePasswordDialog extends StatefulWidget {
  const _ChangePasswordDialog();

  @override
  State<_ChangePasswordDialog> createState() => _ChangePasswordDialogState();
}

class _ChangePasswordDialogState extends State<_ChangePasswordDialog> {
  final _current = TextEditingController();
  final _next = TextEditingController();
  final _confirm = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final weakness = PasswordService.validateStrength(_next.text);
    if (weakness != null) {
      setState(() => _error = weakness);
      return;
    }
    if (_next.text != _confirm.text) {
      setState(() => _error = 'تأكيد كلمة المرور غير مطابق');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await AppScope.read(context).store.changeOwnPassword(_current.text, _next.text);
      if (!mounted) return;
      showSnack(context, 'تم تغيير كلمة المرور');
      Navigator.pop(context);
    } catch (error) {
      if (mounted) setState(() => _error = describeError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('تغيير كلمة المرور'),
      content: SizedBox(
        width: dialogWidth(context, max: 440),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SmartTextField(label: 'كلمة المرور الحالية', controller: _current, kind: FieldKind.password, required: true, enabled: !_busy),
              const SizedBox(height: 12),
              SmartTextField(label: 'كلمة المرور الجديدة', controller: _next, kind: FieldKind.password, required: true, enabled: !_busy),
              const SizedBox(height: 12),
              SmartTextField(
                label: 'تأكيد كلمة المرور',
                controller: _confirm,
                kind: FieldKind.password,
                required: true,
                enabled: !_busy,
                onSubmitted: (_) => _submit(),
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(_error!, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: context.tokens.error)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.pop(context), child: const Text('إلغاء')),
        FilledButton(onPressed: _busy ? null : _submit, child: Text(_busy ? 'جارٍ الحفظ…' : 'حفظ')),
      ],
    );
  }
}