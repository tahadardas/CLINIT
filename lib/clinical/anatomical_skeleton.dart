import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../domain/models.dart';
import '../domain/rules.dart';
import 'skeleton_data.dart';

/// Interactive Anatomical Human Skeleton Chart Widget.
/// Renders an authentic, medical-grade vector diagram of the human skeletal system
/// based on genuine anatomical curves with region filtering, hover tooltips,
/// clinical color coding, interactive zoom/pan, and vector hit-testing.
class AnatomicalSkeletonView extends StatefulWidget {
  const AnatomicalSkeletonView({
    super.key,
    required this.boneRecords,
    required this.procedures,
    this.selectedBoneId,
    required this.onBoneSelected,
    this.filterRegion = 'all',
  });

  final List<OrthopedicBoneRecord> boneRecords;
  final List<OrthopedicProcedure> procedures;
  final String? selectedBoneId;
  final ValueChanged<String> onBoneSelected;
  final String filterRegion;

  @override
  State<AnatomicalSkeletonView> createState() => _AnatomicalSkeletonViewState();
}

class _AnatomicalSkeletonViewState extends State<AnatomicalSkeletonView> {
  String? _hoveredBoneId;
  final TransformationController _transformController = TransformationController();

  Map<String, OrthopedicBoneRecord> get _boneRecordMap {
    final map = <String, OrthopedicBoneRecord>{};
    for (final r in widget.boneRecords) {
      if (r.status != 'resolved') {
        map[r.boneId] = r;
      }
    }
    return map;
  }

  Map<String, int> get _procCountMap {
    final map = <String, int>{};
    for (final p in widget.procedures) {
      map[p.boneId] = (map[p.boneId] ?? 0) + 1;
    }
    return map;
  }

  Color _colorForBone(String boneId) {
    if (widget.selectedBoneId == boneId) {
      return const Color(0xFF0F766E); // Medical teal selection
    }
    final record = _boneRecordMap[boneId];
    if (record == null) {
      return const Color(0xFFCBD5E1); // Clean anatomical bone slate
    }
    return switch (record.conditionType) {
      'fracture' => const Color(0xFFEF4444), // Fracture crimson
      'dislocation' => const Color(0xFFF97316), // Dislocation orange
      'osteoarthritis' => const Color(0xFF8B5CF6), // Arthritis purple
      'contusion' => const Color(0xFF3B82F6), // Contusion blue
      'deformity' => const Color(0xFFEC4899), // Pink
      'osteoporosis' => const Color(0xFFEAB308), // Yellow amber
      'sprain' => const Color(0xFF14B8A6), // Cyan teal
      _ => const Color(0xFFCBD5E1),
    };
  }

  @override
  void dispose() {
    _transformController.dispose();
    super.dispose();
  }

  void _resetZoom() {
    _transformController.value = Matrix4.identity();
  }

  void _zoomIn() {
    final matrix = _transformController.value.clone()..scaleByDouble(1.25, 1.25, 1.0, 1.0);
    _transformController.value = matrix;
  }

