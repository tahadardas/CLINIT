import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:clinit/app.dart';
import 'package:clinit/ui/routes.dart';

import 'helpers.dart';

void main() {
  late TestEnv env;
  AppController? controller;

  setUp(() async {
    env = await TestEnv.create();
    controller = null;
    await env.configure();
  });

  tearDown(() async {
    controller?.dispose();
    await env.dispose();
  });

  AppController bind() => controller = AppController(store: env.store, autoStartSync: false);

  group('فصل الموديولات التخصصية (Dental vs Orthopedics)', () {
    test('فصل المسارات حسب التخصص النشط (Specialty Route Filtering)', () {
      final ctrl = bind();

      // 1. الوضع الأساسي: تخصص العيادة المسجل (افتراضياً dental)
      expect(ctrl.store.activeSpecialty, 'dental');
      var routes = visibleRoutes(ctrl);
      expect(routes.any((r) => r.id == '/dental'), isTrue);
      expect(routes.any((r) => r.id == '/dental-labs'), isTrue);
      expect(routes.any((r) => r.id == '/orthopedics'), isFalse,
          reason: 'عيادة العظام يجب ألا تظهر عندما يكون تخصص العيادة سني');

      // 2. التحويل إلى عيادة العظام والمفاصل فقط (Orthopedics Mode)
      ctrl.store.setActiveSpecialty('orthopedics');
      expect(ctrl.store.activeSpecialty, 'orthopedics');
      routes = visibleRoutes(ctrl);
      expect(routes.any((r) => r.id == '/orthopedics'), isTrue);
      expect(routes.any((r) => r.id == '/dental'), isFalse,
          reason: 'مخطط الأسنان يجب أن يختفي تماماً عند تفعيل عيادة العظام');
      expect(routes.any((r) => r.id == '/dental-labs'), isFalse,
          reason: 'مخابر الأسنان يجب أن تختفي تماماً عند تفعيل عيادة العظام');

      // 3. التحويل إلى مجمع العيادات (All)
      ctrl.store.setActiveSpecialty('all');
      routes = visibleRoutes(ctrl);
      expect(routes.any((r) => r.id == '/dental'), isTrue);
      expect(routes.any((r) => r.id == '/orthopedics'), isTrue);
    });

    testWidgets('مبدل التخصص في الشريط العلوي يحوّل العيادة والقائمة فورياً', (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final ctrl = bind();
      await tester.pumpWidget(ClinicApp(controller: ctrl));
      await settle(tester);

      // Verify specialty switcher exists in top bar (starts with dental)
      expect(find.text('عيادة الأسنان'), findsWidgets);

      // Open specialty menu
      await tester.tap(find.text('عيادة الأسنان').first);
      await settle(tester);

      // Select Orthopedics Clinic
      await tester.tap(find.text('عيادة جراحة العظام والمفاصل 🦴'));
      await settle(tester);

      // Verify active specialty is now Orthopedics
      expect(ctrl.store.activeSpecialty, 'orthopedics');
      expect(ctrl.routeId, '/orthopedics');
      expect(find.text('عيادة العظام 🦴'), findsWidgets);
      expect(find.text('مخطط الأسنان'), findsNothing);
      expect(find.text('معاملات المخابر'), findsNothing);

      // Switch to Multi-specialty (All)
      await tester.tap(find.text('عيادة العظام').first);
      await settle(tester);

      await tester.tap(find.text('مجمع عيادات (كافة الأقسام) 🏥'));
      await settle(tester);

      expect(ctrl.store.activeSpecialty, 'all');
      expect(find.text('مخطط الأسنان'), findsWidgets);
      expect(find.text('عيادة العظام 🦴'), findsWidgets);
    });
  });
}

Future<void> settle(WidgetTester tester) => tester.pumpAndSettle(
      const Duration(milliseconds: 100),
      EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 8),
    );
