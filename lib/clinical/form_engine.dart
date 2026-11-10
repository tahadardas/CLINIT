import 'dart:convert';

/// Represents the data type of an item in a clinical form/questionnaire.
/// Aligned with HL7 FHIR Questionnaire.item.type.
enum FormItemType {
  string,
  text,
  integer,
  decimal,
  boolean,
  choice,
  multiChoice,
  date,
  group,
}

/// Evaluation operator for conditional item visibility (enableWhen).
enum ConditionOperator {
  equals,
  notEquals,
  greaterThan,
  lessThan,
  contains,
}

/// Conditional visibility rule controlling whether a question is displayed
/// based on the answer to another question in the form.
class EnableCondition {
  const EnableCondition({
    required this.targetId,
    this.operator = ConditionOperator.equals,
    required this.expectedValue,
  });

  final String targetId;
  final ConditionOperator operator;
  final Object? expectedValue;

  bool evaluate(Map<String, dynamic> answers) {
    final actual = answers[targetId];
    if (actual == null) return false;

    switch (operator) {
      case ConditionOperator.equals:
        return actual.toString().trim() == expectedValue.toString().trim();
      case ConditionOperator.notEquals:
        return actual.toString().trim() != expectedValue.toString().trim();
      case ConditionOperator.greaterThan:
        final actNum = num.tryParse(actual.toString());
        final expNum = num.tryParse(expectedValue.toString());
        if (actNum == null || expNum == null) return false;
        return actNum > expNum;
      case ConditionOperator.lessThan:
        final actNum = num.tryParse(actual.toString());
        final expNum = num.tryParse(expectedValue.toString());
        if (actNum == null || expNum == null) return false;
        return actNum < expNum;
      case ConditionOperator.contains:
        if (actual is Iterable) {
          return actual.map((e) => e.toString()).contains(expectedValue.toString());
        }
        return actual.toString().contains(expectedValue.toString());
    }
  }

  Map<String, dynamic> toJson() => {
        'target_id': targetId,
        'operator': operator.name,
        'expected_value': expectedValue,
      };

  factory EnableCondition.fromJson(Map<String, dynamic> json) => EnableCondition(
        targetId: json['target_id']?.toString() ?? '',
        operator: ConditionOperator.values.firstWhere(
          (e) => e.name == json['operator'],
          orElse: () => ConditionOperator.equals,
        ),
        expectedValue: json['expected_value'],
      );
}

/// A single clinical form field or questionnaire question.
class FormFieldItem {
  const FormFieldItem({
    required this.id,
    required this.label,
    required this.type,
    this.helpText = '',
    this.required = false,
    this.options = const [],
    this.minValue,
    this.maxValue,
    this.pattern,
    this.defaultValue,
    this.enableWhen,
    this.subItems = const [],
  });

  final String id;
  final String label;
  final FormItemType type;
  final String helpText;
  final bool required;
  final List<String> options;
  final num? minValue;
  final num? maxValue;
  final String? pattern;
  final Object? defaultValue;
  final EnableCondition? enableWhen;
  final List<FormFieldItem> subItems;

  bool isVisible(Map<String, dynamic> currentAnswers) {
    if (enableWhen == null) return true;
    return enableWhen!.evaluate(currentAnswers);
  }

  String? validate(Object? value, Map<String, dynamic> currentAnswers) {
    if (!isVisible(currentAnswers)) return null;

    if (required) {
      if (value == null) return 'هذا الحقل مطلوب';
      if (value is String && value.trim().isEmpty) return 'هذا الحقل مطلوب';
      if (value is List && value.isEmpty) return 'يرجى اختيار خيار واحد على الأقل';
    }

    if (value == null || (value is String && value.trim().isEmpty)) {
      return null;
    }

    if (type == FormItemType.integer || type == FormItemType.decimal) {
      final numVal = num.tryParse(value.toString());
      if (numVal == null) return 'يرجى إدخال قيمة رقمية صحيحة';
      if (minValue != null && numVal < minValue!) {
        return 'القيمة يجب ألا تقل عن $minValue';
      }
      if (maxValue != null && numVal > maxValue!) {
        return 'القيمة يجب ألا تتجاوز $maxValue';
      }
    }

    if (pattern != null && pattern!.isNotEmpty) {
      final reg = RegExp(pattern!);
      if (!reg.hasMatch(value.toString())) {
        return 'المدخل لا يطابق الصيغة السريرية المطلوبة';
      }
    }

    return null;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'label': label,
        'type': type.name,
        'help_text': helpText,
        'required': required,
        if (options.isNotEmpty) 'options': options,
        if (minValue != null) 'min_value': minValue,
        if (maxValue != null) 'max_value': maxValue,
        if (pattern != null) 'pattern': pattern,
        if (defaultValue != null) 'default_value': defaultValue,
        if (enableWhen != null) 'enable_when': enableWhen!.toJson(),
        if (subItems.isNotEmpty) 'sub_items': subItems.map((e) => e.toJson()).toList(),
      };