  void _zoomOut() {
    final matrix = _transformController.value.clone()..scaleByDouble(0.8, 0.8, 1.0, 1.0);
    _transformController.value = matrix;
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final height = constraints.maxHeight.isFinite ? constraints.maxHeight : 650.0;

        return Stack(
          alignment: Alignment.center,
          children: [
            Container(
              width: width,
              height: height,
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: InteractiveViewer(
                  transformationController: _transformController,
                  boundaryMargin: const EdgeInsets.all(80),
                  minScale: 0.6,
                  maxScale: 4.0,
                  child: Center(
                    child: SizedBox(
                      width: width,
                      height: height,
                      child: MouseRegion(
                        onHover: (event) {
                          final hit = _hitTest(event.localPosition, Size(width, height));
                          if (hit != _hoveredBoneId) {
                            setState(() => _hoveredBoneId = hit);
                          }
                        },
                        onExit: (_) {
                          if (_hoveredBoneId != null) {
                            setState(() => _hoveredBoneId = null);
                          }
                        },
                        child: GestureDetector(
                          onTapUp: (details) {
                            final hit = _hitTest(details.localPosition, Size(width, height));
                            if (hit != null) {
                              widget.onBoneSelected(hit);
                            }
                          },
                          child: CustomPaint(
                            size: Size(width, height),
                            painter: _RealisticSkeletonPainter(
                              selectedBoneId: widget.selectedBoneId,
                              hoveredBoneId: _hoveredBoneId,
                              boneRecordMap: _boneRecordMap,
                              procCountMap: _procCountMap,
                              filterRegion: widget.filterRegion,
                              getColor: _colorForBone,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),

            // Zoom & Controls toolbar (top-left)
            Positioned(
              top: 12,
              left: 12,
              child: Container(
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.92),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                  boxShadow: const [
                    BoxShadow(color: Colors.black12, blurRadius: 6, offset: Offset(0, 2)),
                  ],
                ),
                padding: const EdgeInsets.all(4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      icon: const Icon(Icons.zoom_in, size: 20, color: Color(0xFF164E63)),
                      tooltip: 'تكبير',
                      visualDensity: VisualDensity.compact,
                      onPressed: _zoomIn,
                    ),
                    IconButton(
                      icon: const Icon(Icons.zoom_out, size: 20, color: Color(0xFF164E63)),
                      tooltip: 'تصغير',
                      visualDensity: VisualDensity.compact,
                      onPressed: _zoomOut,
                    ),
                    IconButton(
                      icon: const Icon(Icons.restart_alt, size: 20, color: Color(0xFF164E63)),
                      tooltip: 'إعادة ضبط العرض',
                      visualDensity: VisualDensity.compact,
                      onPressed: _resetZoom,
                    ),
                  ],
                ),
              ),
            ),

            // Active hovered bone tooltip
            if (_hoveredBoneId != null)
              Positioned(
                bottom: 16,
                child: _buildHoverBadge(_hoveredBoneId!),
              ),
          ],
        );
      },
    );
  }

  Widget _buildHoverBadge(String boneId) {
    final nameAr = OrthopedicRules.boneName(boneId);
    final nameEn = OrthopedicRules.boneNameEn(boneId);
    final record = _boneRecordMap[boneId];
    final procCount = _procCountMap[boneId] ?? 0;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFF164E63).withValues(alpha: 0.95),
        borderRadius: BorderRadius.circular(24),
        boxShadow: const [
          BoxShadow(
            color: Colors.black26,
            blurRadius: 10,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.touch_app_rounded, color: Colors.white, size: 18),
          const SizedBox(width: 8),
          Text(
            nameAr,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.bold,
              fontSize: 14,
            ),
          ),
          const SizedBox(width: 6),
          Text(
            '($nameEn)',
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.75),
              fontSize: 12,
            ),
          ),
          if (record != null) ...[
            const SizedBox(width: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: _colorForBone(boneId).withValues(alpha: 0.85),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                record.conditionLabel,
                style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
              ),
            ),
          ],
          if (procCount > 0) ...[
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: Colors.amber.shade700,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                '$procCount إجراءات',
                style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// Maps canvas tap or hover offset into anatomical bone ID via exact vector boundaries.
  String? _hitTest(Offset pos, Size size) {
    const vbW = SkeletonAnatomicalData.viewBoxWidth;
    const vbH = SkeletonAnatomicalData.viewBoxHeight;
    final scale = math.min(size.width / vbW, size.height / vbH);
    final offsetX = (size.width - vbW * scale) / 2;
    final offsetY = (size.height - vbH * scale) / 2;

    final svgX = (pos.dx - offsetX) / scale;
    final svgY = (pos.dy - offsetY) / scale;
    final svgPos = Offset(svgX, svgY);

    if (svgX < -20 || svgX > vbW + 20 || svgY < -20 || svgY > vbH + 20) {
      return null;
    }

    bool regionMatches(String boneId) {
      if (widget.filterRegion == 'all') return true;
      final region = OrthopedicRules.boneRegion(boneId);
      return region == widget.filterRegion || boneId.startsWith('joint_');
    }

    // 1. First priority: Major joints (small targeted articulation points)
    for (final entry in SkeletonAnatomicalData.jointCoordinates.entries) {
      final jointId = entry.key;
      if (!regionMatches(jointId)) continue;
      final center = entry.value;
      if ((svgPos - center).distanceSquared <= 14 * 14) {
        return jointId;
      }
    }

    // 2. Second priority: Exact vector path hit-testing
    final paths = _RealisticSkeletonPainter.parsedPaths;

    // Fast check for Pelvis Common ring
    final pelvisCommon = paths['pelvis_common'];
    if (pelvisCommon != null && pelvisCommon.contains(svgPos)) {
      final side = svgPos.dx < SkeletonAnatomicalData.midlineX ? 'pelvis_r' : 'pelvis_l';
      if (regionMatches(side)) return side;
    }

    // Check individual bone paths
    for (final entry in SkeletonAnatomicalData.boneBoundingBoxes.entries) {
      final boneId = entry.key;
      if (boneId == 'pelvis_common') continue;
      if (!regionMatches(boneId)) continue;

      final bbox = entry.value.inflate(4.0);
      if (bbox.contains(svgPos)) {
        final path = paths[boneId];
        if (path != null && path.contains(svgPos)) {
          return boneId;
        }
      }
    }

    // 3. Fallback: Nearest bone centroid within reasonable proximity (18 viewBox units)
    String? closestBone;
    double minDistanceSq = 18 * 18;
    for (final entry in SkeletonAnatomicalData.boneCentroids.entries) {
      final boneId = entry.key;
      if (boneId == 'pelvis_common') continue;
      if (!regionMatches(boneId)) continue;
      final distSq = (svgPos - entry.value).distanceSquared;
      if (distSq < minDistanceSq) {
        minDistanceSq = distSq;
        closestBone = boneId;
      }
    }

    return closestBone;
  }
}

