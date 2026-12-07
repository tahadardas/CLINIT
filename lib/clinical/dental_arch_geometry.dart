import 'dart:math' as math;

import '../domain/rules.dart';

/// Viewer coordinates: the patient's right remains on the left of the chart.
/// Values are presentation positions only; FDI identifiers remain the data keys.
class DentalToothPosition {
  const DentalToothPosition(this.tooth, this.xFraction, this.top);

  final int tooth;
  final double xFraction;
  final double top;
}

class DentalArchGeometry {
  DentalArchGeometry._();

  static const minWidth = 650.0;
  static const height = 165.0;

  static List<DentalToothPosition> positions({
    required bool upper,
    required bool primary,
  }) {
    final teeth = DentalRules.archTeeth(upper: upper, primary: primary);
    final margin = primary ? 0.18 : 0.06;
    final span = 1 - 2 * margin;
    return List<DentalToothPosition>.generate(teeth.length, (index) {
      final x = margin + span * index / (teeth.length - 1);
      final distanceFromMidline = (2 * x - 1).abs();
      final curve = math.pow(distanceFromMidline, 1.6).toDouble();
      final top = 8 + 48 * (upper ? curve : 1 - curve);
      return DentalToothPosition(teeth[index], x, top);
    }, growable: false);
  }
}
