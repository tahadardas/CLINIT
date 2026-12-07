import 'package:clinit/app.dart';
import 'package:clinit/screens/expenses_page.dart';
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
  });

  tearDown(() async {
    controller?.dispose();
    await env.dispose();
  });

  testWidgets('expense cancellation requests a reason and keeps a visible audit row', (tester) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final expense = env.store.addExpense(category: 'اختبار', amountMinor: 2300);
    controller = AppController(store: env.store, autoStartSync: false);
    await tester.pumpWidget(AppScope(
      controller: controller!,
      child: const MaterialApp(home: Scaffold(body: ExpensesPage())),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('إلغاء المصروف'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'سبب الإلغاء'), 'إدخال مكرر');
    await tester.tap(find.text('تأكيد الإلغاء'));
    await tester.pumpAndSettle();
    expect(env.store.expenses(), isEmpty);

    await tester.tap(find.text('عرض المصاريف الملغاة'));
    await tester.pumpAndSettle();
    expect(find.text('ملغى'), findsOneWidget);
    expect(env.store.expenses(includeVoided: true).single.id, expense.id);
  });
}
