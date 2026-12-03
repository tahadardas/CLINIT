import 'package:clinit/app.dart';
import 'package:clinit/screens/devices_page.dart';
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

  group('الأجهزة والمزامنة', () {
    testWidgets('صفحة الأجهزة تعرض حالة المزامنة والجهاز الحالي', (tester) async {
      await boot(tester);
      await openRoute(tester, '/devices');

      expect(find.byType(DevicesPage), findsOneWidget);
      expect(find.text('حالة المزامنة والشبكة المحلية'), findsOneWidget);
      expect(find.text('الأجهزة المسجلة'), findsOneWidget);
      expect(find.text('رمز الاقتران الحالي:'), findsNothing);
      expect(find.textContaining('رمز الاقتران الحالي:'), findsOneWidget);
    });

    test('المالك يعتمد طلب اقتران ثم يلغي ثقة الجهاز', () async {
      final store = env.store;
      store.database.execute(
        "INSERT INTO pairing_requests(id,device_id,name,platform,public_key,x_public_key,fingerprint,code,status,created_at,expires_at) "
        "VALUES('req1','dev-test','جهاز الاختبار','windows','pk','xpk','fp123','123456','pending',?,?)",
        [DateTime.now().toUtc().toIso8601String(), DateTime.now().toUtc().add(const Duration(hours: 1)).toIso8601String()],
      );

      expect(store.pairingRequests.length, 1);
      store.approvePairing('req1');
      expect(store.pairingRequests, isEmpty);

      final device = store.deviceById('dev-test');
      expect(device, isNotNull);
      expect(device!.isActive, isTrue);

      store.revokeDevice('dev-test', 'سبب تجريبي للإلغاء');
      expect(store.deviceById('dev-test')!.status, 'revoked');
    });
  });
}

Future<void> settle(WidgetTester tester) => tester.pumpAndSettle(
      const Duration(milliseconds: 100),
      EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 8),
    );
