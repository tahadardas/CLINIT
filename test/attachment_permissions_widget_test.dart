import 'package:clinit/app.dart';
import 'package:clinit/screens/attachment_add_dialog.dart';
import 'package:clinit/storage/clinic_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

void main() {
  late TestEnv env;
  AppController? controller;

  setUp(() async {
    env = await TestEnv.create();
    await env.configure();
    final receptionist = await env.store.createUser(
      name: 'استقبال تجريبي', role: 'receptionist', password: TestEnv.password,
    );
    env.store.logout();
    await env.store.login(receptionist.id, TestEnv.password);
  });

  tearDown(() async {
    controller?.dispose();
    await env.dispose();
  });

  testWidgets('receptionist can classify administrative files but not clinical files',
      (tester) async {
    final patient = env.store.addPatient(name: 'مريض إداري وهمي', sex: 'male');
    controller = AppController(store: env.store, autoStartSync: false);

    await tester.pumpWidget(AppScope(
      controller: controller!,
      child: MaterialApp(home: Scaffold(body: AddAttachmentDialog(patient: patient))),
    ));
    await tester.pump();

    expect(find.text('إداري'), findsOneWidget);
    expect(find.text('سريري / أشعة'), findsNothing);
  });
}
