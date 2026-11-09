import 'package:clinit/clinical/dicom_parser.dart';
import 'package:clinit/screens/dicom_viewer_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('عارض الأشعة الطبية DICOM Viewer (REQ-DOC-007)', () {
    testWidgets('عارض DICOM يعرض الصورة والبيانات الوصفية وأدوات المعايرة', (tester) async {
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final dicomBytes = DicomParser.createSyntheticDicom(
        rows: 64,
        cols: 64,
        modality: 'PX',
        patientName: 'سعيد الأشعة',
        patientId: 'PAT-PX-1',
      );
      final dicom = DicomParser.parse(dicomBytes);

      await tester.pumpWidget(
        MaterialApp(
          home: DicomViewerPage(dicom: dicom),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('عارض الأشعة الطبية DICOM'), findsOneWidget);
      expect(find.textContaining('PX'), findsOneWidget);
      expect(find.textContaining('سعيد الأشعة'), findsOneWidget);
      expect(find.textContaining('64×64'), findsOneWidget);

      // Verify preset chips exist
      expect(find.text('عظام وأسنان (Bone)'), findsOneWidget);
      expect(find.text('بانوراما أسنان (Dental)'), findsOneWidget);

      // Tap preset
      await tester.tap(find.text('بانوراما أسنان (Dental)'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Verify invert button
      final invertBtn = find.byTooltip('عكس الألوان (سالب)');
      expect(invertBtn, findsOneWidget);
      await tester.tap(invertBtn);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Verify measurement tool toggle
      final rulerBtn = find.byTooltip('أداة قياس المسافة (مسطرة)');
      expect(rulerBtn, findsOneWidget);
      await tester.tap(rulerBtn);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
    });
  });
}
