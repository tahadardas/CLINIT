import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';

import '../domain/rules.dart';
import '../ui/theme.dart';
import 'dental_arch_geometry.dart';
import 'dental_surface_diagram.dart';

/// Available interactive dental tools modeled after clinical chart standards.
enum DentalChartTool {
  inspect('فحص وتفاصيل', Color(0xFF0F766E), 'inspect'),
  filling('حشوة', Color(0xFF64748B), 'restoration_composite'),
  crown('تاج', Color(0xFF9333EA), 'crown'),
  endo('معالجة لبية', Color(0xFF0284C7), 'endodontic'),
  implant('زراعة', Color(0xFF475569), 'implant'),
  veneer('فينير', Color(0xFF6366F1), 'veneer'),
  extraction('قلع', Color(0xFFEF4444), 'extraction'),
  erase('إزالة', Color(0xFF64748B), 'erase');

  const DentalChartTool(this.label, this.color, this.conditionCode);
  final String label;
  final Color color;
  final String conditionCode;
}

/// Represents an item in the clinical treatment log (سجل المعالجات).
class DentalTreatmentRecord {
  DentalTreatmentRecord({
    required this.id,
    required this.date,
    required this.tool,
    required this.tooth,
    this.isRemoval = false,
    this.status = '',
    this.originalName = '',
  });

  final String id;
  final String date;
  final DentalChartTool? tool;
  final int tooth;
  final bool isRemoval;
  final String status;
  final String originalName;

  String get displayName {
    final label = tool?.label ?? 'إجراء غير مصنف: $originalName';
    final state = switch (status) {
      'planned' => 'مخطط',
      'in_progress' => 'قيد التنفيذ',
      'completed' => 'منفذ',
      '' => '',
      _ => status,
    };
    return isRemoval ? 'أُزيل · $label' : state.isEmpty ? label : '$state · $label';
  }
}

/// Dental numbering systems supported in the interactive odontogram.
enum DentalNumberingSystem {
  fdi('نظام FDI الدولي للأسنان الدائمة واللبنية', 'FDI'),
  palmer('ترقيم بالمر الطبي (1-8 / A-E)', 'بالمر (1-8/A-E)'),
  universal('الترقيم العام الأمريكي (1-32 / A-T)', 'أمريكي (1-32/A-T)');

  const DentalNumberingSystem(this.label, this.shortCode);
  final String label;
  final String shortCode;
}

/// Interactive Anatomical Odontogram component with realistic 32-tooth rendering,
/// active tool palette, clinical validation tooltips, and treatment history log.
class AnatomicalOdontogramView extends StatefulWidget {
  const AnatomicalOdontogramView({
    super.key,
    required this.treatments,
    required this.onToothAction,
    this.selectedTooth,
    this.onToothSelect,
    this.onSurfaceSelect,
    this.onReset,
    this.canEdit = true,
    this.labPendingTeeth = const <int>{},
    this.initialNumberingSystem = DentalNumberingSystem.fdi,
  });

  /// Mapping from tooth number -> Set of applied conditions/tools.
  final Map<int, Set<String>> treatments;
  final void Function(int tooth, DentalChartTool tool) onToothAction;
  final int? selectedTooth;
  final void Function(int tooth)? onToothSelect;
  final void Function(int tooth, String surface)? onSurfaceSelect;
  final VoidCallback? onReset;
  final bool canEdit;
  final Set<int> labPendingTeeth;
  final DentalNumberingSystem initialNumberingSystem;

  @override
  State<AnatomicalOdontogramView> createState() => _AnatomicalOdontogramViewState();
}

class _AnatomicalOdontogramViewState extends State<AnatomicalOdontogramView> {
  DentalChartTool _activeTool = DentalChartTool.inspect;
  late DentalNumberingSystem _numberingSystem = widget.initialNumberingSystem;
  DentalDentition _dentition = DentalDentition.permanent;
  String? _smartAdviceMessage;
  Timer? _adviceTimer;

  @override
  void dispose() {
    _adviceTimer?.cancel();
    super.dispose();
  }

  void _showSmartAdvice(String message) {
    _adviceTimer?.cancel();
    setState(() => _smartAdviceMessage = message);
    _adviceTimer = Timer(const Duration(seconds: 4), () {
      if (mounted && _smartAdviceMessage == message) {
        setState(() => _smartAdviceMessage = null);
      }
    });
  }

