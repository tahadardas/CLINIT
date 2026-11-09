import 'package:clinit/app.dart';
import 'package:clinit/screens/forms_page.dart';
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

  Future<void> settle(WidgetTester tester) => tester.pumpAndSettle();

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

  group('النماذج السريرية REQ-INP-005 / REQ-MOD-004', () {
    test('store methods for form definitions and responses work correctly', () {
      final defs = env.store.formDefinitions();
      expect(defs.length, greaterThanOrEqualTo(3));

      final dentalDef = env.store.formDefinitionByCode('DENTAL-INTAKE');
      expect(dentalDef, isNotNull);
      expect(dentalDef!.title, contains('الأسنان'));

      final p = env.store.addPatient(name: 'مريض استمارة', sex: 'female', phone: '0911223344');

      final resp = env.store.saveFormResponse(
        formId: dentalDef.id,
        patientId: p.id,
        answers: {'bleeding_disorder': true, 'inr_level': 2.5, 'cardiac_stent': false},
      );

      expect(resp.status, 'draft');
      expect(resp.isSigned, isFalse);
      expect(resp.patientName, 'مريض استمارة');
      expect(resp.answers['bleeding_disorder'], true);
      expect(resp.answers['inr_level'], 2.5);

      final updatedResp = env.store.updateFormResponse(
        responseId: resp.id,
        answers: {'bleeding_disorder': true, 'inr_level': 2.8, 'cardiac_stent': false},
      );
      expect(updatedResp.answers['inr_level'], 2.8);

      final signedResp = env.store.signFormResponse(resp.id);
      expect(signedResp.status, 'completed');
      expect(signedResp.isSigned, isTrue);
      expect(signedResp.signedAt, isNotNull);

      final patientResponses = env.store.formResponses(patientId: p.id);
      expect(patientResponses.length, 1);
      expect(patientResponses.first.isSigned, isTrue);
    });

    testWidgets('FormsPage renders catalog and filter chips', (tester) async {
      await boot(tester);
      await openRoute(tester, '/forms');

      expect(find.byType(FormsPage), findsOneWidget);
      expect(find.text('النماذج الطبية'), findsWidgets);
      expect(find.text('تقييم مخاطر طب الأسنان'), findsOneWidget);
      expect(find.text('العلامات الحيوية ومراجعة الأجهزة'), findsOneWidget);
      expect(find.text('مؤشرات النمو والتطور عند الأطفال'), findsOneWidget);
    });

    testWidgets('FormFillerPage can fill form and save response', (tester) async {
      final p = env.store.addPatient(name: 'أحمد التقييم', sex: 'male', phone: '0933333333');
      final def = env.store.formDefinitionByCode('DENTAL-INTAKE')!;

      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await boot(tester);

      await tester.pumpWidget(
        AppScope(
          controller: controller!,
          child: MaterialApp(
            home: FormFillerPage(def: def, patient: p),
          ),
        ),
      );
      await settle(tester);

      expect(find.text('تقييم مخاطر طب الأسنان'), findsOneWidget);
      expect(find.text('أحمد التقييم'), findsOneWidget);
      expect(find.text('تقييم المخاطر الطبية والجراحية للأسنان'), findsOneWidget);

      await tester.tap(find.widgetWithText(ElevatedButton, 'توقيع وإغلاق'));
      await settle(tester);

      final responses = env.store.formResponses(patientId: p.id);
      expect(responses.length, 1);
      expect(responses.first.isSigned, isTrue);
    });

    testWidgets('PatientFormsTab shows completed responses', (tester) async {
      final p = env.store.addPatient(name: 'سارة خالد', sex: 'female');
      final def = env.store.formDefinitionByCode('PED-GROWTH')!;

      env.store.saveFormResponse(
        formId: def.id,
        patientId: p.id,
        answers: {'weight_kg': 14.5, 'height_cm': 95},
      );

      final c = bind();
      await tester.pumpWidget(
        AppScope(
          controller: c,
          child: MaterialApp(
            home: Scaffold(
              body: PatientFormsTab(patientId: p.id, patientName: p.name),
            ),
          ),
        ),
      );
      await settle(tester);

      expect(find.text('مؤشرات النمو والتطور عند الأطفال'), findsOneWidget);
      expect(find.text('مسودة'), findsOneWidget);
    });
  });
}
