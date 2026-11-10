import 'package:clinit/app.dart';
import 'package:clinit/clinical/anatomical_skeleton.dart';
import 'package:clinit/screens/orthopedics_page.dart';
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
    await env.configure(specialty: 'orthopedics');
  });

  tearDown(() async {
    controller?.dispose();
    await env.dispose();
  });

  AppController bind() => controller = AppController(store: env.store, autoStartSync: false);

  Future<void> boot(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(ClinicApp(controller: bind()));
    await settle(tester);
  }

  Future<void> openRoute(WidgetTester tester, String id) async {
    controller!.openRoute(id);
    await settle(tester);
  }

  group('عيادة العظام والمفاصل', () {
    testWidgets('عرض صفحة العظام والمخطط الهيكلي وقائمة العظام', (tester) async {
      env.store.addPatient(name: 'سامي مراد', sex: 'male', phone: '0988111222');
      await boot(tester);
      await openRoute(tester, '/orthopedics');

      expect(find.byType(OrthopedicsPage), findsOneWidget);
      expect(find.text('عيادة جراحة العظام والمفاصل 🦴'), findsOneWidget);
      expect(find.text('عظام مشخصة'), findsOneWidget);
      expect(find.text('كسور نشطة'), findsOneWidget);
      expect(find.text('كامل الهيكل العظمي'), findsOneWidget);
    });

    testWidgets('فتح ملف العظمة وتسجيل كشف سريري وإجراء جراحي', (tester) async {
      final patient = env.store.addPatient(name: 'مروان البكري', sex: 'male', phone: '0999333444');
      await boot(tester);
      await openRoute(tester, '/orthopedics');

      // Search and click on a bone in the list (e.g. Right Femur)
      await tester.enterText(find.byType(TextField).first, 'فخذ');
      await tester.pump();
      await settle(tester);

      final boneItem = find.text('عظم الفخذ الأيمن').first;
      await tester.tap(boneItem);
      await settle(tester);

      // Verify Bone Dossier Dialog is displayed
      expect(find.textContaining('ملف العظمة: عظم الفخذ الأيمن'), findsOneWidget);
      expect(find.text('الكشف السريري 🦴'), findsOneWidget);
      expect(find.text('العمليات والتسعير ⚙️'), findsOneWidget);
      expect(find.text('الزرعات والمستهلكات 🔩'), findsOneWidget);

      // Save bone finding
      await tester.tap(find.text('حفظ كشف العظمة 💾'));
      await settle(tester);

      final boneRecords = env.store.orthopedicBones(patientId: patient.id);
      expect(boneRecords.length, 1);
      expect(boneRecords.first.boneId, 'femur_r');

      // Switch to Procedures tab
      await tester.tap(find.text('العمليات والتسعير ⚙️'));
      await settle(tester);

      expect(find.text('تسجيل عملية / إجراء علاجي على العظمة ⚙️'), findsOneWidget);
      expect(find.text('تسجيل الإجراء وترحيله ✅'), findsOneWidget);

      // Submit procedure
      await tester.tap(find.text('تسجيل الإجراء وترحيله ✅'));
      await settle(tester);

      final procs = env.store.orthopedicProcedures(patientId: patient.id);
      expect(procs.length, 1);
      expect(procs.first.boneId, 'femur_r');

      // Close dialog
      await tester.tap(find.text('إغلاق النافذة'));
      await settle(tester);

      expect(find.byType(OrthopedicsPage), findsOneWidget);
    });

    testWidgets('تفاعل المخطط الهيكلي الواقعي مع أدوات التكبير والتحديد المباشر', (tester) async {
      env.store.addPatient(name: 'جمال شاكر', sex: 'male', phone: '0977222333');
      await boot(tester);
      await openRoute(tester, '/orthopedics');

      // Verify realistic skeleton chart is rendered with zoom buttons
      expect(find.byType(AnatomicalSkeletonView), findsOneWidget);
      expect(find.byIcon(Icons.zoom_in), findsOneWidget);
      expect(find.byIcon(Icons.zoom_out), findsOneWidget);
      expect(find.byIcon(Icons.restart_alt), findsOneWidget);

      // Tap zoom in, zoom out, and reset
      await tester.tap(find.byIcon(Icons.zoom_in));
      await tester.pump();
      await tester.tap(find.byIcon(Icons.zoom_out));
      await tester.pump();
      await tester.tap(find.byIcon(Icons.restart_alt));
      await tester.pump();
    });
  });
}

Future<void> settle(WidgetTester tester) => tester.pumpAndSettle(
      const Duration(milliseconds: 100),
      EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 8),
    );