  void _handleToothTap(int tooth) {
    widget.onToothSelect?.call(tooth);

    if (!widget.canEdit) return;

    // Smart clinical validation: Veneers are strictly for anterior teeth (incisors and canines)
    if (_activeTool == DentalChartTool.veneer && !DentalRules.isAnterior(tooth)) {
      _showSmartAdvice('الفينير للأسنان الأمامية: جرّبه على القواطع أو الأنياب.');
      return;
    }

    widget.onToothAction(tooth, _activeTool);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. Tool Selection Palette
        _buildToolPalette(t),
        const SizedBox(height: 12),

        // 2. Chart Card containing Anatomical Canvas & Indicators
        Stack(
          clipBehavior: Clip.none,
          children: [
            Container(
              decoration: BoxDecoration(
                color: t.card,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: t.border.withValues(alpha: 0.8)),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.03),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
              child: Column(
                children: [
                  // Numbering system switcher and anatomical orientation header
                  _buildNumberingHeader(t),
                  if (_dentition == DentalDentition.mixed)
                    const Padding(
                      padding: EdgeInsets.only(bottom: 12),
                      child: Text(
                        'مواضع محتملة للأسنان الدائمة واللبنية؛ تحقق من بزوغ كل سن قبل التسجيل.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Color(0xFF92400E), fontSize: 12),
                      ),
                    ),
                  const SizedBox(height: 12),
                  // Upper Arch (18..28)
                  _buildArch(
                    isUpper: true,
                    selectedTooth: widget.selectedTooth,
                  ),
                  const SizedBox(height: 16),
                  // Midline Separator
                  Row(
                    children: [
                      Expanded(child: Divider(color: t.border.withValues(alpha: 0.4), height: 1)),
                      Flexible(
                        fit: FlexFit.loose,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          child: Text(
                            'خط الإطباق والتماثل',
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 11, color: t.inkMuted, fontWeight: FontWeight.w500),
                          ),
                        ),
                      ),
                      Expanded(child: Divider(color: t.border.withValues(alpha: 0.4), height: 1)),
                    ],
                  ),
                  const SizedBox(height: 16),
                  // Lower Arch (48..38)
                  _buildArch(
                    isUpper: false,
                    selectedTooth: widget.selectedTooth,
                  ),
                ],
              ),
            ),

