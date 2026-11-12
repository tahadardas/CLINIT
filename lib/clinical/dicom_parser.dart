import 'dart:convert';
import 'dart:typed_data';

/// Pure-Dart DICOM Tag representation.
class DicomTag {
  const DicomTag(this.group, this.element);

  final int group;
  final int element;

  int get key => (group << 16) | element;

  String get hexString =>
      '(${group.toRadixString(16).padLeft(4, '0').toUpperCase()},${element.toRadixString(16).padLeft(4, '0').toUpperCase()})';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DicomTag &&
          runtimeType == other.runtimeType &&
          group == other.group &&
          element == other.element;

  @override
  int get hashCode => group.hashCode ^ element.hashCode;

  @override
  String toString() => hexString;

  // Well-known standard DICOM tags
  static const sopClassUid = DicomTag(0x0008, 0x0016);
  static const studyDate = DicomTag(0x0008, 0x0020);
  static const modality = DicomTag(0x0008, 0x0060);
  static const patientName = DicomTag(0x0010, 0x0010);
  static const patientId = DicomTag(0x0010, 0x0020);
  static const patientBirthDate = DicomTag(0x0010, 0x0030);
  static const patientSex = DicomTag(0x0010, 0x0040);
  static const studyDescription = DicomTag(0x0008, 0x1030);
  static const seriesDescription = DicomTag(0x0008, 0x103E);
  static const rows = DicomTag(0x0028, 0x0010);
  static const columns = DicomTag(0x0028, 0x0011);
  static const pixelSpacing = DicomTag(0x0028, 0x0030);
  static const bitsAllocated = DicomTag(0x0028, 0x0100);
  static const bitsStored = DicomTag(0x0028, 0x0101);
  static const highBit = DicomTag(0x0028, 0x0102);
  static const pixelRepresentation = DicomTag(0x0028, 0x0103);
  static const windowCenter = DicomTag(0x0028, 0x1050);
  static const windowWidth = DicomTag(0x0028, 0x1051);
  static const rescaleIntercept = DicomTag(0x0028, 0x1052);
  static const rescaleSlope = DicomTag(0x0028, 0x1053);
  static const photometricInterpretation = DicomTag(0x0028, 0x0004);
  static const pixelData = DicomTag(0x7FE0, 0x0010);
  static const transferSyntaxUid = DicomTag(0x0002, 0x0010);
  static const samplesPerPixel = DicomTag(0x0028, 0x0002);
}

/// A parsed DICOM element.
class DicomElement {
  const DicomElement({
    required this.tag,
    required this.vr,
    required this.bytes,
  });

  final DicomTag tag;
  final String vr;
  final Uint8List bytes;

  String get asString {
    try {
      final s = utf8.decode(bytes, allowMalformed: true).trim();
      return s.replaceAll('\x00', '');
    } catch (_) {
      return '';
    }
  }

  int? get asInt {
    if (bytes.length == 2) {
      return ByteData.sublistView(bytes).getInt16(0, Endian.little);
    }
    if (bytes.length == 4) {
      return ByteData.sublistView(bytes).getInt32(0, Endian.little);
    }
    return int.tryParse(asString);
  }

  double? get asDouble => double.tryParse(asString);
}

/// Parsed DICOM Medical Image Document.
/// Inspired by DCMTK / OHIF / Cornerstone3D architecture.
class DicomImage {
  DicomImage({
    required this.elements,
    required this.rows,
    required this.columns,
    required this.bitsAllocated,
    required this.pixelData,
    this.modality = 'DX',
    this.patientName = '',
    this.patientId = '',
    this.studyDate = '',
    this.windowCenter = 128.0,
    this.windowWidth = 256.0,
    this.pixelSpacingX = 1.0,
    this.pixelSpacingY = 1.0,
    this.photometric = 'MONOCHROME2',
  });

  final Map<int, DicomElement> elements;
  final int rows;
  final int columns;
  final int bitsAllocated;
  final Uint8List pixelData;
  final String modality;
  final String patientName;
  final String patientId;
  final String studyDate;
  final double windowCenter;
  final double windowWidth;
  final double pixelSpacingX;
  final double pixelSpacingY;
  final String photometric;

