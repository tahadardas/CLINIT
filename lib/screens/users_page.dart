import 'package:flutter/material.dart';

import '../app.dart';
import '../domain/models.dart';
import '../domain/rules.dart';
import '../storage/clinic_store.dart';
import '../ui/widgets.dart';
import '../ui/adaptive.dart';

class UsersPage extends StatefulWidget {
  const UsersPage({super.key});

  @override
  State<UsersPage> createState() => _UsersPageState();
}

class _UsersPageState extends State<UsersPage> {
  final _search = TextEditingController();
  String _roleFilter = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context).store;
    final all = store.users;
    final rows = all.where((u) {
      if (_roleFilter.isNotEmpty && u.role != _roleFilter) return false;
      if (_search.text.isNotEmpty && !u.name.contains(_search.text.trim())) return false;
      return true;
    }).toList();

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        SectionCard(
          title: 'إدارة المستخدمين',
          subtitle: '${all.length} مستخدم — الأدوار والصلاحيات',
          actions: [
            if (store.can('users', 'edit'))
              FilledButton.icon(
                onPressed: () => _showCreateDialog(context),
                icon: const Icon(Icons.person_add_alt_1, size: 18),
                label: const Text('مستخدم جديد'),
              ),
          ],
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: SmartTextField(
                      label: 'بحث بالاسم',
                      controller: _search,
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  const SizedBox(width: 12),
                  SizedBox(
                    width: fieldWidth(context, 160),
                    child: SmartSelect<String>(
                      label: 'الدور',
                      value: _roleFilter.isEmpty ? null : _roleFilter,
                      items: [
                        const DropdownMenuItem(value: '', child: Text('الكل')),
                        for (final e in roleLabels.entries)
                          DropdownMenuItem(value: e.key, child: Text(e.value)),
                      ],
                      onChanged: (v) => setState(() => _roleFilter = v ?? ''),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              if (rows.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 24),
                  child: Center(child: Text('لا يوجد مستخدمون مطابقون')),
                )
              else
                DataGrid<User>(
                  columns: [
                    GridColumn(label: 'الاسم', cell: (_, u) => Text(u.name, style: const TextStyle(fontWeight: FontWeight.w600))),
                    GridColumn(label: 'الدور', cell: (_, u) => Text(roleLabels[u.role] ?? u.role)),
                    GridColumn(label: 'التخصص', cell: (_, u) => Text(u.specialty.isEmpty ? '—' : u.specialty)),
                    GridColumn(label: 'الحالة', cell: (_, u) => FittedBox(
                      fit: BoxFit.scaleDown,
                      child: StatusChip(u.active ? 'نشط' : 'موقوف', tone: u.active ? StatusTone.success : StatusTone.error),
                    )),
                    GridColumn(label: 'آخر دخول', cell: (_, u) => Text(u.lastLoginAt == null ? '—' : DateFmt.relative(u.lastLoginAt!))),
                  ],
                  rows: rows,
                  onRowTap: (u) => _showUserDetail(context, u),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _showCreateDialog(BuildContext context) async {
    final added = await showDialog<bool>(
      context: context,
      builder: (_) => const _CreateUserDialog(),
    );
    if (added == true && mounted) setState(() {});
  }

  Future<void> _showUserDetail(BuildContext context, User user) async {
    await showDialog<void>(
      context: context,
      builder: (_) => _UserDetailDialog(userId: user.id),
    );
    if (mounted) setState(() {});
  }
}

class _CreateUserDialog extends StatefulWidget {
  const _CreateUserDialog();

  @override
  State<_CreateUserDialog> createState() => _CreateUserDialogState();
}

class _CreateUserDialogState extends State<_CreateUserDialog> {
  final _name = TextEditingController();
  final _password = TextEditingController();
  final _specialty = TextEditingController();
  String _role = 'receptionist';
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    _password.dispose();
    _specialty.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('مستخدم جديد'),
      content: SizedBox(
        width: dialogWidth(context, max: 400),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SmartTextField(label: 'الاسم الكامل', controller: _name, required: true),
              const SizedBox(height: 12),
              SmartSelect<String>(
                label: 'الدور',
                value: _role,
                required: true,
                items: roleLabels.entries
                    .where((e) => e.key != 'owner')
                    .map((e) => DropdownMenuItem(value: e.key, child: Text(e.value)))
                    .toList(),
                onChanged: (v) => setState(() => _role = v ?? 'receptionist'),
              ),
              const SizedBox(height: 12),
              SmartTextField(label: 'كلمة المرور', controller: _password, required: true, obscureText: true),
              const SizedBox(height: 12),
              SmartTextField(label: 'التخصص (اختياري)', controller: _specialty),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
        FilledButton(
          onPressed: _busy ? null : _submit,
          child: _busy ? const SizedBox(width: fieldWidth(context, 18), height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Text('إنشاء'),
        ),
      ],
    );
  }

  Future<void> _submit() async {
    final store = AppScope.of(context).store;
    setState(() { _busy = true; _error = null; });
    try {
      await store.createUser(
        name: _name.text,
        role: _role,
        password: _password.text,
        specialty: _specialty.text.trim(),
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() { _error = describeError(e); _busy = false; });
    }
  }
}

class _UserDetailDialog extends StatefulWidget {
  const _UserDetailDialog({required this.userId});
  final String userId;

  @override
  State<_UserDetailDialog> createState() => _UserDetailDialogState();
}

class _UserDetailDialogState extends State<_UserDetailDialog> {
  bool _showMatrix = false;

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context).store;
    final user = store.userById(widget.userId);
    if (user == null) return const SizedBox.shrink();
    final canEdit = store.can('users', 'edit') && user.id != 'owner';

    return AlertDialog(
      title: Text(user.name),
      content: SizedBox(
        width: dialogWidth(context, max: 560),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 12,
                runSpacing: 8,
                children: [
                  StatusChip(roleLabels[user.role] ?? user.role, tone: StatusTone.info),
                  StatusChip(user.active ? 'نشط' : 'موقوف', tone: user.active ? StatusTone.success : StatusTone.error),
                  if (user.specialty.isNotEmpty) StatusChip(user.specialty, tone: StatusTone.neutral),
                ],
              ),
              const SizedBox(height: 8),
              Text('أُنشئ: ${DateFmt.date(user.createdAt)}', style: Theme.of(context).textTheme.bodySmall),
              if (user.lastLoginAt != null)
                Text('آخر دخول: ${DateFmt.dateTime(user.lastLoginAt!)}', style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: 16),
              if (canEdit) ...[
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: () {
                        store.setUserActive(user.id, !user.active);
                        setState(() {});
                      },
                      icon: Icon(user.active ? Icons.pause_circle_outline : Icons.play_circle_outline, size: 18),
                      label: Text(user.active ? 'إيقاف الحساب' : 'تفعيل الحساب'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => _resetPassword(context, user),
                      icon: const Icon(Icons.lock_reset, size: 18),
                      label: const Text('إعادة كلمة المرور'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () async {
                        final ok = await confirmAction(
                          context,
                          title: 'إنهاء الجلسة النشطة',
                          message: 'سيتم إنهاء الجلسة النشطة للمستخدم فوراً وإلزامه بتسجيل الدخول مجدداً.',
                          confirmLabel: 'إنهاء الجلسة',
                          destructive: true,
                        );
                        if (!ok || !context.mounted) return;
                        try {
                          store.terminateUserSession(user.id);
                          showSnack(context, 'تم إنهاء جلسة ${user.name}');
                        } catch (e) {
                          showSnack(context, describeError(e), error: true);
                        }
                      },
                      icon: const Icon(Icons.logout, size: 18),
                      label: const Text('إنهاء الجلسة'),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                InkWell(
                  onTap: () => setState(() => _showMatrix = !_showMatrix),
                  child: Row(
                    children: [
                      Icon(_showMatrix ? Icons.expand_less : Icons.expand_more, size: 20),
                      const SizedBox(width: 4),
                      Text('مصفوفة الصلاحيات', style: Theme.of(context).textTheme.titleSmall),
                    ],
                  ),
                ),
                if (_showMatrix) ...[
                  const SizedBox(height: 8),
                  _PermissionMatrix(userId: user.id),
                ],
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('إغلاق')),
      ],
    );
  }

  Future<void> _resetPassword(BuildContext context, User user) async {
    final store = AppScope.of(context).store;
    final controller = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('إعادة تعيين كلمة المرور'),
        content: SmartTextField(label: 'كلمة المرور الجديدة', controller: controller, required: true, obscureText: true),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('تعيين')),
        ],
      ),
    );
    if (confirmed == true && controller.text.isNotEmpty) {
      try {
        await store.resetUserPassword(user.id, controller.text);
        if (context.mounted) showSnack(context, 'تم تعيين كلمة المرور الجديدة');
      } catch (e) {
        if (context.mounted) showSnack(context, describeError(e), error: true);
      }
    }
    controller.dispose();
  }
}

