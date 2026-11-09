import 'dart:typed_data';

import 'package:clinit/clinical/dicom_parser.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('محرك DICOM (مفاهيم DCMTK / OHIF / Cornerstone3D)', () {
    test('توليد وقراءة ملف DICOM اصطناعي 8-bit بنجاح', () {
      final bytes = DicomParser.createSyntheticDicom(
        rows: 64,
        cols: 64,
        bitsAllocated: 8,
        modality: 'PX',
        patientName: 'أحمد فحص أشعة',
        patientId: 'PAT-888',
      );

      final dicom = DicomParser.parse(bytes);

      expect(dicom.rows, 64);
      expect(dicom.columns, 64);
      expect(dicom.bitsAllocated, 8);
      expect(dicom.modality, 'PX');
      expect(dicom.patientName, contains('أحمد فحص أشعة'));
      expect(dicom.patientId, 'PAT-888');

      // Test RGBA rendering
      final rgba = dicom.renderRgba();
      expect(rgba.length, 64 * 64 * 4);
      // Alpha channel should be 255 for all pixels
      for (var i = 3; i < rgba.length; i += 4) {
        expect(rgba[i], 255);
      }
    });

    test('دعم 16-bit وتعديل Window/Level (Cornerstone3D WW/WC)', () {
      final bytes = DicomParser.createSyntheticDicom(
        rows: 32,
        cols: 32,
        bitsAllocated: 16,
        modality: 'CT',
        patientName: 'مريض طبقي محوري',
      );

      final dicom = DicomParser.parse(bytes);
      expect(dicom.bitsAllocated, 16);
      expect(dicom.rows, 32);

      // Render standard
      final standard = dicom.renderRgba(customWindowCenter: 2000, customWindowWidth: 4000);
      expect(standard.length, 32 * 32 * 4);

      // Render inverted
      final inverted = dicom.renderRgba(customWindowCenter: 2000, customWindowWidth: 4000, invert: true);
      expect(inverted.length, standard.length);

      // Verify invert flips intensities
      expect(inverted[0], 255 - standard[0]);
    });

    test('رفض الملفات التالفة أو غير الصالحة لحماية أمان التطبيق', () {
      // Too short
      expect(
        () => DicomParser.parse(Uint8List(50)),
        throwsA(isA<FormatException>()),
      );

      // Invalid magic prefix
      final fakeBytes = Uint8List(200);
      fakeBytes[128] = 0x41; // 'A'
      fakeBytes[129] = 0x42; // 'B'
      expect(
        () => DicomParser.parse(fakeBytes),
        throwsA(isA<FormatException>()),
      );
    });
  });
}