/// Lightweight, zero-allocation SVG path command scanner for 'M', 'C', and 'z'.
class _SvgPathScanner {
  _SvgPathScanner(this.data);
  final String data;
  int _index = 0;

  double _nextDouble() {
    final len = data.length;
    // Skip whitespace AND commas (ASCII 44)
    while (_index < len && (data.codeUnitAt(_index) <= 32 || data.codeUnitAt(_index) == 44)) {
      _index++;
    }
    if (_index >= len) return 0.0;
    final start = _index;
    final firstChar = data.codeUnitAt(_index);
    if (firstChar == 45 /* - */ || firstChar == 43 /* + */) {
      _index++;
    }
    while (_index < len) {
      final c = data.codeUnitAt(_index);
      if ((c >= 48 && c <= 57) || c == 46 /* . */ || c == 101 /* e */ || c == 69 /* E */) {
        _index++;
      } else {
        break;
      }
    }
    return double.tryParse(data.substring(start, _index)) ?? 0.0;
  }

  Path parse() {
    final path = Path();
    final len = data.length;
    while (_index < len) {
      final c = data.codeUnitAt(_index);
      if (c <= 32 || c == 44) {
        _index++;
        continue;
      }
      if (c == 77 /* M */) {
        _index++;
        final x = _nextDouble();
        final y = _nextDouble();
        path.moveTo(x, y);
      } else if (c == 67 /* C */) {
        _index++;
        final x1 = _nextDouble();
        final y1 = _nextDouble();
        final x2 = _nextDouble();
        final y2 = _nextDouble();
        final x3 = _nextDouble();
        final y3 = _nextDouble();
        path.cubicTo(x1, y1, x2, y2, x3, y3);
      } else if (c == 122 /* z */ || c == 90 /* Z */) {
        _index++;
        path.close();
      } else {
        _index++;
      }
    }
    return path;
  }
}

/// Custom painter for rendering the authentic, realistic human skeleton diagram.
class _RealisticSkeletonPainter extends CustomPainter {
  _RealisticSkeletonPainter({
    required this.selectedBoneId,
    required this.hoveredBoneId,
    required this.boneRecordMap,
    required this.procCountMap,
    required this.filterRegion,
    required this.getColor,
  });

  final String? selectedBoneId;
  final String? hoveredBoneId;
  final Map<String, OrthopedicBoneRecord> boneRecordMap;
  final Map<String, int> procCountMap;
  final String filterRegion;
  final Color Function(String boneId) getColor;

  static Map<String, Path>? _cachedPaths;

