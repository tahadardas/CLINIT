import 'package:flutter/material.dart';

import '../domain/rules.dart';
import 'dental_arch_geometry.dart';

/// A touchable occlusal view for the selected tooth. Codes remain compatible
/// with stored B/L findings; labels clarify facial and palatal anatomy.
class DentalSurfaceDiagram extends StatelessWidget {
  const DentalSurfaceDiagram({
    super.key,
    required this.tooth,
    required this.onSurfaceSelected,
  });

  final int tooth;
  final ValueChanged<String>? onSurfaceSelected;

  @override
  Widget build(BuildContext context) {
    final cells = DentalArchGeometry.surfaceCells(tooth);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('أسطح السن $tooth — اختر من الرسم',
            style: const TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        SizedBox(
          width: 132,
          height: 132,
          child: Stack(
            children: [
              for (final entry in cells.entries)
                Positioned(
                  left: entry.value.column * 44.0,
                  top: entry.value.row * 44.0,
                  width: 44,
                  height: 44,
                  child: Semantics(
                    button: true,
                    enabled: onSurfaceSelected != null,
                    label: 'سطح ${DentalRules.surfaceLabelFor(tooth, entry.key)} للسن $tooth',
                    child: Tooltip(
                      message: DentalRules.surfaceLabelFor(tooth, entry.key),
                      child: Material(
                        shape: RoundedRectangleBorder(
                          side: const BorderSide(color: Color(0xFF0F766E)),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        color: entry.value.row == 1 && entry.value.column == 1
                            ? const Color(0xFFCCFBF1)
                            : const Color(0xFFF5F8FA),
                        child: InkWell(
                          onTap: onSurfaceSelected == null
                              ? null
                              : () => onSurfaceSelected!(entry.key),
                          child: Center(
                            child: Text(entry.key,
                                style: const TextStyle(fontWeight: FontWeight.bold)),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
