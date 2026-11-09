import 'package:flutter_test/flutter_test.dart';
import 'package:clinit/clinical/form_engine.dart';

void main() {
  group('Clinical Form Engine (Medplum/FHIR/FormBuilder Concept)', () {
    test('JSON serialization and round-trip parsing matches schema', () {
      final original = FormCatalog.dentalIntake;
      final jsonStr = original.toJsonString();
      final parsed = FormSchema.fromJsonString(jsonStr);

      expect(parsed.sections.length, original.sections.length);
      expect(parsed.sections.first.items.length, original.sections.first.items.length);
      expect(parsed.allItems.length, original.allItems.length);

      final bleedingItem = parsed.allItems.firstWhere((it) => it.id == 'bleeding_disorder');
      expect(bleedingItem.type, FormItemType.boolean);
      expect(bleedingItem.required, isTrue);

      final detailsItem = parsed.allItems.firstWhere((it) => it.id == 'anticoagulant_details');
      expect(detailsItem.enableWhen, isNotNull);
      expect(detailsItem.enableWhen!.targetId, 'bleeding_disorder');
      expect(detailsItem.enableWhen!.expectedValue, true);
    });

    test('Conditional visibility (enableWhen) evaluates correctly', () {
      final schema = FormCatalog.dentalIntake;
      final detailsItem = schema.allItems.firstWhere((it) => it.id == 'anticoagulant_details');

      // When bleeding_disorder is missing or false, details is not visible
      expect(detailsItem.isVisible({}), isFalse);
      expect(detailsItem.isVisible({'bleeding_disorder': false}), isFalse);

      // When bleeding_disorder is true, details is visible
      expect(detailsItem.isVisible({'bleeding_disorder': true}), isTrue);
    });

    test('Validation rules: required, numeric range, and conditional requirements', () {
      final schema = FormCatalog.dentalIntake;

      // Empty answers: required items fail
      final errorsEmpty = schema.validateAll({});
      expect(errorsEmpty.containsKey('bleeding_disorder'), isTrue);
      expect(errorsEmpty.containsKey('cardiac_conditions'), isTrue);
      expect(errorsEmpty.containsKey('diabetes'), isTrue);
      expect(errorsEmpty.containsKey('chief_dental_complaint'), isTrue);
      expect(errorsEmpty.containsKey('pain_intensity'), isTrue);

      // anticoagulant_details is NOT required when bleeding_disorder is false because it is hidden
      final errorsNonBleeder = schema.validateAll({
        'bleeding_disorder': false,
        'cardiac_conditions': false,
        'diabetes': 'غير مصاب',
        'chief_dental_complaint': 'فحص وتنظيف روتيني',
        'pain_intensity': 0,
      });
      expect(errorsNonBleeder, isEmpty);

      // But when bleeding_disorder is true and anticoagulant_details is empty, it fails
      final errorsBleederMissing = schema.validateAll({
        'bleeding_disorder': true,
        'cardiac_conditions': false,
        'diabetes': 'غير مصاب',
        'chief_dental_complaint': 'فحص وتنظيف روتيني',
        'pain_intensity': 0,
      });
      expect(errorsBleederMissing.containsKey('anticoagulant_details'), isTrue);

      // When pain_intensity is out of range 0..10
      final errorsBadRange = schema.validateAll({
        'bleeding_disorder': false,
        'cardiac_conditions': false,
        'diabetes': 'غير مصاب',
        'chief_dental_complaint': 'فحص وتنظيف روتيني',
        'pain_intensity': 15,
      });
      expect(errorsBadRange.containsKey('pain_intensity'), isTrue);
      expect(errorsBadRange['pain_intensity'], contains('10'));
    });

    test('General Review of Systems and Pediatric schemas validate accurately', () {
      final ros = FormCatalog.generalReviewOfSystems;
      final rosErrors = ros.validateAll({
        'systolic_bp': 120,
        'diastolic_bp': 80,
        'heart_rate': 72,
        'temperature_c': 37.0,
      });
      expect(rosErrors, isEmpty);

      final peds = FormCatalog.pediatricGrowth;
      final pedsErrors = peds.validateAll({
        'weight_kg': 14.5,
        'height_cm': 95.0,
        'vaccination_status': 'مكتملة حسب جدول العمر',
      });
      expect(pedsErrors, isEmpty);
    });
  });
}
