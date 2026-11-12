import 'dart:async';

import 'package:clinit/app.dart';
import 'package:clinit/screens/patient_dossier_page.dart';
import 'package:clinit/ui/routes.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

Future<void> settle(WidgetTester tester) =>
    tester.pumpAndSettle(const Duration(milliseconds: 100), EnginePhase.sendSemanticsUpdate, const Duration(seconds: 8));

/// Sweeps every visible route and the patient workspace at the logical widths from
/// the acceptance criteria (360, 393, 600, 768, 1024) and at 1.6x text scale, failing
/// on any RenderFlex overflow or other framework exception.
void main() {
  late TestEnv env;
  AppController? controller;

  setUp(() async {
    env = await TestEnv.create();
    await env.configure();
    env.store.addChair('كرسي الاختبار');
    final p = env.store.addPatient(
      name: 'مريض بأسم طويل جداً لاختبار القص والتفاف النص في البطاقات',
      sex: 'male',
      phone: '0933123456',
      allergies: 'بنسلين',
    );
    env.store.addAppointment(
      patientId: p.id,
      doctorId: env.store.currentUserId,
      chair: 'كرسي الاختبار',
      start: DateTime.now().add(const Duration(hours: 1)),
      end: DateTime.now().add(const Duration(hours: 2)),
      reason: 'فحص',
    );
    env.store.addDentalLabOrder(patientId: p.id, tooth: 16, labName: 'مخبر', workType: 'تاج', costMinor: 5000);
  });

  tearDown(() async {
    controller?.dispose();
    await env.dispose();
  });

  const sizes = <Size>[Size(360, 640), Size(393, 852), Size(600, 960), Size(768, 1024), Size(1024, 768)];

  for (final size in sizes) {
    testWidgets('all routes + patient file at ${size.width.toInt()}x${size.height.toInt()}', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      controller = AppController(store: env.store, autoStartSync: false);
      await tester.pumpWidget(ClinicApp(controller: controller!));
      await settle(tester);

      for (final route in visibleRoutes(controller!)) {
        controller!.openRoute(route.id);
        await settle(tester);
        expect(tester.takeException(), isNull, reason: 'route ${route.id} at $size');
      }

      final patient = env.store.patients().first;
      controller!.openRoute('/patients');
      await settle(tester);
      final navigator = tester.state<NavigatorState>(find.byType(Navigator).first);
      unawaited(navigator.push(MaterialPageRoute<void>(builder: (_) => PatientWorkspace(patientId: patient.id))));
      await settle(tester);
      for (final tab in const ['الملخص', 'مخطط الأسنان', 'المواعيد', 'المخبر', 'المرفقات والأشعة', 'الزيارات', 'المالية']) {
        final finder = find.text(tab);
        if (finder.evaluate().isEmpty) continue;
        await tester.ensureVisible(finder.first);
        await tester.tap(finder.first);
        await settle(tester);
        expect(tester.takeException(), isNull, reason: 'tab $tab at $size');
      }
    });
  }

  testWidgets('patient file at 360dp with 1.6x text scale', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    controller = AppController(store: env.store, autoStartSync: false);
    await tester.pumpWidget(ClinicApp(controller: controller!));
    await settle(tester);
    final patient = env.store.patients().first;
    final navigator = tester.state<NavigatorState>(find.byType(Navigator).first);
    unawaited(navigator.push(MaterialPageRoute<void>(builder: (_) => PatientWorkspace(patientId: patient.id))));
    await settle(tester);
    expect(tester.takeException(), isNull);
  });
}