  factory FormFieldItem.fromJson(Map<String, dynamic> json) => FormFieldItem(
        id: json['id']?.toString() ?? '',
        label: json['label']?.toString() ?? '',
        type: FormItemType.values.firstWhere(
          (e) => e.name == json['type'],
          orElse: () => FormItemType.string,
        ),
        helpText: json['help_text']?.toString() ?? '',
        required: json['required'] == true,
        options: (json['options'] as List?)?.map((e) => e.toString()).toList() ?? const [],
        minValue: json['min_value'] as num?,
        maxValue: json['max_value'] as num?,
        pattern: json['pattern']?.toString(),
        defaultValue: json['default_value'],
        enableWhen: json['enable_when'] != null ? EnableCondition.fromJson(json['enable_when']) : null,
        subItems: (json['sub_items'] as List?)
                ?.map((e) => FormFieldItem.fromJson(e as Map<String, dynamic>))
                .toList() ??
            const [],
      );
}

/// A section or card grouping several questions.
class FormSection {
  const FormSection({
    required this.id,
    required this.title,
    this.description = '',
    required this.items,
  });

  final String id;
  final String title;
  final String description;
  final List<FormFieldItem> items;

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'description': description,
        'items': items.map((e) => e.toJson()).toList(),
      };

  factory FormSection.fromJson(Map<String, dynamic> json) => FormSection(
        id: json['id']?.toString() ?? '',
        title: json['title']?.toString() ?? '',
        description: json['description']?.toString() ?? '',
        items: (json['items'] as List?)
                ?.map((e) => FormFieldItem.fromJson(e as Map<String, dynamic>))
                .toList() ??
            const [],
      );
}

/// Clinical Form Schema Definition.
class FormSchema {
  const FormSchema({
    required this.sections,
  });

  final List<FormSection> sections;

  List<FormFieldItem> get allItems {
    final list = <FormFieldItem>[];
    for (final s in sections) {
      void collect(FormFieldItem it) {
        list.add(it);
        for (final sub in it.subItems) {
          collect(sub);
        }
      }

      for (final it in s.items) {
        collect(it);
      }
    }
    return list;
  }

  Map<String, String> validateAll(Map<String, dynamic> answers) {
    final errors = <String, String>{};
    for (final item in allItems) {
      final err = item.validate(answers[item.id], answers);
      if (err != null) {
        errors[item.id] = err;
      }
    }
    return errors;
  }

  String toJsonString() => jsonEncode({
        'sections': sections.map((e) => e.toJson()).toList(),
      });

  factory FormSchema.fromJsonString(String raw) {
    final map = jsonDecode(raw) as Map<String, dynamic>;
    final secList = (map['sections'] as List?)
            ?.map((e) => FormSection.fromJson(e as Map<String, dynamic>))
            .toList() ??
        const [];
    return FormSchema(sections: secList);
  }
}