            // Smart Clinical Advice Banner
            if (_smartAdviceMessage != null)
              Positioned(
                bottom: 24,
                left: 0,
                right: 0,
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0F172A),
                      borderRadius: BorderRadius.circular(12),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.25),
                          blurRadius: 14,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.info_outline, color: Color(0xFF60A5FA), size: 18),
                        const SizedBox(width: 10),
                        Text(
                          _smartAdviceMessage!,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
        if (widget.selectedTooth != null && widget.onSurfaceSelect != null) ...[
          const SizedBox(height: 12),
          Center(
            child: DentalSurfaceDiagram(
              tooth: widget.selectedTooth!,
              onSurfaceSelected: widget.canEdit
                  ? (surface) => widget.onSurfaceSelect!(widget.selectedTooth!, surface)
                  : null,
            ),
          ),
        ],
        const SizedBox(height: 12),

        // 3. Legend bar below chart
        _buildLegend(),
      ],
    );
  }

  Widget _buildToolPalette(ClinicTokens t) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      alignment: WrapAlignment.center,
      children: DentalChartTool.values.map((tool) {
        final isSelected = _activeTool == tool;
        final isErase = tool == DentalChartTool.erase;

        return Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: widget.canEdit ? () => setState(() => _activeTool = tool) : null,
            borderRadius: BorderRadius.circular(30),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              decoration: BoxDecoration(
                color: isSelected ? tool.color.withValues(alpha: 0.12) : t.card,
                borderRadius: BorderRadius.circular(30),
                border: Border.all(
                  color: isSelected ? tool.color : t.border,
                  width: isSelected ? 2 : 1,
                ),
                boxShadow: isSelected
                    ? [
                        BoxShadow(
                          color: tool.color.withValues(alpha: 0.2),
                          blurRadius: 8,
                          offset: const Offset(0, 2),
                        ),
                      ]
                    : null,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (isErase)
                    Icon(Icons.refresh, size: 16, color: isSelected ? tool.color : t.inkMuted)
                  else
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: tool.color,
                        shape: BoxShape.circle,
                      ),
                    ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      tool.label,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                        color: isSelected ? tool.color : t.ink,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      }).toList(),
    );
  }

  Widget _buildNumberingHeader(ClinicTokens t) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Wrap(
        spacing: 12,
        runSpacing: 8,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: const [
              (DentalDentition.permanent, 'دائمة (32)'),
              (DentalDentition.primary, 'لبنية (20)'),
              (DentalDentition.mixed, 'مختلطة'),
            ].map((choice) => ChoiceChip(
              label: Text(choice.$2),
              selected: _dentition == choice.$1,
              onSelected: (_) => setState(() => _dentition = choice.$1),
            )).toList(),
          ),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.pin_outlined, size: 15, color: t.inkMuted),
                  const SizedBox(width: 4),
                  Text(
                    'الترقيم:',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: t.inkMuted),
                  ),
                ],
              ),
              ...DentalNumberingSystem.values.map((sys) {
                final isSelected = _numberingSystem == sys;
                return InkWell(
                  onTap: () => setState(() => _numberingSystem = sys),
                  borderRadius: BorderRadius.circular(16),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                    decoration: BoxDecoration(
                      color: isSelected ? const Color(0xFF0F766E) : t.canvas,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: isSelected ? const Color(0xFF0F766E) : t.border),
                    ),
                    child: Text(
                      sys.shortCode,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                        color: isSelected ? Colors.white : t.ink,
                      ),
                    ),
                  ),
                );
              }),
            ],
          ),
          Directionality(
            textDirection: TextDirection.ltr,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: t.canvas,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: t.border.withValues(alpha: 0.6)),
              ),
              child: FittedBox(
               fit: BoxFit.scaleDown,
               child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('يمين (Right)', style: TextStyle(fontSize: 10.5, color: t.inkMuted, fontWeight: FontWeight.w600)),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: Text('• خط التماثل •', style: TextStyle(fontSize: 9.5, color: t.inkMuted)),
                  ),
                  Text('يسار (Left)', style: TextStyle(fontSize: 10.5, color: t.inkMuted, fontWeight: FontWeight.w600)),
                ],
               ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildArch({
    required bool isUpper,
    required int? selectedTooth,
  }) {
    final showPermanent = _dentition != DentalDentition.primary;
    final showPrimary = _dentition != DentalDentition.permanent;
    return Column(
      children: [
        if (showPermanent) ...[
          if (_dentition == DentalDentition.mixed)
            const Text('مواضع الأسنان الدائمة', style: TextStyle(fontWeight: FontWeight.w600)),
          _buildArchLayer(isUpper: isUpper, primary: false, selectedTooth: selectedTooth),
        ],
        if (showPrimary) ...[
          if (_dentition == DentalDentition.mixed)
            const Text('مواضع الأسنان اللبنية', style: TextStyle(fontWeight: FontWeight.w600)),
          _buildArchLayer(isUpper: isUpper, primary: true, selectedTooth: selectedTooth),
        ],
      ],
    );
  }

  Widget _buildArchLayer({
    required bool isUpper,
    required bool primary,
    required int? selectedTooth,
  }) {
    final positions = DentalArchGeometry.positions(upper: isUpper, primary: primary);
    return Directionality(
      textDirection: TextDirection.ltr,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = math.max(DentalArchGeometry.minWidth, constraints.maxWidth);
          return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SizedBox(
              width: width,
              height: DentalArchGeometry.height,
              child: Stack(
                children: [
                  for (final position in positions)
                    Positioned(
                      left: width * position.xFraction - 22,
                      top: position.top,
                      width: 44,
                      child: _buildToothItem(
                        position.tooth, isUpper, selectedTooth == position.tooth,
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildToothItem(int tooth, bool isUpper, bool isSelected) {
    final conditions = widget.treatments[tooth] ?? const <String>{};

    return Tooltip(
      message: 'السن ${DentalRules.palmerLabel(tooth)} (FDI: $tooth) — ${DentalRules.description(tooth)}',
      waitDuration: const Duration(milliseconds: 300),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2.5),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _handleToothTap(tooth),
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // For upper arch, tooth number is on top
                if (isUpper) ...[
                  _buildToothNumberBadge(tooth, isSelected),
                  const SizedBox(height: 4),
                ],

                // Anatomical Tooth Canvas
                AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  padding: const EdgeInsets.all(2),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(8),
                    border: isSelected ? Border.all(color: const Color(0xFF0284C7), width: 1.5) : null,
                    color: isSelected ? const Color(0xFF0284C7).withValues(alpha: 0.08) : Colors.transparent,
                  ),
                  child: SizedBox(
                    width: _toothWidth(tooth),
                    height: 72,
                    child: CustomPaint(
                      painter: AnatomicalToothPainter(
                        tooth: tooth,
                        isUpper: isUpper,
                        conditions: conditions,
                        isSelected: isSelected,
                      ),
                    ),
                  ),
                ),

                // For lower arch, tooth number is on bottom
                if (!isUpper) ...[
                  const SizedBox(height: 4),
                  _buildToothNumberBadge(tooth, isSelected),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildToothNumberBadge(int tooth, bool isSelected) {
    final hasLab = widget.labPendingTeeth.contains(tooth);

    final String primaryNum;
    final String secondaryNum;

    switch (_numberingSystem) {
      case DentalNumberingSystem.fdi:
        primaryNum = '$tooth';
        secondaryNum = DentalRules.palmerLabel(tooth);
        break;
      case DentalNumberingSystem.palmer:
        primaryNum = DentalRules.palmerLabel(tooth);
        secondaryNum = '$tooth';
        break;
      case DentalNumberingSystem.universal:
        primaryNum = DentalRules.universalLabel(tooth);
        secondaryNum = '$tooth';
        break;
    }

    final label = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                primaryNum,
                style: TextStyle(
                  fontSize: isSelected ? 10 : 11,
                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
                  color: isSelected ? Colors.white : const Color(0xFF475569),
                ),
              ),
              if (hasLab) ...[
                const SizedBox(width: 2),
                Text('🔬', style: TextStyle(fontSize: isSelected ? 8 : 9)),
              ],
            ],
          ),
        ),
        Text(
          _numberingSystem == DentalNumberingSystem.fdi ? '#$secondaryNum' : '($secondaryNum)',
          style: TextStyle(
            fontSize: 7.5,
            fontWeight: FontWeight.w600,
            color: isSelected ? Colors.white70 : const Color(0xFF94A3B8),
          ),
        ),
      ],
    );

    if (isSelected) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
        decoration: BoxDecoration(
          color: const Color(0xFF0284C7),
          borderRadius: BorderRadius.circular(10),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF0284C7).withValues(alpha: 0.35),
              blurRadius: 4,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: label,
      );
    }

    if (hasLab) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
        decoration: BoxDecoration(
          color: const Color(0xFF7C3AED).withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: const Color(0xFF7C3AED).withValues(alpha: 0.3), width: 0.8),
        ),
        child: label,
      );
    }

    return label;
  }

  Widget _buildLegend() {
    const legendItems = [
      ('حشوة', Color(0xFF64748B)),
      ('تاج', Color(0xFF9333EA)),
      ('معالجة لبية', Color(0xFF0284C7)),
      ('زراعة', Color(0xFF475569)),
      ('فينير', Color(0xFF6366F1)),
      ('قلع', Color(0xFFEF4444)),
      ('في المخبر 🔬', Color(0xFF7C3AED)),
    ];

    return Wrap(
      spacing: 16,
      runSpacing: 8,
      alignment: WrapAlignment.center,
      children: legendItems.map((item) {
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: item.$2,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 6),
            Text(
              item.$1,
              style: const TextStyle(fontSize: 12, color: Color(0xFF475569), fontWeight: FontWeight.w500),
            ),
          ],
        );
      }).toList(),
    );
  }

  double _toothWidth(int tooth) {
    final pos = tooth % 10;
    if (DentalRules.isPrimary(tooth) && pos >= 4) return 36;
    if (pos == 6 || pos == 7 || pos == 8) return 36; // Molars
    if (pos == 4 || pos == 5) return 28; // Premolars
    if (pos == 3) return 26; // Canines
    return 24; // Incisors
  }
}

