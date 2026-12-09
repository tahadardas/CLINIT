import 'dart:async';
import 'dart:io';

import 'package:clinit/app.dart';
import 'package:clinit/screens/patient_dossier_page.dart';
import 'package:clinit/ui/routes.dart';
import 'package:flutter/material.dart';
import 'package:clinit/storage/clinic_store.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

Future<void> settle(WidgetTester tester) =>
    tester.pumpAndSettle(const Duration(milliseconds: 100), EnginePhase.sendSemanticsUpdate, const Duration(seconds: 8));

/// Sweeps every visible route and the patient workspace at the logical widths from
/// the acceptance criteria (320, 360, 393, 600, 768, 1024, 1440) and at 1.6x text scale, failing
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
    controller = null;
    await env.dispose();
  });

  const sizes = <Size>[Size(320, 640), Size(360, 640), Size(393, 852), Size(600, 960), Size(768, 1024), Size(1024, 768), Size(1440, 900)];

  const patientSections = <String>[
    'الملخص', 'مخطط الأسنان', 'الزيارات', 'الوصفات والإحالات',
    'المواعيد', 'المخبر', 'المرفقات والأشعة', 'المالية',
    'التاريخ الطبي', 'النماذج الطبية',
  ];

  /// Collects every framework error (overflow etc.) with its source location instead of
  /// stopping at the first one, so a single run lists all layout defects.
  final report = <String>[];
  void collect(String where, FlutterErrorDetails d) {
    final text = d.toString();
    final loc = RegExp(r'file:///\S+?\.dart:\d+:\d+').firstMatch(text)?.group(0) ?? '';
    report.add('[$where] ${d.exceptionAsString().split('\n').first} $loc');
  }

  Future<void> sweep(WidgetTester tester, String where, Future<void> Function() body) async {
    final old = FlutterError.onError;
    FlutterError.onError = (d) => collect(where, d);
    try {
      await body();
    } finally {
      FlutterError.onError = old;
    }
  }

  tearDownAll(() {
    File('overflow_report.txt').writeAsStringSync(report.toSet().join('\n'));
  });

  for (final size in sizes) {
    testWidgets('all routes + patient file at ${size.width.toInt()}x${size.height.toInt()}', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      controller = AppController(store: env.store, autoStartSync: false);
      await sweep(tester, 'startup @${size.width.toInt()}', () async {
        await tester.pumpWidget(ClinicApp(controller: controller!));
        await settle(tester);
      });

      for (final route in visibleRoutes(controller!)) {
        await sweep(tester, '${route.id} @${size.width.toInt()}', () async {
          controller!.openRoute(route.id);
          await settle(tester);
        });
      }

      final patient = env.store.patients().first;
      controller!.openRoute('/patients');
      await settle(tester);
      final navigator = tester.state<NavigatorState>(find.byType(Navigator).first);
      unawaited(navigator.push(MaterialPageRoute<void>(builder: (_) => PatientWorkspace(patientId: patient.id))));
      await settle(tester);
      for (final tab in patientSections) {
        await sweep(tester, 'file/$tab @${size.width.toInt()}', () async {
          if (size.width < 600) {
            final selector = find.byKey(const Key('patient-workspace-section-selector'));
            final choices = tester.widget<DropdownButton<String>>(selector)
                .items!.map((item) => item.value).toSet();
            expect(choices, contains(tab));
            await tester.tap(selector);
            await settle(tester);
            await tester.tap(find.text(tab).last);
            await settle(tester);
            expect(tester.widget<DropdownButton<String>>(selector).value, tab);
          } else if (size.width < 1000) {
            final bar = find.byType(TabBar);
            final target = find.descendant(of: bar, matching: find.text(tab));
            await tester.ensureVisible(target);
            await tester.tap(target);
          } else {
            final sidebar = find.byKey(const Key('patient-workspace-side-navigation'));
            final target = find.descendant(of: sidebar, matching: find.text(tab));
            await tester.scrollUntilVisible(target, 100, scrollable: find.descendant(of: sidebar, matching: find.byType(Scrollable)));
            await tester.tap(target);
          }
          await settle(tester);
        });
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
    await sweep(tester, 'file @360 x1.6', () async {
      unawaited(navigator.push(MaterialPageRoute<void>(builder: (_) => PatientWorkspace(patientId: patient.id))));
      await settle(tester);
    });
  });

  for (final size in const [Size(320, 568), Size(568, 320)]) {
    testWidgets('all patient sections at ${size.width.toInt()}x${size.height.toInt()} with 1.6x text', (tester) async {
      tester.view.physicalSize = size;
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
      unawaited(navigator.push(MaterialPageRoute<void>(
        builder: (_) => PatientWorkspace(patientId: patient.id),
      )));
      await settle(tester);
      final selector = find.byKey(const Key('patient-workspace-section-selector'));
      for (final tab in patientSections) {
        await sweep(tester, 'file/$tab @${size.width.toInt()}x${size.height.toInt()} x1.6', () async {
          expect(tester.widget<DropdownButton<String>>(selector)
              .items!.map((item) => item.value), contains(tab));
          await tester.tap(selector);
          await settle(tester);
          await tester.tap(find.text(tab).last);
          await settle(tester);
          expect(tester.widget<DropdownButton<String>>(selector).value, tab);
        });
      }
    });
  }

  test('no layout errors were reported (see overflow_report.txt)', () {
    expect(report.toSet(), isEmpty);
  });
}