  static Map<String, Path> get parsedPaths {
    if (_cachedPaths != null) return _cachedPaths!;
    final map = <String, Path>{};
    for (final entry in SkeletonAnatomicalData.rawSvgPaths.entries) {
      map[entry.key] = _SvgPathScanner(entry.value).parse();
    }
    _cachedPaths = map;
    return map;
  }

  @override
  void paint(Canvas canvas, Size size) {
    const vbW = SkeletonAnatomicalData.viewBoxWidth;
    const vbH = SkeletonAnatomicalData.viewBoxHeight;
    final scale = math.min(size.width / vbW, size.height / vbH);
    final offsetX = (size.width - vbW * scale) / 2;
    final offsetY = (size.height - vbH * scale) / 2;

    canvas.save();
    canvas.translate(offsetX, offsetY);
    canvas.scale(scale, scale);

    // Subtle anatomical midline
    final midlinePaint = Paint()
      ..color = const Color(0xFFE2E8F0).withValues(alpha: 0.6)
      ..strokeWidth = 1.0;
    canvas.drawLine(
      const Offset(SkeletonAnatomicalData.midlineX, 20),
      const Offset(SkeletonAnatomicalData.midlineX, 830),
      midlinePaint,
    );

    final paths = parsedPaths;

    // 1. Paint all regular bones
    for (final entry in paths.entries) {
      final boneId = entry.key;
      if (boneId == 'pelvis_common') continue;

      final path = entry.value;
      final region = OrthopedicRules.boneRegion(boneId);
      final isRegionActive = filterRegion == 'all' || region == filterRegion;
      final isSelected = selectedBoneId == boneId;
      final isHovered = hoveredBoneId == boneId;
      final baseColor = getColor(boneId);

      _paintBonePath(
        canvas: canvas,
        path: path,
        baseColor: baseColor,
        isSelected: isSelected,
        isHovered: isHovered,
        isRegionActive: isRegionActive,
      );
    }

    // 2. Paint Pelvis Common Ring (split cleanly at midline)
    final pelvisCommon = paths['pelvis_common'];
    if (pelvisCommon != null) {
      final isRegionActive = filterRegion == 'all' || filterRegion == 'pelvis';

      // Right Hemipelvis portion (Patient Right is x <= midline)
      canvas.save();
      canvas.clipRect(const Rect.fromLTRB(0, 0, SkeletonAnatomicalData.midlineX, 900));
      _paintBonePath(
        canvas: canvas,
        path: pelvisCommon,
        baseColor: getColor('pelvis_r'),
        isSelected: selectedBoneId == 'pelvis_r',
        isHovered: hoveredBoneId == 'pelvis_r',
        isRegionActive: isRegionActive,
      );
      canvas.restore();

      // Left Hemipelvis portion (Patient Left is x > midline)
      canvas.save();
      canvas.clipRect(const Rect.fromLTRB(SkeletonAnatomicalData.midlineX, 0, 500, 900));
      _paintBonePath(
        canvas: canvas,
        path: pelvisCommon,
        baseColor: getColor('pelvis_l'),
        isSelected: selectedBoneId == 'pelvis_l',
        isHovered: hoveredBoneId == 'pelvis_l',
        isRegionActive: isRegionActive,
      );
      canvas.restore();
    }

    // 3. Paint Major Joint articulation hotspots
    for (final entry in SkeletonAnatomicalData.jointCoordinates.entries) {
      final jointId = entry.key;
      final center = entry.value;
      final isSelected = selectedBoneId == jointId;
      final isHovered = hoveredBoneId == jointId;
      final record = boneRecordMap[jointId];
      final procCount = procCountMap[jointId] ?? 0;
      final color = getColor(jointId);

      _paintJoint(
        canvas: canvas,
        center: center,
        color: color,
        isSelected: isSelected,
        isHovered: isHovered,
        hasCondition: record != null,
        procCount: procCount,
      );
    }

    // 4. Paint Procedure & Condition Badges at bone centroids
    for (final entry in SkeletonAnatomicalData.boneCentroids.entries) {
      final boneId = entry.key;
      if (boneId == 'pelvis_common') continue;

      final procCount = procCountMap[boneId] ?? 0;
      final record = boneRecordMap[boneId];
      if (procCount == 0 && record == null) continue;

      final center = entry.value;
      _paintBoneBadge(
        canvas: canvas,
        center: center,
        record: record,
        procCount: procCount,
      );
    }

    canvas.restore();
  }