/// CustomPainter that renders each tooth anatomically with natural enamel/dentin gradients
/// and authentic medical overlays for fillings, crowns, root canals, implants, veneers, and extractions.
class AnatomicalToothPainter extends CustomPainter {
  AnatomicalToothPainter({
    required this.tooth,
    required this.isUpper,
    required this.conditions,
    required this.isSelected,
  });

  final int tooth;
  final bool isUpper;
  final Set<String> conditions;
  final bool isSelected;

  bool get _isMolar => DentalRules.isPrimary(tooth) ? tooth % 10 >= 4 : tooth % 10 >= 6;

  @override
  void paint(Canvas canvas, Size size) {
    final isExtracted = conditions.contains('extraction') || conditions.contains('missing');
    final hasCrown = conditions.contains('crown');
    final hasEndo = conditions.contains('endodontic');
    final hasImplant = conditions.contains('implant');
    final hasFilling = conditions.contains('restoration_composite') ||
        conditions.contains('restoration_amalgam') ||
        conditions.contains('filling');
    final hasCaries = conditions.contains('caries');
    final hasVeneer = conditions.contains('veneer');

    final pos = tooth % 10;

    // 1. EXTRACTION: Dashed outline of the tooth, transparent interior
    if (isExtracted) {
      _paintExtractedDashed(canvas, size, pos);
      return;
    }

    // 2. ROOT RENDERING (or IMPLANT FIXTURE)
    if (hasImplant) {
      _paintImplantFixture(canvas, size, pos);
    } else {
      _paintNaturalRoots(canvas, size, pos);
    }

    // 3. ENDODONTIC ROOT CANAL FILLING (Electric blue pulp canal trace)
    if (hasEndo && !hasImplant) {
      _paintEndodonticCanal(canvas, size, pos);
    }

    // 4. CROWN RENDERING (Natural enamel or Royal Purple Crown Cap)
    if (hasCrown) {
      _paintCrownCap(canvas, size, pos);
    } else {
      _paintNaturalCrown(canvas, size, pos);
    }

    // 5. FILLING OVERLAY (Grey/slate restoration on occlusal/incisal surface)
    if (hasFilling && !hasCrown) {
      _paintFilling(canvas, size, pos);
    }
    if (hasCaries) {
      final marker = Paint()
        ..color = const Color(0xFFB42318)
        ..strokeWidth = 2.2
        ..style = PaintingStyle.stroke;
      final center = Offset(size.width * 0.5, size.height * 0.5);
      canvas.drawCircle(center, size.width * 0.16, marker);
      canvas.drawLine(center.translate(-4, -4), center.translate(4, 4), marker);
      canvas.drawLine(center.translate(-4, 4), center.translate(4, -4), marker);
    }

    // 6. VENEER OVERLAY (Translucent gradient coating on facial surface of anterior teeth)
    if (hasVeneer && !hasCrown) {
      _paintVeneer(canvas, size, pos);
    }
  }

