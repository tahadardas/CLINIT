import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../clinical/dicom_parser.dart';
import '../ui/theme.dart';

/// عارض صور الأشعة DICOM الطبي
/// مستوحى من: OHIF Viewer + Cornerstone3D + DCMTK
/// REQ-DOC-007
class DicomViewerPage extends StatefulWidget {
  const DicomViewerPage({
    super.key,
    required this.dicom,
    this.title = 'عارض الأشعة الطبية DICOM',
  });

  final DicomImage dicom;
  final String title;

  @override
  State<DicomViewerPage> createState() => _DicomViewerPageState();
}

class _DicomViewerPageState extends State<DicomViewerPage> {
  late double _windowCenter;
  late double _windowWidth;
  bool _invert = false;
  bool _measurementMode = false;
  Offset? _measureStart;
  Offset? _measureEnd;

  ui.Image? _renderedImage;
  bool _isRendering = false;

  @override
  void initState() {
    super.initState();
    _windowCenter = widget.dicom.windowCenter;
    _windowWidth = widget.dicom.windowWidth;
    _renderBitmap();
  }

  bool _renderQueued = false;
  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    _renderedImage?.dispose();
    _renderedImage = null;
    super.dispose();
  }

  /// Renders the current window/level. A request that arrives mid-render is queued
  /// (not dropped) so the final bitmap always matches the final slider state.
  Future<void> _renderBitmap() async {
    if (_isRendering) {
      _renderQueued = true;
      return;
    }
    _isRendering = true;
    try {
      do {
        _renderQueued = false;
        final rgba = widget.dicom.renderRgba(
          customWindowCenter: _windowCenter,
          customWindowWidth: _windowWidth,
          invert: _invert,
        );
        final buffer = await ui.ImmutableBuffer.fromUint8List(rgba);
        final descriptor = ui.ImageDescriptor.raw(
          buffer,
          width: widget.dicom.columns,
          height: widget.dicom.rows,
          pixelFormat: ui.PixelFormat.rgba8888,
        );
        ui.Codec? codec;
        try {
          codec = await descriptor.instantiateCodec();
          final frame = await codec.getNextFrame();
          if (_disposed) {
            frame.image.dispose();
            return;
          }
          final previous = _renderedImage;
          setState(() => _renderedImage = frame.image);
          // The old image is still referenced by the current frame; free it after repaint.
          WidgetsBinding.instance.addPostFrameCallback((_) => previous?.dispose());
        } finally {
          codec?.dispose();
          descriptor.dispose();
          buffer.dispose();
        }
      } while (_renderQueued && !_disposed);
    } finally {
      _isRendering = false;
    }
  }

  void _resetWindowing() {
    setState(() {
      _windowCenter = widget.dicom.windowCenter;
      _windowWidth = widget.dicom.windowWidth;
      _invert = false;
      _measureStart = null;
      _measureEnd = null;
    });
    _renderBitmap();
  }

  void _applyPreset(double wc, double ww) {
    setState(() {
      _windowCenter = wc;
      _windowWidth = ww;
    });
    _renderBitmap();
  }

  double? get _measuredDistanceMm {
    if (_measureStart == null || _measureEnd == null) return null;
    final dx = (_measureEnd!.dx - _measureStart!.dx) * widget.dicom.pixelSpacingX;
    final dy = (_measureEnd!.dy - _measureStart!.dy) * widget.dicom.pixelSpacingY;
    return math.sqrt(dx * dx + dy * dy);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;

    return Scaffold(
      backgroundColor: const Color(0xFF0F172A), // Darkroom viewer background
      appBar: AppBar(
        backgroundColor: const Color(0xFF1E293B),
        foregroundColor: Colors.white,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
            Text(
              '${widget.dicom.modality} · ${widget.dicom.patientName.isEmpty ? 'مريض مجهول' : widget.dicom.patientName} (${widget.dicom.columns}×${widget.dicom.rows})',
              style: const TextStyle(fontSize: 12, color: Colors.white70),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: Icon(_invert ? Icons.invert_colors : Icons.invert_colors_off),
            tooltip: 'عكس الألوان (سالب)',
            onPressed: () {
              setState(() => _invert = !_invert);
              _renderBitmap();
            },
          ),
          IconButton(
            icon: Icon(Icons.straighten, color: _measurementMode ? Colors.amber : Colors.white),
            tooltip: 'أداة قياس المسافة (مسطرة)',
            onPressed: () {
              setState(() {
                _measurementMode = !_measurementMode;
                _measureStart = null;
                _measureEnd = null;
              });
            },
          ),
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'إعادة ضبط العرض',
            onPressed: _resetWindowing,
          ),
        ],
      ),
      body: Directionality(
        textDirection: TextDirection.rtl,
        child: Column(
          children: [
            // ── Preset Tool bar ───────────────────────────────────────────
            Container(
              color: const Color(0xFF1E293B),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    const Text('معايرة مسبقة: ', style: TextStyle(color: Colors.white70, fontSize: 12)),
                    const SizedBox(width: 8),
                    _presetChip('عظام وأسنان (Bone)', 1500, 3000),
                    _presetChip('أنسجة رخوة (Soft Tissue)', 40, 400),
                    _presetChip('بانوراما أسنان (Dental)', 2000, 4000),
                    _presetChip('كامل النطاق (Full)', 2048, 4096),
                  ],
                ),
              ),
            ),
            // ── Main Image Viewport ────────────────────────────────────────
            Expanded(
              child: Center(
                child: _renderedImage == null
                    ? const Text('جاري معالجة صورة DICOM...', style: TextStyle(color: Colors.white70))
                    : GestureDetector(
                        onPanStart: _measurementMode
                            ? (details) => setState(() {
                                  _measureStart = details.localPosition;
                                  _measureEnd = details.localPosition;
                                })
                            : null,
                        onPanUpdate: _measurementMode
                            ? (details) => setState(() => _measureEnd = details.localPosition)
                            : null,
                        child: InteractiveViewer(
                          panEnabled: !_measurementMode,
                          scaleEnabled: !_measurementMode,
                          minScale: 0.5,
                          maxScale: 10.0,
                          child: CustomPaint(
                            size: Size(widget.dicom.columns.toDouble(), widget.dicom.rows.toDouble()),
                            painter: _DicomPainter(
                              image: _renderedImage!,
                              measureStart: _measureStart,
                              measureEnd: _measureEnd,
                              distanceMm: _measuredDistanceMm,
                            ),
                          ),
                        ),
                      ),
              ),
            ),
            // ── Controls Drawer (WW / WC Sliders) ─────────────────────────
            Container(
              color: const Color(0xFF1E293B),
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.brightness_6, color: Colors.white70, size: 20),
                      const SizedBox(width: 8),
                      Text('مركز النافذة (WC): ${_windowCenter.round()}', style: const TextStyle(color: Colors.white, fontSize: 12)),
                      Expanded(
                        child: Slider(
                          value: _windowCenter.clamp(-1000.0, 4000.0),
                          min: -1000,
                          max: 4000,
                          activeColor: tokens.primary,
                          onChanged: (v) {
                            setState(() => _windowCenter = v);
                            _renderBitmap();
                          },
                        ),
                      ),
                    ],
                  ),
                  Row(
                    children: [
                      const Icon(Icons.contrast, color: Colors.white70, size: 20),
                      const SizedBox(width: 8),
                      Text('عرض النافذة (WW): ${_windowWidth.round()}', style: const TextStyle(color: Colors.white, fontSize: 12)),
                      Expanded(
                        child: Slider(
                          value: _windowWidth.clamp(1.0, 8000.0),
                          min: 1,
                          max: 8000,
                          activeColor: tokens.primary,
                          onChanged: (v) {
                            setState(() => _windowWidth = v);
                            _renderBitmap();
                          },
                        ),
                      ),
                    ],
                  ),
                  if (_measuredDistanceMm != null)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                      decoration: BoxDecoration(
                        color: Colors.amber.withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        'المسافة المقاسة: ${_measuredDistanceMm!.toStringAsFixed(1)} مم',
                        style: const TextStyle(color: Colors.amber, fontWeight: FontWeight.bold, fontSize: 13),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _presetChip(String label, double wc, double ww) {
    return Padding(
      padding: const EdgeInsets.only(left: 8),
      child: ActionChip(
        label: Text(label, style: const TextStyle(fontSize: 11, color: Colors.white)),
        backgroundColor: const Color(0xFF334155),
        onPressed: () => _applyPreset(wc, ww),
      ),
    );
  }
}