  void _paintBonePath({
    required Canvas canvas,
    required Path path,
    required Color baseColor,
    required bool isSelected,
    required bool isHovered,
    required bool isRegionActive,
  }) {
    final double opacity = isRegionActive ? 1.0 : 0.22;

    // Fill
    final effectiveColor = isSelected
        ? const Color(0xFF0F766E).withValues(alpha: 0.9 * opacity)
        : (isHovered
            ? const Color(0xFF0EA5E9).withValues(alpha: 0.75 * opacity)
            : baseColor.withValues(alpha: 0.88 * opacity));

    final fillPaint = Paint()
      ..color = effectiveColor
      ..style = PaintingStyle.fill;
    canvas.drawPath(path, fillPaint);

    // Anatomical outline
    final strokeColor = isSelected
        ? const Color(0xFF115E59).withValues(alpha: opacity)
        : (isHovered
            ? const Color(0xFF0284C7).withValues(alpha: opacity)
            : const Color(0xFF334155).withValues(alpha: 0.9 * opacity));

    final strokePaint = Paint()
      ..color = strokeColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = isSelected ? 2.5 : (isHovered ? 2.0 : 1.2)
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    canvas.drawPath(path, strokePaint);

    // Hover / Selection glow
    if (isSelected || isHovered) {
      final glowPaint = Paint()
        ..color = (isSelected ? const Color(0xFF0F766E) : const Color(0xFF38BDF8)).withValues(alpha: 0.3)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4.5
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3);
      canvas.drawPath(path, glowPaint);
    }
  }

  void _paintJoint({
    required Canvas canvas,
    required Offset center,
    required Color color,
    required bool isSelected,
    required bool isHovered,
    required bool hasCondition,
    required int procCount,
  }) {
    final double radius = isSelected ? 10.0 : (isHovered ? 9.0 : 7.0);

    // Outer articulation ring
    final ringPaint = Paint()
      ..color = isSelected
          ? const Color(0xFF0F766E)
          : (isHovered
              ? const Color(0xFF0EA5E9)
              : (hasCondition ? color : const Color(0xFF64748B).withValues(alpha: 0.55)))
      ..style = PaintingStyle.stroke
      ..strokeWidth = isSelected || isHovered ? 2.5 : 1.5;
    canvas.drawCircle(center, radius, ringPaint);

    // Inner target disc
    final discPaint = Paint()
      ..color = isSelected
          ? const Color(0xFF0F766E)
          : (isHovered
              ? const Color(0xFF38BDF8)
              : (hasCondition ? color : Colors.white.withValues(alpha: 0.85)))
      ..style = PaintingStyle.fill;
    canvas.drawCircle(center, radius - 2, discPaint);
  }

  void _paintBoneBadge({
    required Canvas canvas,
    required Offset center,
    required OrthopedicBoneRecord? record,
    required int procCount,
  }) {
    if (procCount > 0) {
      // Procedure badge (Amber)
      final badgePaint = Paint()..color = const Color(0xFFD97706);
      canvas.drawCircle(Offset(center.dx + 4, center.dy - 4), 6, badgePaint);

      final borderPaint = Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2;
      canvas.drawCircle(Offset(center.dx + 4, center.dy - 4), 6, borderPaint);
    } else if (record != null && record.conditionType == 'fracture') {
      // Fracture badge (Crimson)
      final badgePaint = Paint()..color = const Color(0xFFEF4444);
      canvas.drawCircle(center, 5.5, badgePaint);

      final borderPaint = Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2;
      canvas.drawCircle(center, 5.5, borderPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _RealisticSkeletonPainter oldDelegate) {
    return oldDelegate.selectedBoneId != selectedBoneId ||
        oldDelegate.hoveredBoneId != hoveredBoneId ||
        oldDelegate.filterRegion != filterRegion ||
        oldDelegate.boneRecordMap != boneRecordMap ||
        oldDelegate.procCountMap != procCountMap;
  }
}
