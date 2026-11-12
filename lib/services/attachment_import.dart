import 'dart:async';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';

/// What the bytes of an attachment really are, decided from the content and not
/// from the file name (a renamed `.exe` must not be stored as an X-ray).
enum AttachmentKind { jpeg, png, webp, pdf, dicom, unsupported }

extension AttachmentKindInfo on AttachmentKind {
  bool get isImage => this == AttachmentKind.jpeg || this == AttachmentKind.png || this == AttachmentKind.webp;

  String? get mime => switch (this) {
        AttachmentKind.jpeg => 'image/jpeg',
        AttachmentKind.png => 'image/png',
        AttachmentKind.webp => 'image/webp',
        AttachmentKind.pdf => 'application/pdf',
        AttachmentKind.dicom => 'application/dicom',
        AttachmentKind.unsupported => null,
      };

  String get extension => switch (this) {
        AttachmentKind.jpeg => 'jpg',
        AttachmentKind.png => 'png',
        AttachmentKind.webp => 'webp',
        AttachmentKind.pdf => 'pdf',
        AttachmentKind.dicom => 'dcm',
        AttachmentKind.unsupported => 'bin',
      };
}

/// Detects the attachment type from magic bytes. Pure Dart: unit-testable.
AttachmentKind sniffAttachment(List<int> b) {
  bool at(int offset, List<int> sig) {
    if (b.length < offset + sig.length) return false;
    for (var i = 0; i < sig.length; i++) {
      if (b[offset + i] != sig[i]) return false;
    }
    return true;
  }

  if (at(0, const [0xFF, 0xD8, 0xFF])) return AttachmentKind.jpeg;
  if (at(0, const [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])) return AttachmentKind.png;
  if (at(0, const [0x52, 0x49, 0x46, 0x46]) && at(8, const [0x57, 0x45, 0x42, 0x50])) return AttachmentKind.webp; // RIFF....WEBP
  if (at(0, const [0x25, 0x50, 0x44, 0x46])) return AttachmentKind.pdf; // %PDF
  if (at(128, const [0x44, 0x49, 0x43, 0x4D])) return AttachmentKind.dicom; // DICM
  return AttachmentKind.unsupported;
}

/// File name to store: keeps the user's base name but guarantees an extension that
/// matches the detected content (camera/gallery pickers often return names without
/// one, and Android content URIs may carry misleading ones).
String normalizedAttachmentName(String original, AttachmentKind kind) {
  final base = original.replaceAll('\\', '/').split('/').last.trim();
  final dot = base.lastIndexOf('.');
  final stem = dot > 0 ? base.substring(0, dot) : base;
  final ext = dot > 0 ? base.substring(dot + 1).toLowerCase() : '';
  final accepted = switch (kind) {
    AttachmentKind.jpeg => const {'jpg', 'jpeg'},
    AttachmentKind.png => const {'png'},
    AttachmentKind.webp => const {'webp'},
    AttachmentKind.pdf => const {'pdf'},
    AttachmentKind.dicom => const {'dcm', 'dicom'},
    AttachmentKind.unsupported => const <String>{},
  };
  final safeStem = stem.isEmpty ? 'attachment_${DateTime.now().millisecondsSinceEpoch}' : stem;
  return accepted.contains(ext) ? '$safeStem.$ext' : '$safeStem.${kind.extension}';
}

class PickedAttachment {
  const PickedAttachment({required this.name, required this.bytes, required this.kind});
  final String name;
  final Uint8List bytes;
  final AttachmentKind kind;
}

class AttachmentImportException implements Exception {
  const AttachmentImportException(this.message);
  final String message;
  @override
  String toString() => message;
}

enum AttachmentSource { gallery, camera, files }

/// Native pickers that return **bytes**, never a filesystem path. On Android the
/// system returns content:// documents (Storage Access Framework / Photo Picker)
/// that `dart:io File(path)` cannot open; on Windows the same API opens the native
/// file dialog.
class AttachmentImporter {
  const AttachmentImporter({this.maxBytes = 25 * 1024 * 1024});

  final int maxBytes;

  static bool get isMobile =>
      !kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);

  /// Returns null when the user cancels.
  Future<PickedAttachment?> pick(AttachmentSource source) async {
    switch (source) {
      case AttachmentSource.gallery:
      case AttachmentSource.camera:
        if (!isMobile) throw const AttachmentImportException('المعرض والكاميرا متاحان على الجوال فقط.');
        // No maxWidth/imageQuality: radiographs must not be resized or re-encoded.
        final file = await ImagePicker().pickImage(
          source: source == AttachmentSource.camera ? ImageSource.camera : ImageSource.gallery,
        );
        if (file == null) return null;
        final length = await file.length();
        _checkSize(length);
        return _finish(file.name, await _collect(file.openRead(), length));
      case AttachmentSource.files:
        // FileType.any on purpose: Android has no MIME type for .dcm, so a custom
        // extension filter would hide DICOM files. Content is validated by sniffing.
        final result = await FilePicker.platform.pickFiles(
          type: FileType.any,
          allowMultiple: false,
          withData: false,
          withReadStream: true,
        );
        if (result == null || result.files.isEmpty) return null;
        final f = result.files.single;
        _checkSize(f.size);
        final stream = f.readStream;
        if (stream == null) throw const AttachmentImportException('تعذر قراءة الملف المحدد.');
        return _finish(f.name, await _collect(stream, f.size));
    }
  }

  void _checkSize(int size) {
    if (size > maxBytes) throw AttachmentImportException('حجم الملف يتجاوز ${maxBytes ~/ (1024 * 1024)}MB');
  }

  /// Reads a stream with a hard cap so a bogus size or a huge file can never exhaust
  /// memory, and detects a transfer that ended early.
  Future<Uint8List> _collect(Stream<List<int>> stream, int expected) async {
    final builder = BytesBuilder(copy: false);
    await for (final chunk in stream) {
      builder.add(chunk);
      if (builder.length > maxBytes) {
        throw AttachmentImportException('حجم الملف يتجاوز ${maxBytes ~/ (1024 * 1024)}MB');
      }
    }
    final bytes = builder.takeBytes();
    if (expected > 0 && bytes.length != expected) {
      throw const AttachmentImportException('لم يكتمل قراءة الملف؛ أعد المحاولة.');
    }
    return bytes;
  }

  PickedAttachment _finish(String name, Uint8List bytes) {
    if (bytes.isEmpty) throw const AttachmentImportException('الملف فارغ.');
    final kind = sniffAttachment(bytes);
    if (kind == AttachmentKind.unsupported) {
      throw const AttachmentImportException('نوع الملف غير مدعوم. المسموح: JPG وPNG وWebP وPDF وDICOM.');
    }
    return PickedAttachment(name: normalizedAttachmentName(name, kind), bytes: bytes, kind: kind);
  }
}
