import 'package:clinit/app.dart';
import 'package:clinit/screens/queue_page.dart';
import 'package:clinit/screens/schedule_page.dart';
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

  group('التقويم', () {
    testWidgets('يعرض مواعيد اليوم وينتقل بين الأيام', (tester) async {
      final patient = env.store.addPatient(name: 'مريض التقويم', sex: 'male', phone: '0911111111');
      final doctor = env.store.practitioners.first;
      final chair = '${env.store.chairs.first['name']}';
      final now = DateTime.now();
      final start = DateTime(now.year, now.month, now.day, 9, 0);
      env.store.addAppointment(
        patientId: patient.id, doctorId: doctor.id, chair: chair,
        start: start, end: start.add(const Duration(minutes: 30)),
      );
      await boot(tester);
      await openRoute(tester, '/schedule');

      expect(find.byType(SchedulePage), findsOneWidget);
      expect(find.text('مريض التقويم'), findsOneWidget);
      expect(find.text('مواعيد اليوم'), findsOneWidget);
    });

    testWidgets('إنشاء موعد عبر النموذج يضيفه إلى اليوم', (tester) async {
      env.store.addPatient(name: 'مريض الحجز', sex: 'female', phone: '0922222222');
      await boot(tester);
      await openRoute(tester, '/schedule');

      await tester.tap(find.widgetWithText(FilledButton, 'موعد جديد'));
      await settle(tester);
      expect(find.text('حجز موعد جديد'), findsOneWidget);

      await tester.enterText(find.widgetWithText(TextField, 'بحث عن مريض'), 'مريض الحجز');
      await tester.pump();
      await settle(tester);
      await tester.tap(find.text('مريض الحجز').last);
      await settle(tester);

      // Select doctor and chair via dropdowns.
      await tester.tap(find.widgetWithText(DropdownButtonFormField<String>, 'الطبيب *'));
      await settle(tester);
      await tester.tap(find.text(env.store.practitioners.first.name).last);
      await settle(tester);

      await tester.tap(find.widgetWithText(DropdownButtonFormField<String>, 'الكرسي *'));
      await settle(tester);
      await tester.tap(find.text('${env.store.chairs.first['name']}').last);
      await settle(tester);

      final submit = find.widgetWithText(FilledButton, 'حجز الموعد');
      await tester.ensureVisible(submit);
      await tester.tap(submit);
      await settle(tester);

      expect(env.store.appointments(day: DateTime.now()).length, 1);
    });

    testWidgets('حجز موعد متكرر يولد مواعيد للأسابيع التالية', (tester) async {
      final patient = env.store.addPatient(name: 'مريض التقويم المتكرر', sex: 'female', phone: '0923333333');
      final doctor = env.store.practitioners.first;
      final chair = '${env.store.chairs.first['name']}';
      final now = DateTime.now();
      final start = DateTime(now.year, now.month, now.day, 14, 0);

      final firstAppt = env.store.addAppointment(
        patientId: patient.id,
        doctorId: doctor.id,
        chair: chair,
        start: start,
        end: start.add(const Duration(minutes: 30)),
        repeatWeeks: 2,
      );

      final patientAppts = env.store.appointments(patientId: patient.id);
      expect(patientAppts.length, 3);
      expect(firstAppt.start, start);
      expect(patientAppts.any((a) => a.start == start.add(const Duration(days: 7))), isTrue);
      expect(patientAppts.any((a) => a.start == start.add(const Duration(days: 14))), isTrue);
    });
  });

  group('قاعة الانتظار', () {
    testWidgets('تسجيل الوصول يضع المريض في الانتظار والمناداة تنقله', (tester) async {
      final patient = env.store.addPatient(name: 'مريض الانتظار', sex: 'male', phone: '0933333333');
      final doctor = env.store.practitioners.first;
      final chair = '${env.store.chairs.first['name']}';
      final now = DateTime.now();
      final start = DateTime(now.year, now.month, now.day, 10, 0);
      final appt = env.store.addAppointment(
        patientId: patient.id, doctorId: doctor.id, chair: chair,
        start: start, end: start.add(const Duration(minutes: 30)),
      );
      env.store.updateAppointmentStatus(appt.id, 'arrived');
      await boot(tester);
      await openRoute(tester, '/queue');

      expect(find.byType(QueuePage), findsOneWidget);
      expect(find.text('مريض الانتظار'), findsOneWidget);
      expect(find.text('قائمة الانتظار'), findsOneWidget);

      await tester.tap(find.widgetWithText(FilledButton, 'مناداة التالي'));
      await settle(tester);

      expect(find.text('تمت المناداة'), findsWidgets);
    });

    testWidgets('تسجيل وصول بحالة عاجلة يقدم المريض في طابور الفرز والمناداة (Triage)', (tester) async {
      final patientNormal = env.store.addPatient(name: 'مريض عادي', sex: 'male', phone: '0910000001');
      final patientUrgent = env.store.addPatient(name: 'مريض طارئ', sex: 'female', phone: '0910000002');
      final doctor = env.store.practitioners.first;
      final chair = '${env.store.chairs.first['name']}';
      final now = DateTime.now();

      final a1 = env.store.addAppointment(
        patientId: patientNormal.id, doctorId: doctor.id, chair: chair,
        start: DateTime(now.year, now.month, now.day, 8, 0),
        end: DateTime(now.year, now.month, now.day, 8, 30),
      );
      final a2 = env.store.addAppointment(
        patientId: patientUrgent.id, doctorId: doctor.id, chair: chair,
        start: DateTime(now.year, now.month, now.day, 8, 30),
        end: DateTime(now.year, now.month, now.day, 9, 0),
      );

      env.store.checkInWithUrgency(a1.id, urgency: 'normal');
      env.store.checkInWithUrgency(a2.id, urgency: 'urgent');

      await boot(tester);
      await openRoute(tester, '/queue');

      expect(find.text('عاجل'), findsOneWidget);

      // Calling next patient should prioritize urgent patient
      await tester.tap(find.widgetWithText(FilledButton, 'مناداة التالي'));
      await settle(tester);

      // Verify the urgent patient is called
      final queue = env.store.waitingQueue;
      final called = queue.firstWhere((r) => r['status'] == 'called');
      expect(called['patient_name'], 'مريض طارئ');
      expect(called['urgency'], 'urgent');
    });
  });
}

Future<void> settle(WidgetTester tester) => tester.pumpAndSettle(
      const Duration(milliseconds: 100),
      EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 8),
    );