  bool get isMonochrome1 => photometric == 'MONOCHROME1';

  /// Renders grayscale 8-bit or 16-bit pixel data to an RGBA byte buffer
  /// using the Cornerstone3D Window/Level linear LUT transformation.
  Uint8List renderRgba({
    double? customWindowCenter,
    double? customWindowWidth,
    bool invert = false,
  }) {
    final wc = customWindowCenter ?? windowCenter;
    final ww = (customWindowWidth ?? windowWidth).clamp(1.0, 65535.0);

    final numPixels = rows * columns;
    final rgba = Uint8List(numPixels * 4);

    final is16Bit = bitsAllocated == 16;
    final byteData = ByteData.sublistView(pixelData);

    final halfWw = ww / 2.0;
    final low = wc - halfWw;
    final high = wc + halfWw;

    final shouldInvert = isMonochrome1 ? !invert : invert;

    for (var i = 0; i < numPixels; i++) {
      double rawVal;
      if (is16Bit) {
        if (i * 2 + 1 < pixelData.length) {
          rawVal = byteData.getUint16(i * 2, Endian.little).toDouble();
        } else {
          rawVal = 0.0;
        }
      } else {
        if (i < pixelData.length) {
          rawVal = pixelData[i].toDouble();
        } else {
          rawVal = 0.0;
        }
      }

      // Linear Window/Level transformation
      int intensity;
      if (rawVal <= low) {
        intensity = 0;
      } else if (rawVal > high) {
        intensity = 255;
      } else {
        intensity = (((rawVal - low) / ww) * 255.0).round().clamp(0, 255);
      }

      if (shouldInvert) {
        intensity = 255 - intensity;
      }

      final offset = i * 4;
      rgba[offset] = intensity;     // R
      rgba[offset + 1] = intensity; // G
      rgba[offset + 2] = intensity; // B
      rgba[offset + 3] = 255;       // Alpha
    }

    return rgba;
  }
}

/// Thrown for well-formed DICOM files this viewer cannot render faithfully
/// (compressed or big-endian transfer syntax, colour data, truncated pixels).
/// Callers must show it as "unsupported", never as a valid image.
class DicomUnsupportedException implements Exception {
  const DicomUnsupportedException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Secure pure-Dart parser for DICOM Part 10 files.
class DicomParser {
  const DicomParser._();

