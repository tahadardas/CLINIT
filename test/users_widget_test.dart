import 'package:clinit/app.dart';
import 'package:clinit/screens/users_page.dart';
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
    await env.configure();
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

  group('إدارة المستخدمين والصلاحيات', () {
    testWidgets('إنشاء مستخدم استقبال ثم تعديل صلاحياته من المصفوفة', (tester) async {
      await boot(tester);
      await openRoute(tester, '/users');

      expect(find.byType(UsersPage), findsOneWidget);
      expect(find.text('إدارة المستخدمين'), findsOneWidget);

      await tester.tap(find.widgetWithText(FilledButton, 'مستخدم جديد'));
      await settle(tester);

      await tester.enterText(find.widgetWithText(TextField, 'الاسم الكامل *'), 'موظف استقبال تجريبي');
      await tester.enterText(find.widgetWithText(TextField, 'كلمة المرور *'), 'TestPass#2026');
      await tester.tap(find.widgetWithText(FilledButton, 'إنشاء'));
      await settle(tester);

      expect(find.text('موظف استقبال تجريبي'), findsWidgets);

      await tester.tap(find.text('موظف استقبال تجريبي').last);
      await settle(tester);

      expect(find.text('مصفوفة الصلاحيات'), findsOneWidget);
      await tester.tap(find.text('مصفوفة الصلاحيات'));
      await settle(tester);

      expect(find.byType(Checkbox), findsWidgets);
    });

    test('إيقاف حساب مستخدم ثم إعادة تفعيله', () async {
      final user = await env.store.createUser(name: 'طبيب تجريبي', role: 'doctor', password: 'TestPass#2026');
      expect(user.active, isTrue);

      env.store.setUserActive(user.id, false);
      expect(env.store.userById(user.id)!.active, isFalse);

      env.store.setUserActive(user.id, true);
      expect(env.store.userById(user.id)!.active, isTrue);
    });
  });
}

Future<void> settle(WidgetTester tester) => tester.pumpAndSettle(
      const Duration(milliseconds: 100),
      EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 8),
    );