  void _paintNaturalRoots(Canvas canvas, Size size, int pos) {
    final w = size.width;
    final h = size.height;
    final rootPaint = Paint()
      ..shader = LinearGradient(
        begin: isUpper ? Alignment.topCenter : Alignment.bottomCenter,
        end: isUpper ? Alignment.bottomCenter : Alignment.topCenter,
        colors: const [
          Color(0xFFE5B762),
          Color(0xFFF3D58C),
          Color(0xFFFDE8BA),
        ],
      ).createShader(Rect.fromLTWH(0, 0, w, h))
      ..style = PaintingStyle.fill;

    final borderPaint = Paint()
      ..color = const Color(0xFFD49E3E)
      ..strokeWidth = 1.0
      ..style = PaintingStyle.stroke;

    final path = Path();

    if (_isMolar) {
      // Molars: Multi-rooted
      if (isUpper) {
        // Upper molar: 3 roots (mesiobuccal, distobuccal, and palatal)
        path.moveTo(w * 0.15, h * 0.50);
        path.quadraticBezierTo(w * 0.05, h * 0.25, w * 0.20, h * 0.05); // Left root
        path.quadraticBezierTo(w * 0.32, h * 0.25, w * 0.45, h * 0.38); // Furcation 1
        path.quadraticBezierTo(w * 0.50, h * 0.15, w * 0.52, h * 0.02); // Center palatal root
        path.quadraticBezierTo(w * 0.56, h * 0.20, w * 0.65, h * 0.38); // Furcation 2
        path.quadraticBezierTo(w * 0.80, h * 0.25, w * 0.85, h * 0.05); // Right root
        path.quadraticBezierTo(w * 0.95, h * 0.25, w * 0.85, h * 0.50);
        path.close();
      } else {
        // Lower molar: 2 robust curved roots (mesial and distal)
        path.moveTo(w * 0.15, h * 0.50);
        path.quadraticBezierTo(w * 0.05, h * 0.75, w * 0.22, h * 0.98); // Left root
        path.quadraticBezierTo(w * 0.38, h * 0.80, w * 0.50, h * 0.62); // Central furcation
        path.quadraticBezierTo(w * 0.65, h * 0.80, w * 0.78, h * 0.98); // Right root
        path.quadraticBezierTo(w * 0.95, h * 0.75, w * 0.85, h * 0.50);
        path.close();
      }
    } else if (pos == 4 || pos == 5) {
      // Premolars: Tapered conical root
      if (isUpper) {
        path.moveTo(w * 0.22, h * 0.50);
        path.quadraticBezierTo(w * 0.18, h * 0.25, w * 0.45, h * 0.05);
        path.quadraticBezierTo(w * 0.55, h * 0.05, w * 0.55, h * 0.05);
        path.quadraticBezierTo(w * 0.82, h * 0.25, w * 0.78, h * 0.50);
        path.close();
      } else {
        path.moveTo(w * 0.22, h * 0.50);
        path.quadraticBezierTo(w * 0.18, h * 0.75, w * 0.50, h * 0.98);
        path.quadraticBezierTo(w * 0.82, h * 0.75, w * 0.78, h * 0.50);
        path.close();
      }
    } else {
      // Anterior (Incisor / Canine): Long, single tapered root
      final rootApexY = isUpper ? (pos == 3 ? h * 0.01 : h * 0.05) : (pos == 3 ? h * 0.99 : h * 0.95);
      if (isUpper) {
        path.moveTo(w * 0.20, h * 0.50);
        path.quadraticBezierTo(w * 0.25, h * 0.22, w * 0.48, rootApexY);
        path.quadraticBezierTo(w * 0.52, rootApexY, w * 0.52, rootApexY);
        path.quadraticBezierTo(w * 0.75, h * 0.22, w * 0.80, h * 0.50);
        path.close();
      } else {
        path.moveTo(w * 0.20, h * 0.50);
        path.quadraticBezierTo(w * 0.25, h * 0.78, w * 0.48, rootApexY);
        path.quadraticBezierTo(w * 0.52, rootApexY, w * 0.52, rootApexY);
        path.quadraticBezierTo(w * 0.75, h * 0.78, w * 0.80, h * 0.50);
        path.close();
      }
    }

    canvas.drawPath(path, rootPaint);
    canvas.drawPath(path, borderPaint);
  }

