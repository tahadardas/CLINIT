import 'package:clinit/app.dart';
import 'package:clinit/screens/home_shell.dart';
import 'package:clinit/screens/patient_dossier_page.dart';
import 'package:clinit/screens/patients_page.dart';
import 'package:clinit/storage/clinic_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

void main() {
  late TestEnv env;
  AppController? controller;

  setUp(() async {
    env = await TestEnv.create();
    controller = null;
  });

  tearDown(() async {
    controller?.dispose();
    await env.dispose();
  });

  AppController bind() => controller = AppController(store: env.store, autoStartSync: false);

  Future<void> boot(WidgetTester tester, {Size size = const Size(1440, 1000)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(ClinicApp(controller: bind()));
    await settle(tester);
  }

  Future<void> openPatients(WidgetTester tester) async {
    controller!.openRoute('/patients');
    await settle(tester);
  }

  Future<void> fill(WidgetTester tester, String label, String value) async {
    await tester.enterText(find.widgetWithText(TextField, label), value);
    await tester.pump();
  }

  group('دليل المرضى', () {
    setUp(() async {
      await env.configure();
    });

    testWidgets('قائمة التنقل تفتح الدليل والمالك يسجل مريضاً فيفتح ملفه', (tester) async {
      await boot(tester);
      expect(find.byType(HomeShell), findsOneWidget);

      // The sidebar entry is permission-derived; tapping it exercises the route.
      await tester.tap(find.text('دليل المرضى'));
      await settle(tester);
      expect(find.byType(PatientsPage), findsOneWidget);
      expect(find.text('لا توجد ملفات مرضى بعد'), findsOneWidget);

      await tester.tap(find.widgetWithText(FilledButton, 'مريض جديد'));
      await settle(tester);
      expect(find.text('تسجيل مريض جديد'), findsOneWidget);

      await fill(tester, 'الاسم الكامل *', 'مريض اختباري جديد');
      await fill(tester, 'الهاتف', '0933333333');
      final submit = find.widgetWithText(FilledButton, 'تسجيل المريض');
      await tester.ensureVisible(submit);
      await tester.tap(submit);
      await settle(tester);

      expect(env.store.patients().length, 1);
      expect(find.byType(PatientDossierPage), findsOneWidget);
      expect(find.text('مريض اختباري جديد'), findsWidgets);
    });

    testWidgets('التسجيل يفحص التشابه قبل إنشاء ملف مكرر ولا يدمج الملفات', (tester) async {
      env.store.addPatient(name: 'مريض مكرر', sex: 'male', phone: '0999999999');
      await boot(tester);
      await openPatients(tester);

      await tester.tap(find.widgetWithText(FilledButton, 'مريض جديد'));
      await settle(tester);
      await fill(tester, 'الاسم الكامل *', 'مريض مكرر');
      await fill(tester, 'الهاتف', '0999999999');
      final submit = find.widgetWithText(FilledButton, 'تسجيل المريض');
      await tester.ensureVisible(submit);
      await tester.tap(submit);
      await settle(tester);

      expect(find.text('ملفات مشابهة موجودة'), findsOneWidget);
      expect(env.store.patients().length, 1);

      await tester.tap(find.text('تسجيل ملف جديد رغم التشابه'));
      await settle(tester);
      expect(env.store.patients().length, 2);
      expect(find.byType(PatientDossierPage), findsOneWidget);
    });

    testWidgets('ملف المالك يعرض التبويبات السريرية والمالية وتنبيه الحساسية', (tester) async {
      env.store.addPatient(
        name: 'مريض المالك',
        sex: 'female',
        phone: '0922222222',
        birth: '1990-05-01',
        allergies: 'بنسلين',
      );
      await boot(tester);
      await openPatients(tester);

      await tester.tap(find.text('مريض المالك'));
      await settle(tester);

      expect(find.byType(PatientDossierPage), findsOneWidget);
      expect(find.text('التاريخ الطبي'), findsOneWidget);
      expect(find.text('الزيارات'), findsOneWidget);
      expect(find.text('المالية'), findsOneWidget);
      expect(find.textContaining('تنبيه حساسية'), findsOneWidget);
    });

    testWidgets('تسجيل مريض باسم لاتيني وشهرة وتوثيق حساسية ثلاثية الحالة', (tester) async {
      await boot(tester);
      await openPatients(tester);

      await tester.tap(find.widgetWithText(FilledButton, 'مريض جديد'));
      await settle(tester);

      await fill(tester, 'الاسم الكامل *', 'سامي يوسف');
      await fill(tester, 'الاسم باللاتينية', 'Sami Youssef');
      await fill(tester, 'الاسم المستعار أو الشهرة', 'أبو النور');
      await fill(tester, 'الهاتف', '0944444444');
      final submit = find.widgetWithText(FilledButton, 'تسجيل المريض');
      await tester.ensureVisible(submit);
      await tester.tap(submit);
      await settle(tester);

      expect(find.byType(PatientDossierPage), findsOneWidget);
      expect(find.text('Sami Youssef'), findsWidgets);
      expect(find.text('أبو النور'), findsWidgets);

      // Open Medical History tab
      await selectHistorySection(tester);

      // Add allergy with tri-state status and date
      await tester.tap(find.widgetWithText(TextButton, 'إضافة').first);
      await settle(tester);
      expect(find.text('إضافة حساسية'), findsOneWidget);
      await fill(tester, 'المادة المسببة للحساسية *', 'بنسلين');
      await fill(tester, 'التفاعل والأعراض', 'طفح جلدي');
      await fill(tester, 'تاريخ التوثيق أو الظهور', '2023-01-15');
      await tester.tap(find.widgetWithText(FilledButton, 'إضافة'));
      await settle(tester);

      expect(find.text('بنسلين'), findsOneWidget);
      expect(find.textContaining('طفح جلدي'), findsOneWidget);
      expect(find.textContaining('2023-01-15'), findsOneWidget);
    });

    testWidgets('البحث في دليل المرضى يطابق الاسم باللاتينية واللقب', (tester) async {
      env.store.addPatient(
        name: 'كريم أحمد',
        latinName: 'Karim Ahmed',
        alias: 'أبو علي',
        sex: 'male',
        phone: '0955555555',
      );
      await boot(tester);
      await openPatients(tester);

      expect(find.text('كريم أحمد'), findsOneWidget);
      expect(find.textContaining('Karim Ahmed'), findsOneWidget);

      await fill(tester, 'بحث', 'Karim');
      await settle(tester);
      expect(find.text('كريم أحمد'), findsOneWidget);

      await fill(tester, 'بحث', 'أبو علي');
      await settle(tester);
      expect(find.text('كريم أحمد'), findsOneWidget);
    });

    testWidgets('التاريخ الموروث يظهر في ملف المريض الأساسي بعد الدمج', (tester) async {
      final primary = env.store.addPatient(name: 'أصل التاريخ الوهمي', sex: 'male');
      final duplicate = env.store.addPatient(name: 'مصدر التاريخ الوهمي', sex: 'male');
      env.store.saveHistory(primary.id, riskNote: 'تنبيه أصل وهمي');
      env.store.saveHistory(duplicate.id, surgical: 'عملية مصدر وهمية');
      env.store.mergePatients(primaryId: primary.id, duplicateId: duplicate.id);
      await boot(tester);
      await openPatients(tester);
      await tester.tap(find.text('أصل التاريخ الوهمي'));
      await settle(tester);
      await selectHistorySection(tester);
      expect(find.text('سجلات التاريخ المرضي الموروثة'), findsOneWidget);
      expect(find.text('معلومات الملفات المدمجة'), findsOneWidget);
      expect(find.textContaining('عملية مصدر وهمية'), findsOneWidget);
    });
  });

  group('نطاق الصلاحيات في ملف المريض', () {
    // configureClinic hashes the owner password with PBKDF2, which yields through
    // real timers; it must run in setUp (outside FakeAsync), never in the test body.
    setUp(() async {
      await env.configure();
    });

    testWidgets('الاستقبال لا يرى التاريخ الطبي ولا الزيارات ولا الملخص السريري', (tester) async {
      env.store.addPatient(name: 'مريض الاستقبال', sex: 'male', phone: '0911111111', allergies: 'بنسلين');
      final receptionist = (await tester.runAsync(() => env.store.createUser(
            name: 'موظف استقبال',
            role: 'receptionist',
            password: TestEnv.password,
          )))!;
      await tester.runAsync(() => env.store.login(receptionist.id, TestEnv.password));
      await boot(tester);
      await openPatients(tester);

      await tester.tap(find.text('مريض الاستقبال'));
      await settle(tester);

      expect(find.byType(PatientDossierPage), findsOneWidget);
      expect(find.text('الملخص'), findsOneWidget);
      expect(find.text('المواعيد'), findsOneWidget);
      expect(find.text('المالية'), findsOneWidget);
      expect(find.text('التاريخ الطبي'), findsNothing);
      expect(find.text('الزيارات'), findsNothing);
      expect(find.text('الملخص السريري'), findsNothing);
      expect(find.textContaining('تنبيه حساسية'), findsNothing);
    });
  });
}

/// Bounded so an endless animation fails the test instead of hanging the suite.
Future<void> settle(WidgetTester tester) => tester.pumpAndSettle(
      const Duration(milliseconds: 100),
      EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 8),
    );

Future<void> selectHistorySection(WidgetTester tester) async {
  final sidebar = find.byKey(const Key('patient-workspace-side-navigation'));
  final target = find.descendant(
    of: sidebar,
    matching: find.text('التاريخ الطبي'),
  );
  final scrollable = find.descendant(of: sidebar, matching: find.byType(Scrollable));
  await tester.drag(scrollable, const Offset(0, -200));
  await settle(tester);
  expect(tester.getRect(target).center.dy, lessThan(tester.getRect(sidebar).bottom));
  await tester.tap(target);
  await settle(tester);
}