/// Pre-packaged clinical specialty form templates.
class FormCatalog {
  /// Dental Pre-Op & Medical Risk Assessment
  static FormSchema get dentalIntake => const FormSchema(
        sections: [
          FormSection(
            id: 'dental_risk',
            title: 'تقييم المخاطر الطبية والجراحية للأسنان',
            description: 'فحص الحالات الجهازية والأدوية التي تؤثر على المعالجات السنية والجراحية',
            items: [
              FormFieldItem(
                id: 'bleeding_disorder',
                label: 'هل تعاني من اضطرابات نزف أو تتناول مميعات دم (وارفارين، أسبرين)؟',
                type: FormItemType.boolean,
                required: true,
                helpText: 'حاسم للقلع والجراحة وزراعة الأسنان',
              ),
              FormFieldItem(
                id: 'anticoagulant_details',
                label: 'اسم المميع، الجرعة، وآخر قياس INR',
                type: FormItemType.text,
                required: true,
                enableWhen: EnableCondition(
                  targetId: 'bleeding_disorder',
                  operator: ConditionOperator.equals,
                  expectedValue: true,
                ),
              ),
              FormFieldItem(
                id: 'cardiac_conditions',
                label: 'أمراض القلب (صمامات صنعية، سوابق التهاب شغاف، احتشاء حديث)',
                type: FormItemType.boolean,
                required: true,
                helpText: 'لتحديد الحاجة للمضادات الوقائية قبل التداخل',
              ),
              FormFieldItem(
                id: 'diabetes',
                label: 'مرض السكري',
                type: FormItemType.choice,
                required: true,
                options: ['غير مصاب', 'النوع الأول (معتمد على الإنسولين)', 'النوع الثاني (مضبوط)', 'النوع الثاني (غير مضبوط)'],
              ),
              FormFieldItem(
                id: 'last_hba1c',
                label: 'آخر قياس للخضاب الغلوكوزي (HbA1c %)',
                type: FormItemType.decimal,
                minValue: 4.0,
                maxValue: 18.0,
                enableWhen: EnableCondition(
                  targetId: 'diabetes',
                  operator: ConditionOperator.notEquals,
                  expectedValue: 'غير مصاب',
                ),
              ),
            ],
          ),
          FormSection(
            id: 'dental_symptoms',
            title: 'الأعراض والشكوى السنية الحالية',
            items: [
              FormFieldItem(
                id: 'chief_dental_complaint',
                label: 'الشكوى السنية الأساسية',
                type: FormItemType.choice,
                required: true,
                options: [
                  'ألم حاد ومستمر (لب الأسنان)',
                  'حساسية للحرارة أو البرودة',
                  'نزف وتورم في اللثة',
                  'كسر أو سقوط حشوة أو سن',
                  'فحص وتنظيف روتيني',
                  'استشارة تجميلية وتقويمية',
                ],
              ),
              FormFieldItem(
                id: 'pain_intensity',
                label: 'شدة الألم على المقياس البصري (0 لا يوجد ألم — 10 ألم شديد جداً)',
                type: FormItemType.integer,
                minValue: 0,
                maxValue: 10,
                required: true,
              ),
              FormFieldItem(
                id: 'night_pain',
                label: 'هل يوقظك الألم من النوم ليلاً؟',
                type: FormItemType.boolean,
              ),
            ],
          ),
        ],
      );

  /// General Review of Systems (ROS) for Internal Medicine / General Practice
  static FormSchema get generalReviewOfSystems => const FormSchema(
        sections: [
          FormSection(
            id: 'vital_signs',
            title: 'العلامات الحيوية والقياسات الأساسية',
            items: [
              FormFieldItem(
                id: 'systolic_bp',
                label: 'الضغط الانقباضي (Systolic mmHg)',
                type: FormItemType.integer,
                minValue: 60,
                maxValue: 260,
                required: true,
              ),
              FormFieldItem(
                id: 'diastolic_bp',
                label: 'الضغط الانبساطي (Diastolic mmHg)',
                type: FormItemType.integer,
                minValue: 40,
                maxValue: 160,
                required: true,
              ),
              FormFieldItem(
                id: 'heart_rate',
                label: 'معدل النبض (Pulse bpm)',
                type: FormItemType.integer,
                minValue: 30,
                maxValue: 220,
                required: true,
              ),
              FormFieldItem(
                id: 'temperature_c',
                label: 'درجة الحرارة (C°)',
                type: FormItemType.decimal,
                minValue: 34.0,
                maxValue: 43.0,
                required: true,
              ),
            ],
          ),
          FormSection(
            id: 'systems_screening',
            title: 'المراجعة الجهازية السريرية',
            items: [
              FormFieldItem(
                id: 'respiratory_symptoms',
                label: 'الأعراض التنفسية (سعال، ضيق تنفس، نفث دم)',
                type: FormItemType.boolean,
              ),
              FormFieldItem(
                id: 'respiratory_notes',
                label: 'تفاصيل الأعراض التنفسية والمدة',
                type: FormItemType.text,
                enableWhen: EnableCondition(
                  targetId: 'respiratory_symptoms',
                  operator: ConditionOperator.equals,
                  expectedValue: true,
                ),
              ),
              FormFieldItem(
                id: 'gi_symptoms',
                label: 'الأعراض الهضمية (غثيان، إقياء، ألم بطني، عسرة هضم)',
                type: FormItemType.boolean,
              ),
              FormFieldItem(
                id: 'gi_notes',
                label: 'تفاصيل الأعراض الهضمية وتكرارها',
                type: FormItemType.text,
                enableWhen: EnableCondition(
                  targetId: 'gi_symptoms',
                  operator: ConditionOperator.equals,
                  expectedValue: true,
                ),
              ),
            ],
          ),
        ],
      );