  void _paintNaturalCrown(Canvas canvas, Size size, int pos) {
    final w = size.width;
    final h = size.height;
    final crownPaint = Paint()
      ..shader = LinearGradient(
        begin: isUpper ? Alignment.topCenter : Alignment.bottomCenter,
        end: isUpper ? Alignment.bottomCenter : Alignment.topCenter,
        colors: const [
          Color(0xFFFAF7EE),
          Color(0xFFFFFFFF),
          Color(0xFFF1EDE0),
        ],
      ).createShader(Rect.fromLTWH(0, 0, w, h))
      ..style = PaintingStyle.fill;

    final borderPaint = Paint()
      ..color = const Color(0xFFCBD5E1)
      ..strokeWidth = 1.0
      ..style = PaintingStyle.stroke;

    final path = _getCrownPath(size, pos);
    canvas.drawPath(path, crownPaint);
    canvas.drawPath(path, borderPaint);

    // Anatomical occlusal / cervical groove detail
    final groovePaint = Paint()
      ..color = const Color(0xFF94A3B8).withValues(alpha: 0.4)
      ..strokeWidth = 0.8
      ..style = PaintingStyle.stroke;

    if (pos >= 4) {
      final centerY = isUpper ? h * 0.80 : h * 0.20;
      canvas.drawLine(Offset(w * 0.35, centerY), Offset(w * 0.65, centerY), groovePaint);
    }
  }

  Path _getCrownPath(Size size, int pos) {
    final w = size.width;
    final h = size.height;
    final path = Path();

    if (isUpper) {
      // Upper crown points down
      path.moveTo(w * 0.15, h * 0.50);
      if (_isMolar) {
        // Multi-cusp molar crown
        path.quadraticBezierTo(w * 0.05, h * 0.75, w * 0.20, h * 0.95);
        path.quadraticBezierTo(w * 0.50, h * 0.98, w * 0.80, h * 0.95);
        path.quadraticBezierTo(w * 0.95, h * 0.75, w * 0.85, h * 0.50);
      } else if (pos == 3) {
        // Pointed canine crown
        path.quadraticBezierTo(w * 0.10, h * 0.75, w * 0.50, h * 0.98);
        path.quadraticBezierTo(w * 0.90, h * 0.75, w * 0.85, h * 0.50);
      } else {
        // Incisor / premolar
        path.quadraticBezierTo(w * 0.12, h * 0.75, w * 0.25, h * 0.94);
        path.lineTo(w * 0.75, h * 0.94);
        path.quadraticBezierTo(w * 0.88, h * 0.75, w * 0.85, h * 0.50);
      }
      path.close();
    } else {
      // Lower crown points up
      path.moveTo(w * 0.15, h * 0.50);
      if (_isMolar) {
        path.quadraticBezierTo(w * 0.05, h * 0.25, w * 0.20, h * 0.05);
        path.quadraticBezierTo(w * 0.50, h * 0.02, w * 0.80, h * 0.05);
        path.quadraticBezierTo(w * 0.95, h * 0.25, w * 0.85, h * 0.50);
      } else if (pos == 3) {
        path.quadraticBezierTo(w * 0.10, h * 0.25, w * 0.50, h * 0.02);
        path.quadraticBezierTo(w * 0.90, h * 0.25, w * 0.85, h * 0.50);
      } else {
        path.quadraticBezierTo(w * 0.12, h * 0.25, w * 0.25, h * 0.06);
        path.lineTo(w * 0.75, h * 0.06);
        path.quadraticBezierTo(w * 0.88, h * 0.25, w * 0.85, h * 0.50);
      }
      path.close();
    }

    return path;
  }

  void _paintEndodonticCanal(Canvas canvas, Size size, int pos) {
    final w = size.width;
    final h = size.height;
    final endoPaint = Paint()
      ..color = const Color(0xFF0284C7)
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    final chamberPaint = Paint()
      ..color = const Color(0xFF0284C7)
      ..style = PaintingStyle.fill;

    // Pulp chamber in the crown center
    canvas.drawCircle(Offset(w * 0.50, h * 0.50), 3.0, chamberPaint);

    if (_isMolar) {
      // Molar with multiple canals
      if (isUpper) {
        canvas.drawLine(Offset(w * 0.50, h * 0.48), Offset(w * 0.20, h * 0.08), endoPaint);
        canvas.drawLine(Offset(w * 0.50, h * 0.48), Offset(w * 0.52, h * 0.05), endoPaint);
        canvas.drawLine(Offset(w * 0.50, h * 0.48), Offset(w * 0.82, h * 0.08), endoPaint);
      } else {
        canvas.drawLine(Offset(w * 0.50, h * 0.52), Offset(w * 0.25, h * 0.92), endoPaint);
        canvas.drawLine(Offset(w * 0.50, h * 0.52), Offset(w * 0.75, h * 0.92), endoPaint);
      }
    } else {
      // Single root canal line down the center
      final targetY = isUpper ? h * 0.06 : h * 0.94;
      canvas.drawLine(Offset(w * 0.50, h * 0.50), Offset(w * 0.50, targetY), endoPaint);
    }
  }

