import 'package:clinit/app.dart';
import 'package:clinit/screens/licensing_page.dart';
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

  group('الترخيص', () {
    testWidgets('صفحة الترخيص تعرض حالة التقييم عند عدم وجود ترخيص', (tester) async {
      await boot(tester);
      await openRoute(tester, '/licensing');

      expect(find.byType(LicensingPage), findsOneWidget);
      expect(find.text('حالة الترخيص'), findsOneWidget);
      expect(find.textContaining('وضع التقييم'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'استيراد ترخيص'), findsOneWidget);
    });

    test('تثبيت مفتاح عام صالح ثم رفض مفتاح غير صالح', () {
      final store = env.store;
      // 32 bytes base64 = 44 chars
      final validKey = 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=';
      store.setLicensePublicKey(validKey);
      expect(store.licensePublicKey, validKey);

      expect(() => store.setLicensePublicKey('tooshort'), throwsArgumentError);
    });
  });
}

Future<void> settle(WidgetTester tester) => tester.pumpAndSettle(
      const Duration(milliseconds: 100),
      EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 8),
    );