  /// Pediatric Growth and Development Form
  static FormSchema get pediatricGrowth => const FormSchema(
        sections: [
          FormSection(
            id: 'growth_parameters',
            title: 'مؤشرات النمو والتطور عند الأطفال',
            items: [
              FormFieldItem(
                id: 'weight_kg',
                label: 'الوزن (كغ)',
                type: FormItemType.decimal,
                minValue: 0.5,
                maxValue: 150.0,
                required: true,
              ),
              FormFieldItem(
                id: 'height_cm',
                label: 'الطول / القامة (سم)',
                type: FormItemType.decimal,
                minValue: 30.0,
                maxValue: 220.0,
                required: true,
              ),
              FormFieldItem(
                id: 'head_circumference_cm',
                label: 'محيط الرأس (سم)',
                type: FormItemType.decimal,
                minValue: 20.0,
                maxValue: 70.0,
              ),
              FormFieldItem(
                id: 'vaccination_status',
                label: 'حالة اللقاحات الوطنية',
                type: FormItemType.choice,
                required: true,
                options: ['مكتملة حسب جدول العمر', 'متأخرة عن موعدها', 'غير ملقح'],
              ),
              FormFieldItem(
                id: 'feeding_type',
                label: 'نمط التغذية',
                type: FormItemType.choice,
                options: ['رضاعة طبيعية حصرية', 'حليب صناعي', 'تغذية مختلطة', 'طعام الأسرة'],
              ),
            ],
          ),
        ],
      );

  /// Orthopedic & Musculoskeletal Clinical Evaluation Form
  static FormSchema get orthoExam => const FormSchema(
        sections: [
          FormSection(
            id: 'injury_and_trauma',
            title: 'تاريخ الإصابة وآلية الرض العظمي',
            items: [
              FormFieldItem(
                id: 'trauma_mechanism',
                label: 'آلية الرض أو سبب الشكوى',
                type: FormItemType.choice,
                required: true,
                options: [
                  'سقوط من علو / التواء',
                  'حادث سير / تصادم',
                  'إصابة رياضية',
                  'ألم تنكسي تدريجي دون رض',
                  'طلق ناري / شظايا',
                ],
              ),
              FormFieldItem(
                id: 'weight_bearing',
                label: 'القدرة على المشي وتحمل الوزن',
                type: FormItemType.choice,
                required: true,
                options: ['يتحمل الوزن كلياً', 'يتحمل جزئياً بمساعدة', 'عاجز عن المشي وتحمل الوزن'],
              ),
            ],
          ),
          FormSection(
            id: 'physical_exam',
            title: 'الفحص السريري العظمي والعصبي الوعائي',
            items: [
              FormFieldItem(
                id: 'deformity_present',
                label: 'وجود تشوه أو انحراف عظمي واضح',
                type: FormItemType.boolean,
              ),
              FormFieldItem(
                id: 'open_wound',
                label: 'وجود جرح مفتوح مقابل الكسر (كسر مفتوح)',
                type: FormItemType.boolean,
              ),
              FormFieldItem(
                id: 'neurovascular_intact',
                label: 'سلامة التروية الشريانية والأعصاب الطرفية',
                type: FormItemType.boolean,
                required: true,
              ),
              FormFieldItem(
                id: 'rom_restriction',
                label: 'تحديد أو عجز في مجال حركة المفصل (ROM)',
                type: FormItemType.choice,
                options: ['حركة حرة كاملة', 'تحدد خفيف مع ألم', 'تحدد شديد', 'انعدام الحركة تماماً'],
              ),
            ],
          ),
        ],
      );
}