  void _paintCrownCap(Canvas canvas, Size size, int pos) {
    final w = size.width;
    final h = size.height;
    final crownPath = _getCrownPath(size, pos);

    final crownFill = Paint()
      ..shader = LinearGradient(
        begin: isUpper ? Alignment.topCenter : Alignment.bottomCenter,
        end: isUpper ? Alignment.bottomCenter : Alignment.topCenter,
        colors: const [
          Color(0xFFA855F7),
          Color(0xFF9333EA),
          Color(0xFF7E22CE),
        ],
      ).createShader(Rect.fromLTWH(0, 0, w, h))
      ..style = PaintingStyle.fill;

    final crownBorder = Paint()
      ..color = const Color(0xFF6B21A8)
      ..strokeWidth = 2.0
      ..style = PaintingStyle.stroke;

    canvas.drawPath(crownPath, crownFill);
    canvas.drawPath(crownPath, crownBorder);
  }

  void _paintFilling(Canvas canvas, Size size, int pos) {
    final w = size.width;
    final h = size.height;

    final fillPaint = Paint()
      ..color = const Color(0xFF64748B)
      ..style = PaintingStyle.fill;

    final fillBorder = Paint()
      ..color = const Color(0xFF334155)
      ..strokeWidth = 1.2
      ..style = PaintingStyle.stroke;

    final rectY = isUpper ? h * 0.78 : h * 0.12;
    final rrect = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset(w * 0.50, rectY), width: w * 0.55, height: 10),
      const Radius.circular(3),
    );

    canvas.drawRRect(rrect, fillPaint);
    canvas.drawRRect(rrect, fillBorder);
  }

  void _paintVeneer(Canvas canvas, Size size, int pos) {
    final w = size.width;
    final h = size.height;

    final veneerPaint = Paint()
      ..shader = LinearGradient(
        begin: isUpper ? Alignment.topCenter : Alignment.bottomCenter,
        end: isUpper ? Alignment.bottomCenter : Alignment.topCenter,
        colors: [
          const Color(0xFF818CF8).withValues(alpha: 0.65),
          const Color(0xFF6366F1).withValues(alpha: 0.85),
        ],
      ).createShader(Rect.fromLTWH(0, 0, w, h))
      ..style = PaintingStyle.fill;

    final veneerBorder = Paint()
      ..color = const Color(0xFF4F46E5)
      ..strokeWidth = 1.2
      ..style = PaintingStyle.stroke;

    final crownPath = _getCrownPath(size, pos);
    canvas.save();
    canvas.clipPath(crownPath);
    final overlayRect = Rect.fromLTWH(w * 0.10, isUpper ? h * 0.50 : h * 0.05, w * 0.80, h * 0.45);
    canvas.drawRect(overlayRect, veneerPaint);
    canvas.drawRect(overlayRect, veneerBorder);
    canvas.restore();
  }

  void _paintImplantFixture(Canvas canvas, Size size, int pos) {
    final w = size.width;
    final h = size.height;

    final implantBody = Paint()
      ..shader = LinearGradient(
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        colors: const [
          Color(0xFF64748B),
          Color(0xFFCBD5E1),
          Color(0xFF475569),
        ],
      ).createShader(Rect.fromLTWH(0, 0, w, h))
      ..style = PaintingStyle.fill;

    final threadPaint = Paint()
      ..color = const Color(0xFF334155)
      ..strokeWidth = 1.0;

    final startY = h * 0.50;
    final endY = isUpper ? h * 0.05 : h * 0.95;
    final screwRect = Rect.fromLTRB(w * 0.35, math.min(startY, endY), w * 0.65, math.max(startY, endY));

    // Titanium screw body
    canvas.drawRRect(RRect.fromRectAndRadius(screwRect, const Radius.circular(4)), implantBody);

    // Horizontal titanium screw threads
    final step = (screwRect.bottom - screwRect.top) / 7;
    for (int i = 1; i <= 6; i++) {
      final y = screwRect.top + i * step;
      canvas.drawLine(Offset(screwRect.left - 1, y), Offset(screwRect.right + 1, y), threadPaint);
    }

    // Abutment platform
    final abutmentPaint = Paint()..color = const Color(0xFF94A3B8);
    canvas.drawRect(Rect.fromCenter(center: Offset(w * 0.50, startY), width: w * 0.45, height: 4), abutmentPaint);
  }

  void _paintExtractedDashed(Canvas canvas, Size size, int pos) {
    final w = size.width;
    final h = size.height;

    final dashPaint = Paint()
      ..color = const Color(0xFFEF4444)
      ..strokeWidth = 1.6
      ..style = PaintingStyle.stroke;

    final fillGhost = Paint()
      ..color = const Color(0xFFEF4444).withValues(alpha: 0.05)
      ..style = PaintingStyle.fill;

    final rrect = RRect.fromRectAndRadius(
      Rect.fromLTWH(w * 0.15, h * 0.05, w * 0.70, h * 0.90),
      const Radius.circular(10),
    );

    canvas.drawRRect(rrect, fillGhost);
    _drawDashedRRect(canvas, rrect, dashPaint);
  }

  void _drawDashedRRect(Canvas canvas, RRect rrect, Paint paint) {
    final path = Path()..addRRect(rrect);
    final metrics = path.computeMetrics().toList();
    for (final metric in metrics) {
      double distance = 0.0;
      const dashLength = 4.0;
      const spaceLength = 3.0;
      while (distance < metric.length) {
        final length = math.min(dashLength, metric.length - distance);
        final extract = metric.extractPath(distance, distance + length);
        canvas.drawPath(extract, paint);
        distance += dashLength + spaceLength;
      }
    }
  }

  @override
  bool shouldRepaint(covariant AnatomicalToothPainter oldDelegate) {
    return oldDelegate.tooth != tooth ||
        oldDelegate.conditions != conditions ||
        oldDelegate.isSelected != isSelected;
  }
}

