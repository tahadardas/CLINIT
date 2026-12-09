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

  /// Five visible surface targets in an occlusal diagram for one FDI tooth.
  /// Mesial always faces the midline; buccal faces the outside of its jaw.
  static Map<String, ({int row, int column})> surfaceCells(int tooth) {
    if (!DentalRules.valid(tooth)) {
      throw ArgumentError.value(tooth, 'tooth', 'رقم FDI غير صالح');
    }
    final quadrant = DentalRules.quadrant(tooth);
    final patientRight = const {1, 4, 5, 8}.contains(quadrant);
    final upper = const {1, 2, 5, 6}.contains(quadrant);
    final center = DentalRules.isAnterior(tooth) ? 'I' : 'O';
    return {
      'M': (row: 1, column: patientRight ? 2 : 0),
      'D': (row: 1, column: patientRight ? 0 : 2),
      'B': (row: upper ? 0 : 2, column: 1),
      'L': (row: upper ? 2 : 0, column: 1),
      center: (row: 1, column: 1),
    };
  }
}
