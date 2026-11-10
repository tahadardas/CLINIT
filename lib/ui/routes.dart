import 'package:flutter/material.dart';

import '../app.dart';
import '../screens/billing_page.dart';
import '../screens/backup_page.dart';
import '../screens/audit_page.dart';
import '../screens/dashboard_page.dart';
import '../screens/dental_labs_page.dart';
import '../screens/dental_page.dart';
import '../screens/devices_page.dart';
import '../screens/encounters_page.dart';
import '../screens/expenses_page.dart';
import '../screens/forms_page.dart';
import '../screens/licensing_page.dart';
import '../screens/orthopedics_page.dart';
import '../screens/patients_page.dart';
import '../screens/prescriptions_page.dart';
import '../screens/pricing_page.dart';
import '../screens/queue_page.dart';
import '../screens/reports_page.dart';
import '../screens/schedule_page.dart';
import '../screens/settings_page.dart';
import '../screens/users_page.dart';
import '../storage/clinic_store.dart';

typedef ClinicPageBuilder = Widget Function(BuildContext context);

/// A navigable destination. [resource]/[action] are the same keys the DAO layer
/// enforces, so hiding a menu entry can never be the only permission check.
class ClinicRoute {
  const ClinicRoute({
    required this.id,
    required this.title,
    required this.icon,
    required this.resource,
    required this.group,
    required this.builder,
    this.action = 'view',
    this.badge,
    this.specialtyModule,
  });

  final String id;
  final String title;
  final IconData icon;
  final String resource;
  final String action;
  final String group;
  final ClinicPageBuilder builder;
  final int Function(AppController controller)? badge;
  final String? specialtyModule;

  bool visibleTo(AppController controller) {
    if (specialtyModule != null) {
      final active = controller.store.activeSpecialty;
      if (active != 'all' && active != 'multi' && active != specialtyModule) {
        return false;
      }
    }
    return controller.store.can(resource, action);
  }
}

const routeGroups = <String>['الرئيسية', 'العيادة', 'المالية', 'الإدارة'];

final clinicRoutes = <ClinicRoute>[
  ClinicRoute(
    id: '/dashboard',
    title: 'لوحة المعلومات',
    icon: Icons.space_dashboard_outlined,
    resource: 'dashboard',
    group: 'الرئيسية',
    builder: (_) => const DashboardPage(),
    badge: (c) => c.store.dashboardStats().waiting,
  ),
  ClinicRoute(
    id: '/patients',
    title: 'دليل المرضى',
    icon: Icons.people_alt_outlined,
    resource: 'patients',
    group: 'العيادة',
    builder: (_) => const PatientsPage(),
  ),
  ClinicRoute(
    id: '/schedule',
    title: 'التقويم',
    icon: Icons.calendar_month_outlined,
    resource: 'appointments',
    group: 'العيادة',
    builder: (_) => const SchedulePage(),
  ),
  ClinicRoute(
    id: '/queue',
    title: 'قاعة الانتظار',
    icon: Icons.hourglass_top_outlined,
    resource: 'appointments',
    group: 'العيادة',
    builder: (_) => const QueuePage(),
  ),
  ClinicRoute(
    id: '/encounters',
    title: 'الزيارات السريرية',
    icon: Icons.event_note_outlined,
    resource: 'encounters',
    group: 'العيادة',
    builder: (_) => const EncountersPage(),
  ),
  ClinicRoute(
    id: '/prescriptions',
    title: 'الوصفات الطبية',
    icon: Icons.medication_outlined,
    resource: 'prescriptions',
    group: 'العيادة',
    builder: (_) => const PrescriptionsPage(),
  ),
  ClinicRoute(
    id: '/dental',
    title: 'مخطط الأسنان',
    icon: Icons.medical_information_outlined,
    resource: 'dental',
    group: 'العيادة',
    builder: (_) => const DentalPage(),
    specialtyModule: 'dental',
  ),
  ClinicRoute(
    id: '/dental-labs',
    title: 'معاملات المخابر',
    icon: Icons.biotech_outlined,
    resource: 'dental',
    group: 'العيادة',
    builder: (_) => const DentalLabsPage(),
    specialtyModule: 'dental',
  ),
  ClinicRoute(
    id: '/orthopedics',
    title: 'عيادة العظام 🦴',
    icon: Icons.accessibility_new_rounded,
    resource: 'orthopedics',
    group: 'العيادة',
    builder: (_) => const OrthopedicsPage(),
    specialtyModule: 'orthopedics',
  ),
  ClinicRoute(
    id: '/forms',
    title: 'النماذج الطبية',
    icon: Icons.assignment_outlined,
    resource: 'encounters',
    group: 'العيادة',
    builder: (_) => const FormsPage(),
  ),
  ClinicRoute(
    id: '/billing',
    title: 'الفواتير والتحصيل',
    icon: Icons.receipt_long_outlined,
    resource: 'billing',
    group: 'المالية',
    builder: (_) => const BillingPage(),
  ),
  ClinicRoute(
    id: '/pricing',
    title: 'لائحة التسعير',
    icon: Icons.price_change_outlined,
    resource: 'billing',
    group: 'المالية',
    builder: (_) => const PricingPage(),
  ),
  ClinicRoute(
    id: '/expenses',
    title: 'المصاريف والمشتريات',
    icon: Icons.shopping_cart_outlined,
    resource: 'profits',
    group: 'المالية',
    builder: (_) => const ExpensesPage(),
  ),
  ClinicRoute(
    id: '/reports',
    title: 'التقارير',
    icon: Icons.bar_chart_outlined,
    resource: 'billing',
    group: 'المالية',
    builder: (_) => const ReportsPage(),
  ),
  ClinicRoute(
    id: '/users',
    title: 'المستخدمون والصلاحيات',
    icon: Icons.manage_accounts_outlined,
    resource: 'users',
    group: 'الإدارة',
    builder: (_) => const UsersPage(),
  ),
  ClinicRoute(
    id: '/devices',
    title: 'الأجهزة والمزامنة',
    icon: Icons.devices_outlined,
    resource: 'licensing',
    group: 'الإدارة',
    builder: (_) => const DevicesPage(),
  ),
  ClinicRoute(
    id: '/licensing',
    title: 'الترخيص',
    icon: Icons.verified_user_outlined,
    resource: 'licensing',
    group: 'الإدارة',
    builder: (_) => const LicensingPage(),
  ),
  ClinicRoute(
    id: '/backup',
    title: 'النسخ والاستعادة',
    icon: Icons.backup_outlined,
    resource: 'backup',
    group: 'الإدارة',
    builder: (_) => const BackupPage(),
  ),
  ClinicRoute(
    id: '/audit',
    title: 'سجل التدقيق',
    icon: Icons.fact_check_outlined,
    resource: 'audit',
    group: 'الإدارة',
    builder: (_) => const AuditPage(),
  ),
  ClinicRoute(
    id: '/settings',
    title: 'إعدادات العيادة',
    icon: Icons.settings_outlined,
    resource: 'settings',
    group: 'الإدارة',
    builder: (_) => const SettingsPage(),
  ),
];

List<ClinicRoute> visibleRoutes(AppController controller) =>
    clinicRoutes.where((r) => r.visibleTo(controller)).toList();

ClinicRoute? findRoute(String id) {
  for (final route in clinicRoutes) {
    if (route.id == id) return route;
  }
  return null;
}