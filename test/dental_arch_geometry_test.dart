import 'package:clinit/clinical/dental_arch_geometry.dart';
import 'package:clinit/domain/rules.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('FDI arches retain patient-right to viewer-left order', () {
    expect(DentalRules.archTeeth(upper: true, primary: false), [
      18, 17, 16, 15, 14, 13, 12, 11, 21, 22, 23, 24, 25, 26, 27, 28,
    ]);
    expect(DentalRules.archTeeth(upper: false, primary: false), [
      48, 47, 46, 45, 44, 43, 42, 41, 31, 32, 33, 34, 35, 36, 37, 38,
    ]);
    expect(DentalRules.archTeeth(upper: true, primary: true), [
      55, 54, 53, 52, 51, 61, 62, 63, 64, 65,
    ]);
    expect(DentalRules.archTeeth(upper: false, primary: true), [
      85, 84, 83, 82, 81, 71, 72, 73, 74, 75,
    ]);
  });

  test('upper and lower arcs have opposite curvature without crossing midline', () {
    for (final primary in [false, true]) {
      final upper = DentalArchGeometry.positions(upper: true, primary: primary);
      final lower = DentalArchGeometry.positions(upper: false, primary: primary);
      final middle = upper.length ~/ 2;
      expect(upper.length, primary ? 10 : 16);
      expect(upper.first.xFraction, lessThan(upper[middle - 1].xFraction));
      expect(upper[middle - 1].xFraction, lessThan(upper[middle].xFraction));
      expect(upper[middle].xFraction, lessThan(upper.last.xFraction));
      expect(upper.first.top, greaterThan(upper[middle - 1].top));
      expect(lower.first.top, lessThan(lower[middle - 1].top));
      expect(upper.map((position) => position.tooth).toSet().length, upper.length);
    }
  });

  test('primary and permanent numbering are never confused', () {
    expect(DentalRules.palmerLabel(51), 'A');
    expect(DentalRules.palmerLabel(55), 'E');
    expect(DentalRules.palmerLabel(11), '1');
    expect(DentalRules.universalLabel(55), 'A');
    expect(DentalRules.universalLabel(65), 'J');
    expect(DentalRules.universalLabel(75), 'K');
    expect(DentalRules.universalLabel(85), 'T');
    expect(DentalRules.universalLabel(18), '1');
    expect(DentalRules.universalLabel(48), '32');
    expect(() => DentalRules.universalNumber(55), throwsArgumentError);
  });

  test('surface targets follow midline and jaw without changing stored codes', () {
    final upperRight = DentalArchGeometry.surfaceCells(16);
    final upperLeft = DentalArchGeometry.surfaceCells(26);
    final lowerRight = DentalArchGeometry.surfaceCells(46);
    expect(upperRight['M']!.column, greaterThan(upperRight['D']!.column));
    expect(upperLeft['M']!.column, lessThan(upperLeft['D']!.column));
    expect(upperRight['B']!.row, lessThan(upperRight['L']!.row));
    expect(lowerRight['B']!.row, greaterThan(lowerRight['L']!.row));
    expect(upperRight.keys, contains('O'));
    expect(DentalArchGeometry.surfaceCells(51).keys, contains('I'));
    expect(DentalRules.surfaceLabelFor(11, 'B'), 'شفوي');
    expect(DentalRules.surfaceLabelFor(16, 'L'), 'حنكي');
    expect(DentalRules.surfaceLabelFor(46, 'L'), 'لساني');
    expect(() => DentalArchGeometry.surfaceCells(99), throwsArgumentError);
  });
}
