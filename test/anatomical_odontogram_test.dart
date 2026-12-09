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
    void Function(int tooth, String surface)? onSurfaceSelect,
    VoidCallback? onReset,
    TextDirection direction = TextDirection.rtl,
  }) {
    return MaterialApp(
      theme: ClinicTheme.light(),
      home: Scaffold(
        body: SingleChildScrollView(
          child: Directionality(
            textDirection: direction,
            child: AnatomicalOdontogramView(
              treatments: treatments,
              onToothAction: onToothAction,
              selectedTooth: selectedTooth,
              onToothSelect: onToothSelect,
              onSurfaceSelect: onSurfaceSelect,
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
      expect(find.text('إعادة تعيين العرض'), findsOneWidget);
      expect(find.text('حشوة'), findsOneWidget);
      expect(find.text('معالجة لبية'), findsOneWidget);
      expect(find.text('أُزيل · فينير'), findsOneWidget);
      expect(find.text('23'), findsOneWidget);
      expect(find.text('16'), findsOneWidget);
      expect(find.text('21'), findsOneWidget);

      // Tap 'ابدأ من جديد' and confirm
      await tester.tap(find.text('إعادة تعيين العرض'));
      await tester.pumpAndSettle();

      expect(find.text('إعادة تعيين المخطط'), findsOneWidget);
      await tester.tap(find.text('إعادة تعيين العرض').last);
      await tester.pumpAndSettle();

      expect(resetTriggered, isTrue);
    });

    testWidgets('المخطط التشريحي يحافظ على التوجيه السريري الصحيح ويبدأ بترقيم السن 1 بدقة', (tester) async {
      final treatments = <int, Set<String>>{};
      await tester.pumpWidget(buildHarness(
        treatments: treatments,
        onToothAction: (_, _) {},
      ));
      await tester.pumpAndSettle();

      // Verify orientation: tooth 18 is to the left of tooth 11, and 11 is to the left of 21, and 21 is to the left of 28
      final pos18 = tester.getCenter(find.text('18'));
      final pos11 = tester.getCenter(find.text('11'));
      final pos21 = tester.getCenter(find.text('21'));
      final pos28 = tester.getCenter(find.text('28'));

      expect(pos18.dx, lessThan(pos11.dx), reason: 'السن 18 يجب أن يكون أقصى اليسار سريرياً بالنسبة للمشاهد');
      expect(pos11.dx, lessThan(pos21.dx), reason: 'السن 11 القاطع المركزي يسبق 21 عند خط المنتصف');
      expect(pos21.dx, lessThan(pos28.dx), reason: 'السن 21 يسبق 28 باتجاه أقصى اليمين');

      // Verify Palmer index #1 is displayed on the 4 central incisors
      expect(find.text('#1'), findsNWidgets(4));
      expect(find.text('#8'), findsNWidgets(4));

      // Switch to Palmer notation (1-8)
      await tester.tap(find.text('بالمر (1-8/A-E)'));
      await tester.pumpAndSettle();

      expect(find.text('(11)'), findsOneWidget);
      expect(find.text('(21)'), findsOneWidget);
      expect(find.text('(48)'), findsOneWidget);

      // Switch to Universal American notation (1-32)
      await tester.tap(find.text('أمريكي (1-32/A-T)'));
      await tester.pumpAndSettle();

      expect(find.text('(18)'), findsOneWidget);
    });

    testWidgets('الأسنان اللبنية والمختلطة تحافظ على FDI والاتجاه عند تبديل RTL', (tester) async {
      int? selected;
      await tester.pumpWidget(buildHarness(
        treatments: const {},
        onToothAction: (tooth, _) => selected = tooth,
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.text('لبنية (20)'));
      await tester.pumpAndSettle();

      final upper = [55, 51, 61, 65].map((tooth) => tester.getCenter(find.text('$tooth'))).toList();
      final lower = [85, 81, 71, 75].map((tooth) => tester.getCenter(find.text('$tooth'))).toList();
      expect(upper[0].dx, lessThan(upper[1].dx));
      expect(upper[1].dx, lessThan(upper[2].dx));
      expect(upper[2].dx, lessThan(upper[3].dx));
      expect(lower[0].dx, lessThan(lower[1].dx));
      expect(lower[1].dx, lessThan(lower[2].dx));
      expect(lower[2].dx, lessThan(lower[3].dx));
      expect(upper[0].dy, greaterThan(upper[1].dy));
      expect(lower[0].dy, lessThan(lower[1].dy));

      await tester.tap(find.text('55'));
      expect(selected, 55);
      await tester.tap(find.text('بالمر (1-8/A-E)'));
      await tester.pumpAndSettle();
      expect(find.text('E'), findsWidgets);
      await tester.tap(find.text('أمريكي (1-32/A-T)'));
      await tester.pumpAndSettle();
      expect(find.text('A'), findsOneWidget);
      expect(find.text('T'), findsOneWidget);

      await tester.tap(find.text('مختلطة'));
      await tester.tap(find.text('FDI'));
      await tester.pumpAndSettle();
      expect(find.text('18'), findsOneWidget);
      expect(find.text('55'), findsOneWidget);
      expect(find.text('مواضع الأسنان الدائمة'), findsNWidgets(2));
      expect(find.text('مواضع الأسنان اللبنية'), findsNWidgets(2));
      expect(find.text('مواضع محتملة للأسنان الدائمة واللبنية؛ تحقق من بزوغ كل سن قبل التسجيل.'), findsOneWidget);

      await tester.pumpWidget(buildHarness(
        treatments: const {},
        onToothAction: (tooth, _) => selected = tooth,
        direction: TextDirection.ltr,
      ));
      await tester.pumpAndSettle();
      expect(tester.getCenter(find.text('55')).dx, lessThan(tester.getCenter(find.text('65')).dx));
    });

    testWidgets('المخطط المختلط يبقى قابلاً للتمرير بعرض هاتف 320', (tester) async {
      tester.view.physicalSize = const Size(320, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(buildHarness(
        treatments: const {},
        selectedTooth: 55,
        onToothAction: (_, _) {},
        onSurfaceSelect: (_, _) {},
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.text('مختلطة'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('55'), findsOneWidget);
      expect(find.text('18'), findsOneWidget);
      final horizontalArches = find.byWidgetPredicate(
        (widget) => widget is SingleChildScrollView &&
            widget.scrollDirection == Axis.horizontal,
      );
      expect(horizontalArches, findsNWidgets(4));
      await tester.drag(horizontalArches.first, const Offset(-250, 0));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('اختيار سطح السن من الرسم يرسل السن والسطح فقط', (tester) async {
      (int, String)? selection;
      await tester.pumpWidget(buildHarness(
        treatments: const {},
        selectedTooth: 16,
        onToothAction: (_, _) {},
        onSurfaceSelect: (tooth, surface) => selection = (tooth, surface),
      ));
      await tester.pumpAndSettle();
      expect(find.text('أسطح السن 16 — اختر من الرسم'), findsOneWidget);
      await tester.ensureVisible(find.text('M'));
      await tester.tap(find.text('M'));
      expect(selection, (16, 'M'));
      await tester.ensureVisible(find.text('O'));
      await tester.tap(find.text('O'));
      expect(selection, (16, 'O'));
    });
  });
}
