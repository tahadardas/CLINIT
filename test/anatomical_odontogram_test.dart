import 'package:clinit/clinical/anatomical_odontogram.dart';
import 'package:clinit/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Widget buildHarness({
    required Map<int, Set<String>> treatments,
    required void Function(int tooth, DentalChartTool tool) onToothAction,
    int? selectedTooth,
    void Function(int tooth)? onToothSelect,
    VoidCallback? onReset,
  }) {
    return MaterialApp(
      theme: ClinicTheme.light(),
      home: Scaffold(
        body: SingleChildScrollView(
          child: Directionality(
            textDirection: TextDirection.rtl,
            child: AnatomicalOdontogramView(
              treatments: treatments,
              onToothAction: onToothAction,
              selectedTooth: selectedTooth,
              onToothSelect: onToothSelect,
              onReset: onReset,
            ),
          ),
        ),
      ),
    );
  }

  group('المخطط السني التشريحي التفاعلي (Tabsem-style Anatomical Odontogram)', () {
    testWidgets('يعرض كافة أدوات المعالجة (حشوة، تاج، معالجة لبية، زراعة، فينير، قلع، إزالة)', (tester) async {
      final treatments = <int, Set<String>>{};
      int? actionTooth;
      DentalChartTool? actionTool;

      await tester.pumpWidget(buildHarness(
        treatments: treatments,
        onToothAction: (tooth, tool) {
          actionTooth = tooth;
          actionTool = tool;
        },
      ));
      await tester.pumpAndSettle();

      // Tool palette items (appear in palette + legend)
      expect(find.text('فحص وتفاصيل'), findsOneWidget);
      expect(find.text('حشوة'), findsNWidgets(2));
      expect(find.text('تاج'), findsNWidgets(2));
      expect(find.text('معالجة لبية'), findsNWidgets(2));
      expect(find.text('زراعة'), findsNWidgets(2));
      expect(find.text('فينير'), findsNWidgets(2));
      expect(find.text('قلع'), findsNWidgets(2));
      expect(find.text('إزالة'), findsOneWidget);

      // Legend items
      expect(find.text('خط الإطباق والتماثل'), findsOneWidget);

      // Select 'حشوة' tool from palette
      await tester.tap(find.text('حشوة').first);
      await tester.pumpAndSettle();

      // Tap tooth 36 to apply filling
      await tester.tap(find.text('36'));
      await tester.pumpAndSettle();

      expect(actionTooth, 36);
      expect(actionTool, DentalChartTool.filling);
    });

    testWidgets('تطبيق فينير على سن خلفي يظهر تنبيه سريري ذكي للمستخدم', (tester) async {
      final treatments = <int, Set<String>>{};
      int? actionTooth;

      await tester.pumpWidget(buildHarness(
        treatments: treatments,
        onToothAction: (tooth, _) => actionTooth = tooth,
      ));
      await tester.pumpAndSettle();

      // Select 'فينير' from palette
      await tester.tap(find.text('فينير').first);
      await tester.pumpAndSettle();

      // Tap posterior molar 16
      await tester.tap(find.text('16'));
      await tester.pumpAndSettle();

      // Expect smart advice tooltip to pop up!
      expect(find.text('الفينير للأسنان الأمامية: جرّبه على القواطع أو الأنياب.'), findsOneWidget);
      // Action must NOT be executed for invalid posterior veneer
      expect(actionTooth, isNull);

      // Now tap anterior central incisor 11
      await tester.tap(find.text('11'));
      await tester.pumpAndSettle();

      expect(actionTooth, 11);

      // Settle any remaining advice timer
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('سجل المعالجات يعرض الإجراءات مع أرقام الأسنان وتحديث الحالة', (tester) async {
      final records = [
        DentalTreatmentRecord(id: '1', date: '2026-11-10', tool: DentalChartTool.filling, tooth: 23),
        DentalTreatmentRecord(id: '2', date: '2026-11-10', tool: DentalChartTool.endo, tooth: 16),
        DentalTreatmentRecord(id: '3', date: '2026-11-10', tool: DentalChartTool.veneer, tooth: 21, isRemoval: true),
      ];

      bool resetTriggered = false;

      await tester.pumpWidget(MaterialApp(
        theme: ClinicTheme.light(),
        home: Scaffold(
          body: Directionality(
            textDirection: TextDirection.rtl,
            child: DentalTreatmentLogCard(
              records: records,
              onReset: () => resetTriggered = true,
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('سجل المعالجات'), findsOneWidget);
      expect(find.text('ابدأ من جديد'), findsOneWidget);
      expect(find.text('حشوة'), findsOneWidget);
      expect(find.text('معالجة لبية'), findsOneWidget);
      expect(find.text('أُزيل · فينير'), findsOneWidget);
      expect(find.text('23'), findsOneWidget);
      expect(find.text('16'), findsOneWidget);
      expect(find.text('21'), findsOneWidget);

      // Tap 'ابدأ من جديد' and confirm
      await tester.tap(find.text('ابدأ من جديد'));
      await tester.pumpAndSettle();

      expect(find.text('إعادة تعيين المخطط'), findsOneWidget);
      await tester.tap(find.text('مسح وبدء من جديد'));
      await tester.pumpAndSettle();

      expect(resetTriggered, isTrue);
    });
  });
}
