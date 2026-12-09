import 'dart:async';
import 'package:clinit/app.dart';
import 'package:clinit/screens/dental_page.dart';
import 'package:clinit/screens/patient_dossier_page.dart';
import 'package:clinit/ui/adaptive.dart';
import 'package:clinit/ui/patient_context.dart';
import 'package:clinit/ui/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:clinit/storage/clinic_store.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

Future<void> settle(WidgetTester tester) =>
    tester.pumpAndSettle(const Duration(milliseconds: 100), EnginePhase.sendSemanticsUpdate, const Duration(seconds: 5));

void main() {
  late TestEnv env;
  AppController? controller;

  setUp(() async {
    env = await TestEnv.create();
    await env.configure();
    env.store.addChair('كرسي الاختبار');
    controller = null;
  });

  tearDown(() async {
    controller?.dispose();
    await env.dispose();
  });

  Future<void> boot(WidgetTester tester, {Size size = const Size(1440, 1000)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    controller = AppController(store: env.store, autoStartSync: false);
    await tester.pumpWidget(ClinicApp(controller: controller!));
    await settle(tester);
  }

  testWidgets('all patient sections stay reachable at 320 and gain a side panel at 1440', (tester) async {
    final patient = env.store.addPatient(name: 'مريض مساحة العمل', sex: 'male');
    await boot(tester, size: const Size(320, 800));
    final navigator = tester.state<NavigatorState>(find.byType(Navigator).first);
    unawaited(navigator.push(MaterialPageRoute<void>(
      builder: (_) => PatientWorkspace(patientId: patient.id),
    )));
    await settle(tester);

    final selector = find.byKey(const Key('patient-workspace-section-selector'));
    expect(selector, findsOneWidget);
    final sections = tester.widget<DropdownButton<String>>(selector)
        .items!.map((item) => item.value).whereType<String>().toSet();
    expect(sections, containsAll(<String>{
      'مخطط الأسنان', 'المواعيد', 'المخبر',
      'المرفقات والأشعة', 'الزيارات', 'الوصفات والإحالات',
      'المالية', 'التاريخ الطبي', 'النماذج الطبية',
    }));
    await tester.tap(selector);
    await settle(tester);
    await tester.tap(find.text('المواعيد').last);
    await settle(tester);
    expect(tester.widget<DropdownButton<String>>(selector).value, 'المواعيد');
    expect(tester.takeException(), isNull);

    tester.view.physicalSize = const Size(1440, 1000);
    await tester.pump();
    await settle(tester);
    expect(find.byKey(const Key('patient-workspace-side-navigation')), findsOneWidget);
    expect(find.byKey(const Key('patient-workspace-section-selector')), findsNothing);
    final sidebar = find.byKey(const Key('patient-workspace-side-navigation'));
    expect(find.descendant(of: sidebar, matching: find.text('المواعيد')), findsOneWidget);
    await tester.drag(sidebar, const Offset(0, -450));
    await settle(tester);
    expect(find.descendant(of: sidebar, matching: find.text('النماذج الطبية')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('patient section selector survives 320dp text zoom and landscape', (tester) async {
    final patient = env.store.addPatient(
      name: 'مريض باسم عربي طويل لاختبار تكبير النص', sex: 'female',
    );
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await boot(tester, size: const Size(320, 568));
    final navigator = tester.state<NavigatorState>(find.byType(Navigator).first);
    unawaited(navigator.push(MaterialPageRoute<void>(
      builder: (_) => PatientWorkspace(patientId: patient.id),
    )));
    await settle(tester);
    final selector = find.byKey(const Key('patient-workspace-section-selector'));
    expect(selector, findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(selector);
    await settle(tester);
    await tester.tap(find.text('التاريخ الطبي').last);
    await settle(tester);
    expect(tester.widget<DropdownButton<String>>(selector).value, 'التاريخ الطبي');

    tester.view.physicalSize = const Size(568, 320);
    await tester.pump();
    await settle(tester);
    expect(selector, findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('desktop keyboard moves between permitted patient sections', (tester) async {
    final patient = env.store.addPatient(name: 'مريض لوحة المفاتيح', sex: 'male');
    await boot(tester);
    final navigator = tester.state<NavigatorState>(find.byType(Navigator).first);
    unawaited(navigator.push(MaterialPageRoute<void>(
      builder: (_) => PatientWorkspace(patientId: patient.id),
    )));
    await settle(tester);
    final sidebar = find.byKey(const Key('patient-workspace-side-navigation'));
    ListTile selected() => tester.widgetList<ListTile>(
      find.descendant(of: sidebar, matching: find.byType(ListTile)),
    ).singleWhere((tile) => tile.selected);
    expect(selected().title, isA<Text>().having((text) => text.data, 'label', 'الملخص'));

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
    await settle(tester);
    expect(selected().title, isA<Text>().having((text) => text.data, 'label', 'مخطط الأسنان'));
    await tester.sendKeyEvent(LogicalKeyboardKey.pageUp);
    await settle(tester);
    expect(selected().title, isA<Text>().having((text) => text.data, 'label', 'الملخص'));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    expect(tester.takeException(), isNull);
  });

  testWidgets('waiting room → patient file → dental chart → lab order, patient never re-picked', (tester) async {
    final patient = env.store.addPatient(name: 'مريض الانتظار', sex: 'male', phone: '0911000000');
    final appt = env.store.addAppointment(
      patientId: patient.id,
      doctorId: env.store.currentUserId,
      chair: 'كرسي الاختبار',
      start: DateTime.now().add(const Duration(hours: 1)),
      end: DateTime.now().add(const Duration(hours: 1, minutes: 30)),
    );
    env.store.checkInWithUrgency(appt.id);

    await boot(tester);
    controller!.openRoute('/queue');
    await settle(tester);

    await tester.tap(find.byTooltip('فتح ملف المريض'));
    await settle(tester);
    expect(find.byType(PatientWorkspace), findsOneWidget);
    expect(controller!.activePatientId, patient.id);

    await tester.tap(find.text('مخطط الأسنان'));
    await settle(tester);
    final dental = tester.widget<DentalPage>(find.byType(DentalPage));
    expect(dental.embedded, isTrue);
    expect(dental.patient?.id, patient.id);
    expect(find.text('اختر مريضاً'), findsNothing); // no patient picker inside the file

    // Selecting a tooth in the shared context carries over to the lab tab.
    PatientContextScope.maybeOf(tester.element(find.byType(DentalPage)))!.selectTooth(16);
    await tester.pump();

    await tester.tap(find.text('المخبر'));
    await settle(tester);
    expect(find.text('طلب مخبري للسن 16'), findsOneWidget);

    await tester.tap(find.text('طلب مخبري للسن 16'));
    await settle(tester);
    await tester.enterText(find.widgetWithText(TextField, 'اسم المخبر'), 'مخبر النور');
    await tester.enterText(find.widgetWithText(TextField, 'نوع العمل (تاج، جسر…)'), 'تاج زيركون');
    await tester.tap(find.widgetWithText(FilledButton, 'إرسال للمخبر'));
    await settle(tester);

    final orders = env.store.dentalLabOrders(patientId: patient.id);
    expect(orders, hasLength(1));
    expect(orders.single.tooth, 16);
    expect(orders.single.status, 'sent');

    // Follow the order to fitting from the same tab.
    await tester.tap(find.text('تم الاستلام'));
    await settle(tester);
    expect(env.store.dentalLabOrders(patientId: patient.id).single.status, 'received');
    await tester.tap(find.text('تم التركيب'));
    await settle(tester);
    final fitted = env.store.dentalLabOrders(patientId: patient.id).single;
    expect(fitted.status, 'fitted');
    expect(fitted.receivedAt, isNotNull); // fitting keeps the received date
  });

  testWidgets('new appointment from the file: patient fixed, appears in the calendar', (tester) async {
    final patient = env.store.addPatient(name: 'مريض الموعد', sex: 'female', phone: '0922000000');
    await boot(tester);
    controller!.openRoute('/patients');
    await settle(tester);
    await tester.tap(find.text('مريض الموعد'));
    await settle(tester);

    final appointmentsTab = find.text('المواعيد');
    await tester.ensureVisible(appointmentsTab);
    await tester.tap(appointmentsTab);
    await settle(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'موعد جديد').first);
    await settle(tester);
    expect(find.text('بحث عن مريض'), findsNothing);
    expect(find.text('مريض الموعد'), findsWidgets);

    // Pick doctor and chair, then book.
    await tester.tap(find.byType(DropdownButtonFormField<String>).first);
    await settle(tester);
    await tester.tap(find.text('طبيب الاختبار').last);
    await settle(tester);
    await tester.tap(find.byType(DropdownButtonFormField<String>).at(1));
    await settle(tester);
    await tester.tap(find.text('كرسي الاختبار').last);
    await settle(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'حجز الموعد'));
    await settle(tester);

    final booked = env.store.appointments(patientId: patient.id);
    expect(booked, hasLength(1));

    // Same doctor/chair/time again must still be rejected by the store (conflict check).
    expect(
      () => env.store.addAppointment(
        patientId: patient.id,
        doctorId: booked.single.doctorId,
        chair: booked.single.chair,
        start: booked.single.start,
        end: booked.single.end,
      ),
      throwsA(anything),
    );

    // The calendar lists it for that day.
    expect(env.store.appointments(day: booked.single.start), isNotEmpty);
  });

  group('adaptive widgets', () {
    Future<void> pumpAt(WidgetTester tester, double width, Widget child) async {
      tester.view.physicalSize = Size(width, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: child))));
    }

    final grid = DataGrid<int>(
      rows: const [1, 2],
      columns: [
        GridColumn(label: 'الاسم', cell: (_, r) => Text('صف $r')),
        GridColumn(label: 'الحالة', cell: (_, r) => Text('حالة $r')),
        GridColumn(label: '', cell: (_, r) => const Text('إجراء')),
      ],
    );

    testWidgets('DataGrid renders cards on a phone and a table on desktop', (tester) async {
      await pumpAt(tester, 360, grid);
      expect(find.byType(AdaptiveRecordCard), findsNWidgets(2));
      expect(tester.takeException(), isNull);
      await pumpAt(tester, 1024, grid);
      expect(find.byType(AdaptiveRecordCard), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('AdaptiveActions moves secondary actions into a menu when narrow', (tester) async {
      final actions = AdaptiveActions(actions: [
        AdaptiveAction(label: 'رئيسي', icon: Icons.add, primary: true, onPressed: () {}),
        AdaptiveAction(label: 'ثانوي', icon: Icons.edit, onPressed: () {}),
      ]);
      await pumpAt(tester, 360, actions);
      expect(find.byIcon(Icons.more_vert), findsOneWidget);
      expect(find.text('ثانوي'), findsNothing);
      await pumpAt(tester, 1024, actions);
      expect(find.byIcon(Icons.more_vert), findsNothing);
      expect(find.text('ثانوي'), findsOneWidget);
    });
  });
}