  /// Parse DICOM file bytes.
  static DicomImage parse(Uint8List bytes) {
    if (bytes.length < 132) {
      throw const FormatException('الملف أصغر من حجم ترويسة DICOM الصالحة (132 بايت)');
    }

    // Check DICM prefix at offset 128
    final magic = String.fromCharCodes(bytes.sublist(128, 132));
    var offset = 132;
    if (magic != 'DICM') {
      // Fallback for headerless DICOM or reject
      throw const FormatException('الملف لا يحتوي على بادئة DICM الصالحة');
    }

    final elements = <int, DicomElement>{};
    final byteData = ByteData.sublistView(bytes);

    while (offset + 8 <= bytes.length) {
      final group = byteData.getUint16(offset, Endian.little);
      final element = byteData.getUint16(offset + 2, Endian.little);
      offset += 4;

      final tag = DicomTag(group, element);

      // Check Explicit vs Implicit VR
      var vr = '';
      var length = 0;

      final c1 = bytes[offset];
      final c2 = bytes[offset + 1];
      final isAsciiVr = c1 >= 65 && c1 <= 90 && c2 >= 65 && c2 <= 90;

      if (isAsciiVr) {
        vr = String.fromCharCodes([c1, c2]);
        offset += 2;

        if (vr == 'OB' || vr == 'OW' || vr == 'OF' || vr == 'SQ' || vr == 'UT' || vr == 'UN') {
          // Reserved 2 bytes then 4-byte length
          offset += 2;
          if (offset + 4 > bytes.length) break;
          length = byteData.getUint32(offset, Endian.little);
          offset += 4;
        } else {
          // 2-byte length
          if (offset + 2 > bytes.length) break;
          length = byteData.getUint16(offset, Endian.little);
          offset += 2;
        }
      } else {
        // Implicit VR: 4-byte length
        length = byteData.getUint32(offset, Endian.little);
        offset += 4;
      }

      // Handle undefined length for PixelData or Sequences (0xFFFFFFFF)
      if (length == 0xFFFFFFFF) {
        // Read until end of stream or sequence delimiter
        length = bytes.length - offset;
      }

      if (offset + length > bytes.length) {
        length = bytes.length - offset;
      }

      final valBytes = bytes.sublist(offset, offset + length);
      elements[tag.key] = DicomElement(tag: tag, vr: vr, bytes: valBytes);
      offset += length;

      if (tag == DicomTag.pixelData) {
        // We reached pixel data; stop parsing further
        break;
      }
    }

    // Extract core imaging fields
    final rowsElem = elements[DicomTag.rows.key];
    final colsElem = elements[DicomTag.columns.key];
    final bitsElem = elements[DicomTag.bitsAllocated.key];
    final pixelElem = elements[DicomTag.pixelData.key];

    final rows = rowsElem?.asInt ?? 256;
    final cols = colsElem?.asInt ?? 256;
    final bits = bitsElem?.asInt ?? 8;

    // Only uncompressed little-endian monochrome 8/16-bit data can be rendered by
    // renderRgba. Anything else must be rejected rather than drawn as noise.
    final syntax = elements[DicomTag.transferSyntaxUid.key]?.asString.trim() ?? '';
    const supportedSyntaxes = {
      '', // absent in minimal/synthetic files: treated as little endian
      '1.2.840.10008.1.2', // Implicit VR Little Endian
      '1.2.840.10008.1.2.1', // Explicit VR Little Endian
    };
    if (!supportedSyntaxes.contains(syntax)) {
      throw DicomUnsupportedException(
        'صيغة نقل DICOM غير مدعومة ($syntax): الملف مضغوط أو Big Endian ولا يمكن عرضه بدقة.',
      );
    }
    final samples = elements[DicomTag.samplesPerPixel.key]?.asInt ?? 1;
    if (samples != 1) {
      throw const DicomUnsupportedException('صور DICOM الملونة (RGB) غير مدعومة في العارض الحالي.');
    }
    if (bits != 8 && bits != 16) {
      throw DicomUnsupportedException('عمق البت $bits غير مدعوم (المدعوم: 8 و16).');
    }
    if (rows <= 0 || cols <= 0 || rows > 16384 || cols > 16384) {
      throw const DicomUnsupportedException('أبعاد صورة DICOM غير صالحة أو كبيرة جداً.');
    }
    if (pixelElem == null) {
      throw const DicomUnsupportedException('ملف DICOM لا يحتوي على بيانات بكسل.');
    }
    final pixelData = pixelElem.bytes;
    if (pixelData.length < rows * cols * (bits == 16 ? 2 : 1)) {
      throw const DicomUnsupportedException('بيانات البكسل ناقصة أو مضغوطة؛ لا يمكن عرض الملف كصورة صحيحة.');
    }

    // Modality & patient metadata
    final modality = elements[DicomTag.modality.key]?.asString ?? 'DX';
    final patientName = elements[DicomTag.patientName.key]?.asString ?? '';
    final patientId = elements[DicomTag.patientId.key]?.asString ?? '';
    final studyDate = elements[DicomTag.studyDate.key]?.asString ?? '';
    final photometric = elements[DicomTag.photometricInterpretation.key]?.asString ?? 'MONOCHROME2';

    // Window Width & Center defaults
    final wc = elements[DicomTag.windowCenter.key]?.asDouble ??
        (bits == 16 ? 2048.0 : 128.0);
    final ww = elements[DicomTag.windowWidth.key]?.asDouble ??
        (bits == 16 ? 4096.0 : 256.0);

    // Pixel Spacing
    var spX = 1.0;
    var spY = 1.0;
    final spacingStr = elements[DicomTag.pixelSpacing.key]?.asString;
    if (spacingStr != null && spacingStr.contains(r'\')) {
      final parts = spacingStr.split(r'\');
      spX = double.tryParse(parts[0]) ?? 1.0;
      if (parts.length > 1) {
        spY = double.tryParse(parts[1]) ?? 1.0;
      }
    }

    return DicomImage(
      elements: elements,
      rows: rows,
      columns: cols,
      bitsAllocated: bits,
      pixelData: pixelData,
      modality: modality,
      patientName: patientName,
      patientId: patientId,
      studyDate: studyDate,
      windowCenter: wc,
      windowWidth: ww,
      pixelSpacingX: spX,
      pixelSpacingY: spY,
      photometric: photometric,
    );
  }

  /// Helper to create a synthetic dental/medical DICOM Part 10 byte array
  /// for automated tests, demonstrations, and fixture validation.
  static Uint8List createSyntheticDicom({
    int rows = 64,
    int cols = 64,
    int bitsAllocated = 8,
    String modality = 'DX',
    String patientName = 'مريض تجريبي',
    String patientId = 'PAT-001',
    String studyDate = '20261109',
  }) {
    final builder = BytesBuilder();

    // 128 bytes preamble
    builder.add(List<int>.filled(128, 0));
    // DICM magic
    builder.add(utf8.encode('DICM'));

    void addElement(int group, int element, String vr, Uint8List data) {
      final bd = ByteData(8);
      bd.setUint16(0, group, Endian.little);
      bd.setUint16(2, element, Endian.little);
      final vrBytes = utf8.encode(vr);
      bd.setUint8(4, vrBytes[0]);
      bd.setUint8(5, vrBytes[1]);

      if (vr == 'OB' || vr == 'OW') {
        bd.setUint16(6, 0, Endian.little);
        builder.add(bd.buffer.asUint8List(0, 8));
        final lenBd = ByteData(4)..setUint32(0, data.length, Endian.little);
        builder.add(lenBd.buffer.asUint8List());
      } else {
        bd.setUint16(6, data.length, Endian.little);
        builder.add(bd.buffer.asUint8List(0, 8));
      }
      builder.add(data);
    }

    void addString(int group, int element, String vr, String text) {
      var bytes = utf8.encode(text);
      if (bytes.length.isOdd) {
        bytes = Uint8List.fromList([...bytes, 0x20]); // DICOM even length padding
      }
      addElement(group, element, vr, Uint8List.fromList(bytes));
    }

    void addUint16(int group, int element, int value) {
      final bd = ByteData(2)..setUint16(0, value, Endian.little);
      addElement(group, element, 'US', bd.buffer.asUint8List());
    }

    // Add metadata
    addString(0x0008, 0x0060, 'CS', modality);
    addString(0x0008, 0x0020, 'DA', studyDate);
    addString(0x0010, 0x0010, 'PN', patientName);
    addString(0x0010, 0x0020, 'LO', patientId);
    addString(0x0028, 0x0004, 'CS', 'MONOCHROME2');

    addUint16(0x0028, 0x0010, rows);
    addUint16(0x0028, 0x0011, cols);
    addUint16(0x0028, 0x0100, bitsAllocated);
    addUint16(0x0028, 0x0101, bitsAllocated);
    addUint16(0x0028, 0x0102, bitsAllocated - 1);

    addString(0x0028, 0x1050, 'DS', bitsAllocated == 16 ? '2048' : '128');
    addString(0x0028, 0x1051, 'DS', bitsAllocated == 16 ? '4096' : '256');

    // Generate gradient synthetic dental pixel data
    final numPixels = rows * cols;
    Uint8List pixels;
    if (bitsAllocated == 16) {
      pixels = Uint8List(numPixels * 2);
      final bd = ByteData.sublistView(pixels);
      for (var y = 0; y < rows; y++) {
        for (var x = 0; x < cols; x++) {
          final idx = y * cols + x;
          final val = ((x + y) / (rows + cols) * 4000).toInt();
          bd.setUint16(idx * 2, val, Endian.little);
        }
      }
    } else {
      pixels = Uint8List(numPixels);
      for (var y = 0; y < rows; y++) {
        for (var x = 0; x < cols; x++) {
          final idx = y * cols + x;
          pixels[idx] = ((x + y) / (rows + cols) * 255).toInt();
        }
      }
    }

    addElement(0x7FE0, 0x0010, bitsAllocated == 16 ? 'OW' : 'OB', pixels);

    return builder.toBytes();
  }
}
