import 'package:clinit/app.dart';
import 'package:clinit/domain/rules.dart';
import 'package:clinit/screens/dashboard_page.dart';
import 'package:clinit/screens/home_shell.dart';
import 'package:clinit/screens/patients_page.dart';
import 'package:clinit/screens/startup_pages.dart';
import 'package:clinit/storage/clinic_store.dart';
import 'package:clinit/ui/routes.dart';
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

  // PBKDF2 yields through real timers, which FakeAsync only fires while pumping.
  // Auth performed directly (not through a tapped button) must therefore run
  // outside the fake clock, or the await never completes.
  Future<void> signInAsOwner() =>
      env.store.login(env.store.loginCandidates.first.id, TestEnv.password);

  group('بوابة البدء', () {
    testWidgets('جهاز غير مهيأ يعرض معالج الإعداد الأول بالعربية ومن اليمين', (tester) async {
      await boot(tester);

      expect(find.byType(FirstRunPage), findsOneWidget);
      expect(find.byType(LoginPage), findsNothing);
      expect(find.text('إنشاء عيادة جديدة'), findsOneWidget);
      expect(find.text('الانضمام إلى عيادة قائمة'), findsOneWidget);
      expect(find.text('قبل أن تبدأ'), findsOneWidget);
      expect(Directionality.of(tester.element(find.byType(FirstRunPage))), TextDirection.rtl);
      expect(Localizations.localeOf(tester.element(find.byType(FirstRunPage))).languageCode, 'ar');
    });

    testWidgets('التبديل إلى الانضمام يخفي نموذج إنشاء العيادة', (tester) async {
      await boot(tester);

      await tester.tap(find.text('الانضمام إلى عيادة قائمة'));
      await settle(tester);

      expect(find.text('اسم العيادة'), findsNothing);
      expect(find.text('اتصال يدوي'), findsOneWidget);
    });

    testWidgets('إنشاء العيادة يفعّل التشفير ويدخل المالك إلى لوحة المعلومات', (tester) async {
      await boot(tester);

      expect(find.text('دولار أمريكي (USD)'), findsOneWidget);
      await tester.enterText(find.widgetWithText(TextField, 'اسم العيادة *'), 'عيادة الاختبار');
      await tester.enterText(find.widgetWithText(TextField, 'اسم الطبيب المالك *'), 'طبيب الاختبار');
      await tester.enterText(find.widgetWithText(TextField, 'كلمة مرور المالك *'), TestEnv.password);
      await tester.enterText(find.widgetWithText(TextField, 'تأكيد كلمة المرور *'), TestEnv.password);
      await tester.pump();

      final submit = find.widgetWithText(FilledButton, 'إنشاء العيادة وتشفيرها');
      expect(submit, findsOneWidget);
      await tester.ensureVisible(submit);
      await tester.tap(submit);
      await settle(tester);

      expect(env.store.configured, isTrue);
      expect(env.store.isLoggedIn, isTrue);
      expect(env.store.currentUser!.role, 'owner');
      expect(find.byType(FirstRunPage), findsNothing);
      expect(find.byType(DashboardPage), findsOneWidget);
    });
  });

  group('شاشة الدخول', () {
    setUp(() async {
      await env.configure();
      // configureClinic signs the owner in; the login screen is only reachable
      // once that session ends.
      env.store.logout();
    });

    testWidgets('عيادة مهيأة بلا جلسة تعرض الدخول لا معالج الإعداد', (tester) async {
      await boot(tester);

      expect(find.byType(LoginPage), findsOneWidget);
      expect(find.byType(FirstRunPage), findsNothing);
      expect(find.text('تسجيل الدخول إلى الجهاز المحلي'), findsOneWidget);
      expect(find.text('حالة الجهاز'), findsOneWidget);
    });

    testWidgets('كلمة مرور خاطئة تُظهر الخطأ ولا تفتح جلسة', (tester) async {
      await boot(tester);
      await selectUser(tester, 'طبيب الاختبار');

      await tester.enterText(find.widgetWithText(TextField, 'كلمة المرور *'), 'WrongPass12345');
      await tester.tap(find.widgetWithText(FilledButton, 'دخول'));
      await settle(tester);

      expect(env.store.isLoggedIn, isFalse);
      expect(find.byType(LoginPage), findsOneWidget);
      expect(find.textContaining('كلمة المرور غير صحيحة'), findsOneWidget);
    });

    testWidgets('الدخول الصحيح يفتح الهيكل ولوحة المعلومات', (tester) async {
      await boot(tester);
      await selectUser(tester, 'طبيب الاختبار');
      await tester.enterText(find.widgetWithText(TextField, 'كلمة المرور *'), TestEnv.password);
      await tester.tap(find.widgetWithText(FilledButton, 'دخول'));
      await settle(tester);

      expect(env.store.isLoggedIn, isTrue);
      expect(find.byType(HomeShell), findsOneWidget);
      expect(find.byType(DashboardPage), findsOneWidget);
      expect(find.text('مواعيد اليوم'), findsWidgets);
      expect(find.text('قاعة الانتظار'), findsWidgets);
    });

    testWidgets('الشاشة الضيقة تستخدم درجاً بدل القائمة الثابتة', (tester) async {
      await tester.runAsync(signInAsOwner);
      await boot(tester, size: const Size(420, 900));

      expect(find.byIcon(Icons.menu), findsOneWidget);
      await tester.tap(find.byIcon(Icons.menu));
      await settle(tester);
      expect(find.byType(Drawer), findsOneWidget);
    });
  });

  group('بوابة الصلاحيات في التنقل', () {
    setUp(() async {
      await env.configure();
      await signInAsOwner();
    });

    test('كل مسار مرئي مسموح به فعلاً في طبقة التخزين', () {
      bind();
      final routes = visibleRoutes(controller!);
      expect(routes.map((r) => r.id), contains('/dashboard'));
      for (final route in routes) {
        expect(env.store.can(route.resource, route.action), isTrue, reason: route.id);
      }
    });

    test('كل مسار يحمل موردًا وإجراءً تعرفهما قواعد الوصول', () {
      for (final route in clinicRoutes) {
        expect(resources.containsKey(route.resource), isTrue, reason: route.resource);
        expect(actions, contains(route.action));
        expect(routeGroups, contains(route.group));
        expect(route.id.startsWith('/'), isTrue);
      }
      expect(findRoute('/dashboard'), isNotNull);
      expect(findRoute('/غير-موجود'), isNull);
    });

    test('منع صريح يسحب المسار رغم أن الدور يمنحه افتراضياً', () async {
      final receptionist = await env.store.createUser(
        name: 'موظف استقبال',
        role: 'receptionist',
        password: TestEnv.password,
      );
      expect(env.store.can('dashboard', 'view', userId: receptionist.id), isTrue);

      env.store.overridePermission(receptionist.id, 'dashboard', 'view', false);

      expect(env.store.can('dashboard', 'view', userId: receptionist.id), isFalse);
      await env.store.login(receptionist.id, TestEnv.password);
      bind();
      expect(visibleRoutes(controller!).map((r) => r.id), isNot(contains('/dashboard')));
    });

    testWidgets('سحب الصلاحية يخفي الصفحة من الهيكل فعلياً', (tester) async {
      final receptionist = (await tester.runAsync(() => env.store.createUser(
            name: 'موظف استقبال',
            role: 'receptionist',
            password: TestEnv.password,
          )))!;
      await tester.runAsync(() => env.store.login(receptionist.id, TestEnv.password));
      await boot(tester);
      expect(find.byType(DashboardPage), findsOneWidget);

      await tester.runAsync(() async {
        // Only the owner session may edit policy.
        await signInAsOwner();
        env.store.overridePermission(receptionist.id, 'dashboard', 'view', false);
        await env.store.login(receptionist.id, TestEnv.password);
      });
      await settle(tester);

      // Revoking dashboard hides it; the shell falls back to the next permitted route.
      expect(find.byType(DashboardPage), findsNothing);
      expect(find.byType(PatientsPage), findsOneWidget);

      await tester.runAsync(() async {
        await signInAsOwner();
        env.store.overridePermission(receptionist.id, 'patients', 'view', false);
        env.store.overridePermission(receptionist.id, 'appointments', 'view', false);
        env.store.overridePermission(receptionist.id, 'billing', 'view', false);
        await env.store.login(receptionist.id, TestEnv.password);
      });
      await settle(tester);

      expect(find.byType(PatientsPage), findsNothing);
      expect(find.text('لا توجد شاشات مصرح بها'), findsOneWidget);
    });
  });
}

Future<void> selectUser(WidgetTester tester, String name) async {
  await tester.tap(find.byType(DropdownButtonFormField<String>).first);
  await settle(tester);
  await tester.tap(find.textContaining(name).last);
  await settle(tester);
}
/// Bounded so an endless animation fails the test instead of hanging the suite.
Future<void> settle(WidgetTester tester) => tester.pumpAndSettle(
      const Duration(milliseconds: 100),
      EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 8),
    );
