import 'package:flutter/material.dart';
import '../domain/models.dart';
import '../domain/rules.dart';

/// Interactive Anatomical Human Skeleton Chart Widget.
/// Renders an accurate, interactive diagram of the human skeletal system
/// with region filtering, hover tooltips, clinical color coding, and bone dossier selection.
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
      return const Color(0xFFCBD5E1); // Clean bone slate
    }
    return switch (record.conditionType) {
      'fracture' => const Color(0xFFEF4444), // Fracture red
      'dislocation' => const Color(0xFFF97316), // Dislocation orange
      'osteoarthritis' => const Color(0xFF8B5CF6), // Arthritis purple
      'contusion' => const Color(0xFF3B82F6), // Contusion blue
      'deformity' => const Color(0xFFEC4899), // Pink
      'osteoporosis' => const Color(0xFFEAB308), // Yellow
      'sprain' => const Color(0xFF14B8A6), // Teal
      _ => const Color(0xFFCBD5E1),
    };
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
                child: CustomPaint(
                  size: Size(width, height),
                  painter: _SkeletonDiagramPainter(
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
            // Interactive gesture detector mapping taps to anatomical coordinates
            Positioned.fill(
              child: MouseRegion(
                onHover: (event) {
                  final hit = _hitTestBone(event.localPosition, Size(width, height));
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
                    final hit = _hitTestBone(details.localPosition, Size(width, height));
                    if (hit != null) {
                      widget.onBoneSelected(hit);
                    }
                  },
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
                color: _colorForBone(boneId).withValues(alpha: 0.8),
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

  /// Maps an anatomical coordinate tap to the nearest bone hit box.
  String? _hitTestBone(Offset pos, Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2;
    // Scale normalized 400x600 coordinate canvas
    final nx = (pos.dx - cx) / (size.width / 400);
    final ny = (pos.dy - cy) / (size.height / 600);

    for (final entry in _boneHotspots.entries) {
      if (widget.filterRegion != 'all' &&
          OrthopedicRules.boneRegion(entry.key) != widget.filterRegion &&
          !entry.key.startsWith('joint_')) {
        continue;
      }
      final rect = entry.value;
      if (rect.contains(Offset(nx, ny))) {
        return entry.key;
      }
    }
    return null;
  }
}

/// Normalized relative bounding boxes for bones in the 400x600 anatomical canvas.
final _boneHotspots = <String, Rect>{
  // Skull & Facial
  'cranium': const Rect.fromLTWH(-35, -280, 70, 50),
  'facial_bones': const Rect.fromLTWH(-30, -230, 60, 30),
  'mandible': const Rect.fromLTWH(-25, -200, 50, 20),

  // Spine
  'cervical_spine': const Rect.fromLTWH(-15, -180, 30, 30),
  'thoracic_spine': const Rect.fromLTWH(-15, -150, 30, 80),
  'lumbar_spine': const Rect.fromLTWH(-18, -70, 36, 50),
  'sacrum_coccyx': const Rect.fromLTWH(-20, -20, 40, 35),

  // Thorax & Shoulders
  'clavicle_r': const Rect.fromLTWH(15, -165, 55, 18),
  'clavicle_l': const Rect.fromLTWH(-70, -165, 55, 18),
  'scapula_r': const Rect.fromLTWH(55, -150, 35, 45),
  'scapula_l': const Rect.fromLTWH(-90, -150, 35, 45),
  'sternum': const Rect.fromLTWH(-12, -150, 24, 60),
  'ribs_r': const Rect.fromLTWH(20, -140, 55, 75),
  'ribs_l': const Rect.fromLTWH(-75, -140, 55, 75),

  // Upper Limb Right (Patient's Right = Screen Left/Right depending on view, here screen Right is Right)
  'joint_shoulder_r': const Rect.fromLTWH(75, -160, 25, 25),
  'humerus_r': const Rect.fromLTWH(80, -135, 26, 75),
  'joint_elbow_r': const Rect.fromLTWH(85, -60, 24, 24),
  'radius_r': const Rect.fromLTWH(88, -35, 16, 70),
  'ulna_r': const Rect.fromLTWH(106, -35, 16, 70),
  'joint_wrist_r': const Rect.fromLTWH(92, 38, 26, 18),
  'carpals_r': const Rect.fromLTWH(92, 56, 26, 16),
  'hand_r': const Rect.fromLTWH(90, 72, 30, 40),

  // Upper Limb Left
  'joint_shoulder_l': const Rect.fromLTWH(-100, -160, 25, 25),
  'humerus_l': const Rect.fromLTWH(-106, -135, 26, 75),
  'joint_elbow_l': const Rect.fromLTWH(-109, -60, 24, 24),
  'radius_l': const Rect.fromLTWH(-104, -35, 16, 70),
  'ulna_l': const Rect.fromLTWH(-122, -35, 16, 70),
  'joint_wrist_l': const Rect.fromLTWH(-118, 38, 26, 18),
  'carpals_l': const Rect.fromLTWH(-118, 56, 26, 16),
  'hand_l': const Rect.fromLTWH(-120, 72, 30, 40),

  // Pelvis
  'pelvis_r': const Rect.fromLTWH(10, -25, 55, 60),
  'pelvis_l': const Rect.fromLTWH(-65, -25, 55, 60),
  'joint_hip_r': const Rect.fromLTWH(45, 25, 28, 28),
  'joint_hip_l': const Rect.fromLTWH(-73, 25, 28, 28),

  // Lower Limb Right
  'femur_r': const Rect.fromLTWH(35, 55, 30, 105),
  'patella_r': const Rect.fromLTWH(38, 162, 24, 24),
  'joint_knee_r': const Rect.fromLTWH(36, 160, 28, 28),
  'tibia_r': const Rect.fromLTWH(38, 190, 20, 95),
  'fibula_r': const Rect.fromLTWH(60, 195, 14, 90),
  'joint_ankle_r': const Rect.fromLTWH(38, 285, 30, 20),
  'tarsals_r': const Rect.fromLTWH(38, 305, 30, 20),
  'foot_r': const Rect.fromLTWH(36, 325, 35, 30),

  // Lower Limb Left
  'femur_l': const Rect.fromLTWH(-65, 55, 30, 105),
  'patella_l': const Rect.fromLTWH(-62, 162, 24, 24),
  'joint_knee_l': const Rect.fromLTWH(-64, 160, 28, 28),
  'tibia_l': const Rect.fromLTWH(-58, 190, 20, 95),
  'fibula_l': const Rect.fromLTWH(-74, 195, 14, 90),
  'joint_ankle_l': const Rect.fromLTWH(-68, 285, 30, 20),
  'tarsals_l': const Rect.fromLTWH(-68, 305, 30, 20),
  'foot_l': const Rect.fromLTWH(-71, 325, 35, 30),
};

/// Custom painter for rendering the high-precision human skeleton diagram.
class _SkeletonDiagramPainter extends CustomPainter {
  _SkeletonDiagramPainter({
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

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2;
    final scaleX = size.width / 400;
    final scaleY = size.height / 600;

    canvas.save();
    canvas.translate(cx, cy);
    canvas.scale(scaleX, scaleY);

    // Draw subtle grid lines and anatomical midline
    final gridPaint = Paint()
      ..color = const Color(0xFFE2E8F0).withValues(alpha: 0.5)
      ..strokeWidth = 1.0;
    canvas.drawLine(const Offset(0, -290), const Offset(0, 360), gridPaint);

    // Render all bones
    for (final entry in _boneHotspots.entries) {
      final boneId = entry.key;
      final rect = entry.value;
      final region = OrthopedicRules.boneRegion(boneId);

      // Apply region filter if specified
      if (filterRegion != 'all' && region != filterRegion && !boneId.startsWith('joint_')) {
        continue;
      }

      final color = getColor(boneId);
      final isSelected = selectedBoneId == boneId;
      final isHovered = hoveredBoneId == boneId;

      final fillPaint = Paint()
        ..color = color
        ..style = PaintingStyle.fill;

      final strokePaint = Paint()
        ..color = isSelected
            ? const Color(0xFF0F766E)
            : (isHovered ? const Color(0xFF164E63) : const Color(0xFF64748B))
        ..style = PaintingStyle.stroke
        ..strokeWidth = isSelected ? 3.0 : (isHovered ? 2.0 : 1.2);

      final rrect = RRect.fromRectAndRadius(
        rect,
        Radius.circular(boneId.startsWith('joint_') || boneId.contains('patella') ? rect.width / 2 : 6),
      );

      canvas.drawRRect(rrect, fillPaint);
      canvas.drawRRect(rrect, strokePaint);

      // Procedure badge indicator (if procedures performed)
      final procCount = procCountMap[boneId] ?? 0;
      if (procCount > 0) {
        final badgePaint = Paint()..color = const Color(0xFFD97706);
        final badgeCenter = Offset(rect.right - 2, rect.top + 2);
        canvas.drawCircle(badgeCenter, 6, badgePaint);
      }
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _SkeletonDiagramPainter oldDelegate) {
    return oldDelegate.selectedBoneId != selectedBoneId ||
        oldDelegate.hoveredBoneId != hoveredBoneId ||
        oldDelegate.filterRegion != filterRegion ||
        oldDelegate.boneRecordMap != boneRecordMap ||
        oldDelegate.procCountMap != procCountMap;
  }
}
