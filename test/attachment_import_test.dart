import 'dart:typed_data';

import 'package:clinit/clinical/dicom_parser.dart';
import 'package:clinit/services/attachment_import.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('sniffAttachment', () {
    test('detects JPG, PNG, WebP, PDF and DICOM by content', () {
      expect(sniffAttachment([0xFF, 0xD8, 0xFF, 0xE0, 0, 0]), AttachmentKind.jpeg);
      expect(sniffAttachment([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0]), AttachmentKind.png);
      final webp = Uint8List.fromList([0x52, 0x49, 0x46, 0x46, 1, 0, 0, 0, 0x57, 0x45, 0x42, 0x50]);
      expect(sniffAttachment(webp), AttachmentKind.webp);
      expect(sniffAttachment([0x25, 0x50, 0x44, 0x46, 0x2D, 0x31]), AttachmentKind.pdf);
      expect(sniffAttachment(DicomParser.createSyntheticDicom()), AttachmentKind.dicom);
    });

    test('rejects executables, empty and truncated input', () {
      expect(sniffAttachment([0x4D, 0x5A, 0x90, 0x00]), AttachmentKind.unsupported);
      expect(sniffAttachment(const []), AttachmentKind.unsupported);
      expect(sniffAttachment([0xFF, 0xD8]), AttachmentKind.unsupported);
    });
  });

  group('normalizedAttachmentName', () {
    test('keeps matching extension, fixes missing or wrong one', () {
      expect(normalizedAttachmentName('xray.JPEG', AttachmentKind.jpeg), 'xray.jpeg');
      expect(normalizedAttachmentName('image_picker_123', AttachmentKind.jpeg), 'image_picker_123.jpg');
      expect(normalizedAttachmentName('scan.exe', AttachmentKind.pdf), 'scan.pdf');
      expect(normalizedAttachmentName('a/b\\c.dcm', AttachmentKind.dicom), 'c.dcm');
    });
  });

  group('DicomParser unsupported content', () {
    Uint8List withTransferSyntax(String uid) {
      final base = DicomParser.createSyntheticDicom(rows: 8, cols: 8);
      final uidBytes = Uint8List.fromList([...uid.codeUnits, if (uid.length.isOdd) 0]);
      final meta = BytesBuilder()
        ..add(Uint8List.fromList([0x02, 0x00, 0x10, 0x00, 0x55, 0x49, uidBytes.length, 0]))
        ..add(uidBytes);
      return Uint8List.fromList([...base.sublist(0, 132), ...meta.toBytes(), ...base.sublist(132)]);
    }

    test('compressed JPEG transfer syntax is rejected, not drawn as noise', () {
      expect(() => DicomParser.parse(withTransferSyntax('1.2.840.10008.1.2.4.50')),
          throwsA(isA<DicomUnsupportedException>()));
    });

    test('explicit little endian is accepted', () {
      final image = DicomParser.parse(withTransferSyntax('1.2.840.10008.1.2.1'));
      expect(image.rows, 8);
    });

    test('truncated pixel data is rejected', () {
      final good = DicomParser.createSyntheticDicom(rows: 16, cols: 16);
      final truncated = Uint8List.sublistView(good, 0, good.length - 100);
      expect(() => DicomParser.parse(truncated), throwsA(isA<DicomUnsupportedException>()));
    });
  });
}