/// Treatment History Log card (سجل المعالجات) matching the Tabsem layout.
class DentalTreatmentLogCard extends StatelessWidget {
  const DentalTreatmentLogCard({
    super.key,
    required this.records,
    required this.onReset,
    this.onRecordTap,
  });

  final List<DentalTreatmentRecord> records;
  final VoidCallback onReset;
  final void Function(DentalTreatmentRecord record)? onRecordTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;

    return Container(
      decoration: BoxDecoration(
        color: t.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: t.border.withValues(alpha: 0.8)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header: Title and 'ابدأ من جديد' Button
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'سجل المعالجات',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: t.ink,
                ),
              ),
              OutlinedButton.icon(
                onPressed: () => _confirmReset(context),
                icon: const Icon(Icons.refresh, size: 16),
                label: const Text('إعادة تعيين العرض'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: t.ink,
                  side: BorderSide(color: t.border),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          if (records.isEmpty)
            Container(
              padding: const EdgeInsets.symmetric(vertical: 32),
              alignment: Alignment.center,
              child: Column(
                children: [
                  Icon(Icons.assignment_outlined, size: 40, color: t.inkMuted.withValues(alpha: 0.6)),
                  const SizedBox(height: 8),
                  Text(
                    'لا توجد معالجات مسجلة حتى الآن.\nاختر أداة من الأعلى واضغط على السن لتطبيقه.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 13, color: t.inkMuted),
                  ),
                ],
              ),
            )
          else
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: records.length,
              separatorBuilder: (_, _) => Divider(color: t.border.withValues(alpha: 0.4), height: 1),
              itemBuilder: (context, index) {
                final r = records[index];
                return InkWell(
                  onTap: () => onRecordTap?.call(r),
                  borderRadius: BorderRadius.circular(8),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
                    child: Row(
                      children: [
                        // 1. Date (Formatted Arabic/Smart)
                        Text(
                          DateFmt.formatIso(r.date),
                          style: TextStyle(fontSize: 12, color: t.inkMuted, fontWeight: FontWeight.w600),
                        ),
                        const Spacer(),

                        // 2. Treatment name with bullet dot
                        Text(
                          r.displayName,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: r.isRemoval ? t.inkMuted : t.ink,
                            decoration: r.isRemoval ? TextDecoration.lineThrough : null,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: r.tool?.color ?? t.inkMuted,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 16),

                        // 3. Tooth Badge on the right
                        Container(
                          width: 44,
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            border: Border.all(color: t.border),
                            borderRadius: BorderRadius.circular(8),
                            color: t.canvas,
                          ),
                          child: Text(
                            '${r.tooth}',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: t.ink,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }

  Future<void> _confirmReset(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('إعادة تعيين المخطط'),
        content: const Text('سيُمسح التحديد المؤقت فقط. السجلات الطبية المحفوظة لن تتغير.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFEF4444)),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('إعادة تعيين العرض'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      onReset();
    }
  }
}