class _PermissionMatrix extends StatefulWidget {
  const _PermissionMatrix({required this.userId});
  final String userId;

  @override
  State<_PermissionMatrix> createState() => _PermissionMatrixState();
}

class _PermissionMatrixState extends State<_PermissionMatrix> {
  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context).store;
    final matrix = store.permissionMatrix(widget.userId);
    final theme = Theme.of(context);

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: DataTable(
        columnSpacing: 12,
        horizontalMargin: 8,
        headingRowHeight: 36,
        dataRowMinHeight: 32,
        dataRowMaxHeight: 36,
        columns: [
          const DataColumn(label: Text('المورد')),
          for (final a in actions) DataColumn(label: Text(_actionLabel(a), style: theme.textTheme.bodySmall)),
        ],
        rows: [
          for (final entry in resources.entries)
            DataRow(cells: [
              DataCell(Text(entry.value, style: theme.textTheme.bodySmall)),
              for (final a in actions)
                DataCell(
                  SizedBox(
                    width: fieldWidth(context, 28),
                    height: 28,
                    child: Checkbox(
                      value: matrix['${entry.key}:$a'] ?? false,
                      onChanged: (v) {
                        store.overridePermission(widget.userId, entry.key, a, v ?? false);
                        setState(() {});
                      },
                    ),
                  ),
                ),
            ]),
        ],
      ),
    );
  }

  String _actionLabel(String action) {
    const labels = {
      'view': 'عرض',
      'create': 'إنشاء',
      'edit': 'تعديل',
      'delete': 'حذف',
      'sign': 'توقيع',
      'export': 'تصدير',
    };
    return labels[action] ?? action;
  }
}