class _DicomPainter extends CustomPainter {
  const _DicomPainter({
    required this.image,
    this.measureStart,
    this.measureEnd,
    this.distanceMm,
  });

  final ui.Image image;
  final Offset? measureStart;
  final Offset? measureEnd;
  final double? distanceMm;

  @override
  void paint(Canvas canvas, Size size) {
    final src = Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble());
    final dst = Rect.fromLTWH(0, 0, size.width, size.height);
    canvas.drawImageRect(image, src, dst, Paint());

    // Draw measurement overlay (Cornerstone3D style ruler)
    if (measureStart != null && measureEnd != null) {
      final linePaint = Paint()
        ..color = Colors.amber
        ..strokeWidth = 2.0
        ..style = PaintingStyle.stroke;

      final pointPaint = Paint()
        ..color = Colors.amber
        ..style = PaintingStyle.fill;

      canvas.drawLine(measureStart!, measureEnd!, linePaint);
      canvas.drawCircle(measureStart!, 4, pointPaint);
      canvas.drawCircle(measureEnd!, 4, pointPaint);

      if (distanceMm != null) {
        final mid = Offset(
          (measureStart!.dx + measureEnd!.dx) / 2,
          (measureStart!.dy + measureEnd!.dy) / 2 - 10,
        );
        final tp = TextPainter(
          text: TextSpan(
            text: '${distanceMm!.toStringAsFixed(1)} mm',
            style: const TextStyle(
              color: Colors.amber,
              fontSize: 12,
              fontWeight: FontWeight.bold,
              backgroundColor: Colors.black87,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, mid);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DicomPainter oldDelegate) =>
      oldDelegate.image != image ||
      oldDelegate.measureStart != measureStart ||
      oldDelegate.measureEnd != measureEnd;
}
