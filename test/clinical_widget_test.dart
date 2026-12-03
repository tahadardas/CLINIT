import 'package:clinit/app.dart';
import 'package:clinit/screens/encounters_page.dart';
import 'package:clinit/screens/prescriptions_page.dart';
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

  group('الزيارات السريرية', () {
    testWidgets('إنشاء زيارة عبر النموذج وحفظها كمسودة', (tester) async {
      env.store.addPatient(name: 'مريض الزيارة', sex: 'male', phone: '0944444444');
      await boot(tester);
      await openRoute(tester, '/encounters');

      expect(find.byType(EncountersPage), findsOneWidget);

      await tester.tap(find.widgetWithText(FilledButton, 'زيارة جديدة'));
      await settle(tester);
      expect(find.text('زيارة سريرية جديدة'), findsOneWidget);

      await tester.enterText(find.widgetWithText(TextField, 'بحث عن مريض'), 'مريض الزيارة');
      await tester.pump();
      await settle(tester);
      await tester.tap(find.text('مريض الزيارة').last);
      await settle(tester);

      await tester.enterText(find.widgetWithText(TextField, 'سبب المراجعة *'), 'ألم في الصدر');
      await tester.enterText(find.widgetWithText(TextField, 'التشخيص'), 'ارتجاع مريئي');
      await tester.pump();

      final submit = find.widgetWithText(FilledButton, 'حفظ الزيارة');
      await tester.ensureVisible(submit);
      await tester.tap(submit);
      await settle(tester);

      final encounters = env.store.encounters();
      expect(encounters.length, 1);
      expect(encounters.first.complaint, 'ألم في الصدر');
      expect(encounters.first.diagnosis, 'ارتجاع مريئي');
      expect(encounters.first.isSigned, isFalse);
    });

    testWidgets('توقيع الزيارة يعتمدتها ويمنع التعديل المباشر', (tester) async {
      final patient = env.store.addPatient(name: 'مريض التوقيع', sex: 'female', phone: '0955555555');
      final e = env.store.addEncounter(patientId: patient.id, complaint: 'صداع', diagnosis: 'شقيقة');
      await boot(tester);
      await openRoute(tester, '/encounters');

      expect(find.text('مريض التوقيع'), findsOneWidget);
      expect(find.text('مسودة'), findsWidgets);

      await tester.tap(find.byIcon(Icons.open_in_new).first);
      await settle(tester);

      await tester.tap(find.widgetWithText(FilledButton, 'توقيع'));
      await settle(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'توقيع واعتماد'));
      await settle(tester);

      expect(env.store.encounterById(e.id)!.isSigned, isTrue);
    });

    testWidgets('الزيارة الموقعة تُصحح بتسجيل سبب وتوثيق التعديل دون مسح الأصل', (tester) async {
      final patient = env.store.addPatient(name: 'مريض التصحيح', sex: 'female', phone: '0977777777');
      final e = env.store.addEncounter(patientId: patient.id, complaint: 'ألم أذن', diagnosis: 'التهاب أذن وسطى');
      env.store.signEncounter(e.id);
      expect(env.store.encounterById(e.id)!.isSigned, isTrue);

      await boot(tester);
      await openRoute(tester, '/encounters');
      await tester.tap(find.byIcon(Icons.open_in_new).first);
      await settle(tester);

      expect(find.widgetWithText(OutlinedButton, 'تصحيح'), findsOneWidget);
      await tester.tap(find.widgetWithText(OutlinedButton, 'تصحيح'));
      await settle(tester);

      expect(find.text('تصحيح زيارة موقعة'), findsOneWidget);
      await tester.enterText(find.widgetWithText(TextField, 'سبب التصحيح *'), 'تصحيح التشخيص بعد مراجعة الفحص');
      await tester.enterText(find.widgetWithText(TextField, 'التشخيص المصحح'), 'التهاب الأذن الخارجية');
      await tester.tap(find.widgetWithText(FilledButton, 'حفظ التصحيح'));
      await settle(tester);

      final amendments = env.store.amendmentsFor(e.id);
      expect(amendments.length, 1);
      expect(amendments.first['reason'], 'تصحيح التشخيص بعد مراجعة الفحص');
      expect(amendments.first['old_diagnosis'], 'التهاب أذن وسطى');
      expect(amendments.first['new_diagnosis'], 'التهاب الأذن الخارجية');
      expect(env.store.effectiveDiagnosis(e.id), 'التهاب الأذن الخارجية');
    });
  });

  group('الوصفات الطبية', () {
    testWidgets('إنشاء وصفة بأدوية متعددة وحفظها كمسودة', (tester) async {
      env.store.addPatient(name: 'مريض الوصفة', sex: 'male', phone: '0966666666');
      await boot(tester);
      await openRoute(tester, '/prescriptions');

      expect(find.byType(PrescriptionsPage), findsOneWidget);

      await tester.tap(find.widgetWithText(FilledButton, 'وصفة جديدة'));
      await settle(tester);
      expect(find.text('وصفة طبية جديدة'), findsOneWidget);

      await tester.enterText(find.widgetWithText(TextField, 'بحث عن مريض'), 'مريض الوصفة');
      await tester.pump();
      await settle(tester);
      await tester.tap(find.text('مريض الوصفة').last);
      await settle(tester);

      await tester.enterText(find.widgetWithText(TextField, 'الدواء *'), 'أموكسيسيلين');
      await tester.enterText(find.widgetWithText(TextField, 'التركيز'), '500mg');
      await tester.enterText(find.widgetWithText(TextField, 'الجرعة'), 'كبسولة');
      await tester.pump();

      final submit = find.widgetWithText(FilledButton, 'حفظ الوصفة');
      await tester.ensureVisible(submit);
      await tester.tap(submit);
      await settle(tester);

      final patient = env.store.patients(search: 'مريض الوصفة').first;
      final rx = env.store.prescriptionsFor(patient.id);
      expect(rx.length, 1);
      expect(rx.first['status'], 'draft');
      final items = env.store.prescriptionItems(rx.first['id'] as String);
      expect(items.length, 1);
      expect(items.first['medication'], 'أموكسيسيلين');
    });
  });

  group('الإحالات والتقارير الطبية', () {
    testWidgets('إنشاء إحالة طبية وتوقيعها من الطبيب واعتمادها رسمياً', (tester) async {
      final patient = env.store.addPatient(name: 'مريض الإحالة', sex: 'female', phone: '0933333333');
      await boot(tester);
      await openRoute(tester, '/prescriptions');

      // Switch to Referrals tab
      await tester.tap(find.text('الإحالات والتقارير الطبية'));
      await settle(tester);

      expect(find.text('سجل الإحالات والتقارير'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'إحالة جديدة'));
      await settle(tester);
      expect(find.text('إحالة طبية جديدة'), findsOneWidget);

      await tester.enterText(find.widgetWithText(TextField, 'بحث عن مريض'), 'مريض الإحالة');
      await tester.pump();
      await settle(tester);
      await tester.tap(find.text('مريض الإحالة').last);
      await settle(tester);

      await tester.enterText(find.widgetWithText(TextField, 'الجهة المحال إليها (مستشفى / مركز) *'), 'مستشفى المواساة الجامعي');
      await tester.enterText(find.widgetWithText(TextField, 'التخصص الطبي المطلوب'), 'جراحة وجه وفكين');
      await tester.enterText(find.widgetWithText(TextField, 'سبب الإحالة والتشخيص *'), 'اشتباه كيس فكي يحتاج استئصال جراحي');
      await tester.enterText(find.widgetWithText(TextField, 'ملاحظات وتوصيات إضافية'), 'يرجى إجراء تصوير طبقي محوري CBCT');

      final submit = find.widgetWithText(FilledButton, 'إنشاء الإحالة');
      await tester.ensureVisible(submit);
      await tester.tap(submit);
      await settle(tester);

      final refs = env.store.referrals(patientId: patient.id);
      expect(refs.length, 1);
      expect(refs.first.destination, 'مستشفى المواساة الجامعي');
      expect(refs.first.status, 'draft');

      // Sign referral
      await tester.tap(find.byTooltip('اعتماد وتوقيع'));
      await settle(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'اعتماد وتوقيع'));
      await settle(tester);

      final signedRefs = env.store.referrals(patientId: patient.id);
      expect(signedRefs.first.status, 'signed');
      expect(signedRefs.first.signedAt, isNotNull);
    });
  });
}

Future<void> settle(WidgetTester tester) => tester.pumpAndSettle(
      const Duration(milliseconds: 100),
      EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 8),
    );
