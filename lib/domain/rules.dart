import 'dart:math' as math;

/// Pure domain rules shared by Windows and Android. This library must not import Flutter.

enum DentalDentition { permanent, primary, mixed }

class DentalRules {
  DentalRules._();

  static const permanent = <int>[
    18, 17, 16, 15, 14, 13, 12, 11, 21, 22, 23, 24, 25, 26, 27, 28,
    48, 47, 46, 45, 44, 43, 42, 41, 31, 32, 33, 34, 35, 36, 37, 38,
  ];

  static const primary = <int>[
    55, 54, 53, 52, 51, 61, 62, 63, 64, 65,
    85, 84, 83, 82, 81, 71, 72, 73, 74, 75,
  ];

  static const upperPermanent = <int>[
    18, 17, 16, 15, 14, 13, 12, 11, 21, 22, 23, 24, 25, 26, 27, 28,
  ];
  static const lowerPermanent = <int>[
    48, 47, 46, 45, 44, 43, 42, 41, 31, 32, 33, 34, 35, 36, 37, 38,
  ];
  static const upperPrimary = <int>[55, 54, 53, 52, 51, 61, 62, 63, 64, 65];
  static const lowerPrimary = <int>[85, 84, 83, 82, 81, 71, 72, 73, 74, 75];

  static List<int> archTeeth({required bool upper, required bool primary}) =>
      upper
          ? (primary ? upperPrimary : upperPermanent)
          : (primary ? lowerPrimary : lowerPermanent);

  static bool valid(int code) => permanent.contains(code) || primary.contains(code);
  static bool isPrimary(int code) => primary.contains(code);
  static bool isAnterior(int code) => code % 10 <= 3;
  static int quadrant(int code) => code ~/ 10;

  static List<String> surfaces(int code) =>
      <String>['M', 'D', 'B', 'L', isAnterior(code) ? 'I' : 'O'];

  static const surfaceLabels = <String, String>{
    'M': 'إنسي',
    'D': 'وحشي',
    'B': 'دهليزي',
    'L': 'لساني',
    'O': 'إطباقي',
    'I': 'قاطع',
    'whole': 'السن كامل',
  };

  static int palmerNumber(int code) => code % 10;

  static String palmerLabel(int code) {
    if (!valid(code)) throw ArgumentError.value(code, 'code', 'رقم FDI غير صالح');
    return isPrimary(code) ? String.fromCharCode(64 + code % 10) : '${code % 10}';
  }

  static String universalLabel(int code) {
    if (!valid(code)) throw ArgumentError.value(code, 'code', 'رقم FDI غير صالح');
    if (!isPrimary(code)) return '${universalNumber(code)}';
    final position = code % 10;
    final index = switch (code ~/ 10) {
      5 => 5 - position,
      6 => 4 + position,
      7 => 15 - position,
      8 => 14 + position,
      _ => throw ArgumentError.value(code, 'code', 'رقم FDI غير صالح'),
    };
    return String.fromCharCode(65 + index);
  }

  static int universalNumber(int code) {
    if (!permanent.contains(code)) {
      throw ArgumentError.value(code, 'code', 'الترقيم الرقمي الأمريكي للأسنان الدائمة فقط');
    }
    const map = <int, int>{
      18: 1, 17: 2, 16: 3, 15: 4, 14: 5, 13: 6, 12: 7, 11: 8,
      21: 9, 22: 10, 23: 11, 24: 12, 25: 13, 26: 14, 27: 15, 28: 16,
      38: 17, 37: 18, 36: 19, 35: 20, 34: 21, 33: 22, 32: 23, 31: 24,
      41: 25, 42: 26, 43: 27, 44: 28, 45: 29, 46: 30, 47: 31, 48: 32,
    };
    return map[code]!;
  }

  static String surfaceLabel(String code) => surfaceLabels[code] ?? code;

  static String surfaceLabelFor(int tooth, String surface) {
    if (!valid(tooth)) throw ArgumentError.value(tooth, 'tooth', 'رقم FDI غير صالح');
    if (surface == 'B' && isAnterior(tooth)) return 'شفوي';
    if (surface == 'L' && const {1, 2, 5, 6}.contains(quadrant(tooth))) return 'حنكي';
    return surfaceLabel(surface);
  }

  static String description(int code) {
    if (!valid(code)) return 'رقم سن غير صالح';
    final q = code ~/ 10;
    final p = code % 10;
    final type = q > 4
        ? <String>['', 'قاطع مركزي لبني', 'قاطع جانبي لبني', 'ناب لبني', 'طاحن أول لبني', 'طاحن ثانٍ لبني'][p]
        : <String>['', 'قاطع مركزي', 'قاطع جانبي', 'ناب', 'ضاحك أول', 'ضاحك ثانٍ', 'طاحن أول', 'طاحن ثانٍ', 'ضرس العقل'][p];
    const quadrants = <int, String>{
      1: 'علوي أيمن',
      2: 'علوي أيسر',
      3: 'سفلي أيسر',
      4: 'سفلي أيمن',
      5: 'لبني علوي أيمن',
      6: 'لبني علوي أيسر',
      7: 'لبني سفلي أيسر',
      8: 'لبني سفلي أيمن',
    };
    return '$type (رقم $p) — ${quadrants[q]} ($code)';
  }

  static const conditions = <String, String>{
    'healthy': 'سليم',
    'caries': 'تسوس',
    'restoration_composite': 'حشوة كومبوزيت',
    'restoration_amalgam': 'حشوة أملغم',
    'crown': 'تاج / تلبيسة',
    'veneer': 'فينير',
    'bridge_abutment': 'دعامة جسر',
    'endodontic': 'معالجة عصب',
    'missing': 'مفقود',
    'implant': 'زرعة سنية',
    'fracture': 'كسر',
    'extraction': 'قلع مخطط',
    'sealant': 'سد الشقوق',
    'periodontal': 'التهاب لثة',
    'impacted': 'منطمر',
  };

  static String conditionLabel(String code) => conditions[code] ?? code;

  /// Highest priority condition wins when a tooth has multiple findings.
  static const conditionPriority = <String>[
    'implant', 'crown', 'veneer', 'endodontic', 'restoration_composite', 'restoration_amalgam',
    'caries', 'fracture', 'periodontal', 'sealant', 'impacted', 'extraction', 'missing', 'healthy',
  ];

  /// Projects the latest finding per tooth/surface into a chart state.
  static Map<int, Map<String, String>> project(Iterable<DentalFindingLike> findings) {
    final ordered = findings.toList()..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    final chart = <int, Map<String, String>>{};
    for (final f in ordered) {
      if (!valid(f.tooth)) continue;
      final tooth = chart.putIfAbsent(f.tooth, () => <String, String>{});
      tooth[f.surface] = f.condition;
      if (f.condition == 'missing' || f.condition == 'implant') {
        tooth['whole'] = f.condition;
      }
    }
    return chart;
  }

  static String? dominantCondition(Map<String, String>? surfaces) {
    if (surfaces == null || surfaces.isEmpty) return null;
    for (final c in conditionPriority) {
      if (surfaces.values.contains(c)) return c;
    }
    return surfaces.values.first;
  }

  static bool isMissing(Map<String, String>? surfaces) =>
      surfaces == null ? false : (surfaces['whole'] == 'missing');
}

class OrthopedicRules {
  OrthopedicRules._();

  static const regions = <String, String>{
    'all': 'كامل الهيكل العظمي',
    'skull': 'الجمجمة والوجه',
    'spine': 'العمود الفقري',
    'thorax': 'القفص الصدري والكتف',
    'upper_limb': 'الطرف العلوي',
    'pelvis': 'الحوض',
    'lower_limb': 'الطرف السفلي',
    'joints': 'المفاصل الرئيسية',
  };

  static const conditions = <String, String>{
    'normal': 'سليم وطبيعي',
    'fracture': 'كسر عظمي',
    'dislocation': 'خلع مفصلي',
    'osteoarthritis': 'تنكس / فصال عظمي',
    'contusion': 'رضة / كدمة عظمية',
    'deformity': 'تشوه خلقي / مكتسب',
    'osteoporosis': 'هشاشة عظام',
    'sprain': 'أذية أو تمزق رباطي',
  };

  static String conditionLabel(String code) => conditions[code] ?? code;

  static const healingStages = <String, String>{
    'acute': 'حاد (مرحلة الإصابة)',
    'soft_callus': 'دشبذ لين مبكر (2-3 أسابيع)',
    'hard_callus': 'دشبذ صلب (4-8 أسابيع)',
    'consolidated': 'التئام وتصلب كامل',
    'non_union': 'تأخر / عدم التئام',
    'mal_union': 'سوء اندمال مع انحراف',
  };

  static String healingStageLabel(String code) => healingStages[code] ?? code;

  static const statuses = <String, String>{
    'active': 'نشط وقيد العلاج',
    'healing': 'في مرحلة الالتئام',
    'resolved': 'شفي بالكامل',
    'chronic': 'حالة مزمنة مستقرة',
  };

  static String statusLabel(String code) => statuses[code] ?? code;

  static const procedureTypes = <String, String>{
    'consultation': 'استشارة وكشف سريري',
    'closed_reduction': 'رد كسر أو خلع مغلق',
    'casting': 'تجبير وجبيرة طبية',
    'orif': 'رد مفتوح وتثبيت داخلي (ORIF)',
    'im_nail': 'تثبيت نخاعي مقفل (IM Nail)',
    'arthroplasty': 'تبديل مفصل (Arthroplasty)',
    'arthroscopy': 'تنظير مفصل وإصلاح غضروف',
    'hardware_removal': 'إزالة صفائح وبراغي عظمية',
    'joint_injection': 'حقن مفصلي علاجي',
    'physiotherapy': 'تأهيل وعلاج فيزيائي',
  };

  static String procedureTypeLabel(String code) => procedureTypes[code] ?? code;

  static const implantTypes = <String, String>{
    'none': 'دون زرعات أو تثبيت',
    'plate_screws': 'شريحة وبراغي (Plates & Screws)',
    'im_nail': 'سفود نخاعي مقفل (IM Nail)',
    'k_wire': 'أسلاك كرشنر (K-Wires)',
    'prosthesis': 'مفصل اصطناعي (Prosthesis)',
    'cast': 'جبيرة ألياف زجاجية / جبس',
    'external_fixator': 'مثبت خارجي (External Fixator)',
  };

  static String implantTypeLabel(String code) => implantTypes[code] ?? code;

  /// Complete anatomical bone catalog with Arabic, Latin, and region mapping.
  static const bones = <String, ({String nameAr, String nameEn, String region})>{
    // Skull & Spine
    'cranium': (nameAr: 'الجمجمة (القحف)', nameEn: 'Cranium / Skull', region: 'skull'),
    'facial_bones': (nameAr: 'عظام الوجه والأنف', nameEn: 'Facial Bones', region: 'skull'),
    'mandible': (nameAr: 'عظم الفك السفلي', nameEn: 'Mandible', region: 'skull'),
    'cervical_spine': (nameAr: 'الفقرات الرقبية (C1-C7)', nameEn: 'Cervical Spine', region: 'spine'),
    'thoracic_spine': (nameAr: 'الفقرات الصدرية (T1-T12)', nameEn: 'Thoracic Spine', region: 'spine'),
    'lumbar_spine': (nameAr: 'الفقرات القطنية (L1-L5)', nameEn: 'Lumbar Spine', region: 'spine'),
    'sacrum_coccyx': (nameAr: 'العجز والعصعص', nameEn: 'Sacrum & Coccyx', region: 'spine'),

    // Thorax & Shoulders
    'clavicle_r': (nameAr: 'الترقوة اليمنى', nameEn: 'Right Clavicle', region: 'thorax'),
    'clavicle_l': (nameAr: 'الترقوة اليسرى', nameEn: 'Left Clavicle', region: 'thorax'),
    'scapula_r': (nameAr: 'لوح الكتف الأيمن', nameEn: 'Right Scapula', region: 'thorax'),
    'scapula_l': (nameAr: 'لوح الكتف الأيسر', nameEn: 'Left Scapula', region: 'thorax'),
    'sternum': (nameAr: 'عظم القص', nameEn: 'Sternum', region: 'thorax'),
    'ribs_r': (nameAr: 'الأضلاع اليمنى', nameEn: 'Right Ribs', region: 'thorax'),
    'ribs_l': (nameAr: 'الأضلاع اليسرى', nameEn: 'Left Ribs', region: 'thorax'),

    // Upper Limbs
    'humerus_r': (nameAr: 'عضد أيمن', nameEn: 'Right Humerus', region: 'upper_limb'),
    'radius_r': (nameAr: 'كعبرة يمنى', nameEn: 'Right Radius', region: 'upper_limb'),
    'ulna_r': (nameAr: 'زند أيمن', nameEn: 'Right Ulna', region: 'upper_limb'),
    'carpals_r': (nameAr: 'رسغ اليد اليمنى', nameEn: 'Right Carpal Bones', region: 'upper_limb'),
    'hand_r': (nameAr: 'أمشاط وسلاميات اليد اليمنى', nameEn: 'Right Metacarpals & Phalanges', region: 'upper_limb'),

    'humerus_l': (nameAr: 'عضد أيسر', nameEn: 'Left Humerus', region: 'upper_limb'),
    'radius_l': (nameAr: 'كعبرة يسرى', nameEn: 'Left Radius', region: 'upper_limb'),
    'ulna_l': (nameAr: 'زند أيسر', nameEn: 'Left Ulna', region: 'upper_limb'),
    'carpals_l': (nameAr: 'رسغ اليد اليسرى', nameEn: 'Left Carpal Bones', region: 'upper_limb'),
    'hand_l': (nameAr: 'أمشاط وسلاميات اليد اليسرى', nameEn: 'Left Metacarpals & Phalanges', region: 'upper_limb'),

    // Pelvis
    'pelvis_r': (nameAr: 'عظم الحوض الأيمن', nameEn: 'Right Hemipelvis / Ilium', region: 'pelvis'),
    'pelvis_l': (nameAr: 'عظم الحوض الأيسر', nameEn: 'Left Hemipelvis / Ilium', region: 'pelvis'),

    // Lower Limbs
    'femur_r': (nameAr: 'عظم الفخذ الأيمن', nameEn: 'Right Femur', region: 'lower_limb'),
    'patella_r': (nameAr: 'صابونة الركبة اليمنى (الرضفة)', nameEn: 'Right Patella', region: 'lower_limb'),
    'tibia_r': (nameAr: 'ظنبوب أيمن (القصبة)', nameEn: 'Right Tibia', region: 'lower_limb'),
    'fibula_r': (nameAr: 'شظية يمنى', nameEn: 'Right Fibula', region: 'lower_limb'),
    'tarsals_r': (nameAr: 'عظام الكاحل والعقب الأيمن', nameEn: 'Right Tarsus & Calcaneus', region: 'lower_limb'),
    'foot_r': (nameAr: 'أمشاط وسلاميات القدم اليمنى', nameEn: 'Right Metatarsals & Phalanges', region: 'lower_limb'),

    'femur_l': (nameAr: 'عظم الفخذ الأيسر', nameEn: 'Left Femur', region: 'lower_limb'),
    'patella_l': (nameAr: 'صابونة الركبة اليسرى (الرضفة)', nameEn: 'Left Patella', region: 'lower_limb'),
    'tibia_l': (nameAr: 'ظنبوب أيسر (القصبة)', nameEn: 'Left Tibia', region: 'lower_limb'),
    'fibula_l': (nameAr: 'شظية يسرى', nameEn: 'Left Fibula', region: 'lower_limb'),
    'tarsals_l': (nameAr: 'عظام الكاحل والعقب الأيسر', nameEn: 'Left Tarsus & Calcaneus', region: 'lower_limb'),
    'foot_l': (nameAr: 'أمشاط وسلاميات القدم اليسرى', nameEn: 'Left Metatarsals & Phalanges', region: 'lower_limb'),

    // Major Joints
    'joint_shoulder_r': (nameAr: 'مفصل الكتف الأيمن', nameEn: 'Right Shoulder Joint', region: 'joints'),
    'joint_shoulder_l': (nameAr: 'مفصل الكتف الأيسر', nameEn: 'Left Shoulder Joint', region: 'joints'),
    'joint_elbow_r': (nameAr: 'مفصل المرفق الأيمن', nameEn: 'Right Elbow Joint', region: 'joints'),
    'joint_elbow_l': (nameAr: 'مفصل المرفق الأيسر', nameEn: 'Left Elbow Joint', region: 'joints'),
    'joint_wrist_r': (nameAr: 'مفصل الرسغ الأيمن', nameEn: 'Right Wrist Joint', region: 'joints'),
    'joint_wrist_l': (nameAr: 'مفصل الرسغ الأيسر', nameEn: 'Left Wrist Joint', region: 'joints'),
    'joint_hip_r': (nameAr: 'مفصل الورك الأيمن', nameEn: 'Right Hip Joint', region: 'joints'),
    'joint_hip_l': (nameAr: 'مفصل الورك الأيسر', nameEn: 'Left Hip Joint', region: 'joints'),
    'joint_knee_r': (nameAr: 'مفصل الركبة الأيمن', nameEn: 'Right Knee Joint', region: 'joints'),
    'joint_knee_l': (nameAr: 'مفصل الركبة الأيسر', nameEn: 'Left Knee Joint', region: 'joints'),
    'joint_ankle_r': (nameAr: 'مفصل الكاحل الأيمن', nameEn: 'Right Ankle Joint', region: 'joints'),
    'joint_ankle_l': (nameAr: 'مفصل الكاحل الأيسر', nameEn: 'Left Ankle Joint', region: 'joints'),
  };

  static String boneName(String id) => bones[id]?.nameAr ?? id;
  static String boneNameEn(String id) => bones[id]?.nameEn ?? id;
  static String boneRegion(String id) => bones[id]?.region ?? 'other';
}

abstract class DentalFindingLike {
  int get tooth;
  String get surface;
  String get condition;
  DateTime get createdAt;
}

class ArabicSearch {
  ArabicSearch._();

  static const _diacritics = '\u064B\u064C\u064D\u064E\u064F\u0650\u0651\u0652\u0653\u0654\u0655\u0670\u0640';

  static String normalize(String source) {
    final out = StringBuffer();
    for (final rune in source.trim().toLowerCase().runes) {
      final c = String.fromCharCode(rune);
      if (_diacritics.contains(c)) continue;
      out.write(switch (c) {
        'أ' || 'إ' || 'آ' || 'ٱ' => 'ا',
        'ة' => 'ه',
        'ى' || 'ي' => 'ي',
        'ؤ' => 'و',
        'ئ' => 'ي',
        '٠' => '0', '١' => '1', '٢' => '2', '٣' => '3', '٤' => '4',
        '٥' => '5', '٦' => '6', '٧' => '7', '٨' => '8', '٩' => '9',
        _ => c,
      });
    }
    return out.toString().replaceAll(RegExp(r'\s+'), ' ');
  }

  static bool matches(String query, Iterable<String?> fields) {
    final q = normalize(query);
    if (q.isEmpty) return true;
    return fields.any((s) => normalize(s ?? '').contains(q));
  }

  static List<String> tokens(String source) =>
      normalize(source).split(' ').where((t) => t.isNotEmpty).toList();
}

/// Money is always stored as integer minor units. No double arithmetic in persistence.
class MoneyRules {
  MoneyRules._();

  /// Every ledger amount is an integer number of hundredths, so only currencies
  /// whose minor unit is 1/100 may be selected. KWD/BHD/OMR/JOD use 1/1000 and
  /// would silently misstate every invoice; they need a scale column first.
  static const currencies = <String, String>{
    'USD': 'دولار أمريكي',
    'EUR': 'يورو',
    'GBP': 'جنيه إسترليني',
    'SAR': 'ريال سعودي',
    'AED': 'درهم إماراتي',
    'QAR': 'ريال قطري',
    'EGP': 'جنيه مصري',
    'TRY': 'ليرة تركية',
    'MAD': 'درهم مغربي',
    'TND': 'دينار تونسي',
    'DZD': 'دينار جزائري',
    'LYD': 'دينار ليبي',
    'IQD': 'دينار عراقي',
    'LBP': 'ليرة لبنانية',
    'SYP': 'ليرة سورية',
    'YER': 'ريال يمني',
    'SDG': 'جنيه سوداني',
    'MRU': 'أوقية موريتانية',
  };

  static String currencyLabel(String code) => currencies[code] ?? code;

  /// Converts minor units for display only. [rate] is reporting units per one
  /// ledger unit; decimal parsing and rounding use integers, never binary floats.
  static int convertForDisplay(int minor, String rate) {
    final match = RegExp(r'^(\d{1,9})(?:\.(\d{1,6}))?$').firstMatch(rate);
    if (match == null) throw const FormatException('سعر صرف غير صالح');
    final fraction = match.group(2) ?? '';
    final denominator = BigInt.from(10).pow(fraction.length);
    final numerator = BigInt.parse('${match.group(1)}$fraction');
    if (numerator == BigInt.zero) throw const FormatException('سعر الصرف يجب أن يكون أكبر من الصفر');
    final absolute = BigInt.from(minor).abs() * numerator;
    final rounded = (absolute + denominator ~/ BigInt.two) ~/ denominator;
    final signed = minor < 0 ? -rounded : rounded;
    if (signed.bitLength > 62) throw RangeError('قيمة التقرير تتجاوز المجال المدعوم');
    return signed.toInt();
  }

  static int parseMinor(String input) {
    final t = input.trim().replaceAll(',', '').replaceAll(' ', '').replaceAll('٬', '');
    final m = RegExp(r'^(-?)(\d+)(?:[.](\d{1,2}))?$').firstMatch(t);
    if (m == null) throw const FormatException('مبلغ غير صحيح، استخدم منزلتين عشريتين كحد أقصى');
    final whole = int.parse(m.group(2)!);
    final fraction = (m.group(3) ?? '').padRight(2, '0');
    return (m.group(1) == '-' ? -1 : 1) * (whole * 100 + int.parse(fraction));
  }

  static int? tryParseMinor(String? input) {
    if (input == null || input.trim().isEmpty) return null;
    try {
      return parseMinor(input);
    } catch (_) {
      return null;
    }
  }

  static String format(int minor, {String currency = ''}) {
    final n = minor.abs();
    final whole = (n ~/ 100).toString();
    final b = StringBuffer();
    for (var i = 0; i < whole.length; i++) {
      if (i > 0 && (whole.length - i) % 3 == 0) b.write(',');
      b.write(whole[i]);
    }
    final text = '${minor < 0 ? '-' : ''}$b.${(n % 100).toString().padLeft(2, '0')}';
    return currency.isEmpty ? text : '$text $currency';
  }

  static String formatPlain(int minor) => (minor / 100).toStringAsFixed(2);

  static int lineTotal({required int unitMinor, required int quantity, int discountMinor = 0}) {
    if (quantity <= 0 || unitMinor < 0 || discountMinor < 0) {
      throw ArgumentError('Invalid financial inputs');
    }
    if (discountMinor > unitMinor * quantity) {
      throw ArgumentError('الخصم يتجاوز قيمة البند');
    }
    return unitMinor * quantity - discountMinor;
  }

  static int tax(int taxableMinor, int basisPoints) {
    if (taxableMinor < 0 || basisPoints < 0) throw ArgumentError('Invalid tax');
    return (taxableMinor * basisPoints + 5000) ~/ 10000;
  }

  static int discount(int baseMinor, int basisPoints) {
    if (baseMinor < 0 || basisPoints < 0 || basisPoints > 10000) throw ArgumentError('Invalid discount');
    return (baseMinor * basisPoints + 5000) ~/ 10000;
  }

  static ({int subtotal, int discount, int tax, int total}) total(
    Iterable<({int unitMinor, int quantity, int discountMinor, int taxBp})> lines,
  ) {
    var subtotal = 0, discountTotal = 0, taxTotal = 0;
    for (final l in lines) {
      final line = lineTotal(unitMinor: l.unitMinor, quantity: l.quantity, discountMinor: l.discountMinor);
      subtotal += l.unitMinor * l.quantity;
      discountTotal += l.discountMinor;
      taxTotal += tax(line, l.taxBp);
    }
    return (subtotal: subtotal, discount: discountTotal, tax: taxTotal, total: subtotal - discountTotal + taxTotal);
  }
}

class AppointmentRules {
  AppointmentRules._();

  static const statuses = <String, String>{
    'scheduled': 'محجوز',
    'arrived': 'وصل',
    'in_progress': 'قيد المعالجة',
    'completed': 'مكتمل',
    'cancelled': 'ملغي',
    'no_show': 'لم يحضر',
  };

  static const allowedTransitions = <String, Set<String>>{
    'scheduled': {'arrived', 'in_progress', 'cancelled', 'no_show'},
    'arrived': {'in_progress', 'cancelled', 'no_show'},
    'in_progress': {'completed', 'cancelled'},
    'completed': <String>{},
    'cancelled': <String>{},
    'no_show': <String>{},
  };

  static bool overlaps(DateTime start, DateTime end, DateTime otherStart, DateTime otherEnd) {
    if (!start.isBefore(end)) throw ArgumentError('Invalid appointment interval');
    return start.isBefore(otherEnd) && end.isAfter(otherStart);
  }

  static bool canTransition(String from, String to) =>
      allowedTransitions[from]?.contains(to) ?? false;

  static bool blocksSlot(String status) => status != 'cancelled' && status != 'no_show';

  static List<({DateTime start, DateTime end})> freeSlots({
    required DateTime day,
    required int slotMinutes,
    required List<({DateTime start, DateTime end})> busy,
  }) {
    final start = DateTime(day.year, day.month, day.day, 8);
    final end = DateTime(day.year, day.month, day.day, 20);
    final result = <({DateTime start, DateTime end})>[];
    for (var t = start; t.isBefore(end); t = t.add(Duration(minutes: slotMinutes))) {
      final slotEnd = t.add(Duration(minutes: slotMinutes));
      final conflict = busy.any((b) => overlaps(t, slotEnd, b.start, b.end));
      if (!conflict) result.add((start: t, end: slotEnd));
    }
    return result;
  }
}

class PatientRules {
  PatientRules._();

  static int? ageFrom(String birthIso) {
    final d = DateTime.tryParse(birthIso);
    if (d == null) return null;
    final now = DateTime.now();
    var age = now.year - d.year;
    if (now.month < d.month || (now.month == d.month && now.day < d.day)) age--;
    return age < 0 || age > 130 ? null : age;
  }

  static String sexLabel(String code) => switch (code) {
        'male' => 'ذكر',
        'female' => 'أنثى',
        _ => 'غير محدد',
      };

  /// Age class is derived from the birth date, never stored and never a sex
  /// value (REQ-PAT-002). 18 is the adult threshold used across the product.
  static String ageGroup(int? age) => age == null ? 'غير محدد' : (age < 18 ? 'طفل' : 'بالغ');

  static String? validate({required String name, required String sex, String? birth, String? phone}) {
    if (name.trim().length < 3) return 'اسم المريض قصير جداً';
    if (!const ['male', 'female'].contains(sex)) return 'الجنس غير صالح';
    if (birth != null && birth.isNotEmpty && DateTime.tryParse(birth) == null) {
      return 'تاريخ الميلاد يجب أن يكون YYYY-MM-DD';
    }
    if (phone != null && phone.replaceAll(RegExp(r'[\s+\-()]'), '').isNotEmpty &&
        !RegExp(r'^\d{7,15}$').hasMatch(phone.replaceAll(RegExp(r'[\s+\-()]'), ''))) {
      return 'رقم الهاتف غير صالح';
    }
    return null;
  }
}

const resources = <String, String>{
  'dashboard': 'لوحة المعلومات',
  'patients': 'المرضى',
  'attachments_clinical': 'المرفقات السريرية',
  'attachments_administrative': 'المرفقات الإدارية',
  'appointments': 'المواعيد',
  'dental': 'مخطط الأسنان',
  'orthopedics': 'طب العظام والمفاصل',
  'encounters': 'الزيارات الطبية',
  'prescriptions': 'الوصفات الطبية',
  'billing': 'الفواتير والدفعات',
  'profits': 'التقارير والأرباح',
  'users': 'إدارة المستخدمين',
  'licensing': 'التراخيص والأجهزة',
  'backup': 'النسخ والاستعادة',
  'audit': 'سجل التدقيق',
  'settings': 'إعدادات العيادة',
};

const actions = <String>['view', 'create', 'edit', 'delete', 'sign', 'print', 'export', 'collect'];

const roleLabels = <String, String>{
  'owner': 'الطبيب المالك',
  'doctor': 'طبيب',
  'receptionist': 'استقبال',
  'accountant': 'محاسب',
  'manager': 'مدير',
};

class AccessRules {
  AccessRules._();

  static const roleDefaults = <String, Set<String>>{
    'owner': {'*'},
    'doctor': {
      'dashboard:view', 'patients:view', 'patients:create', 'patients:edit',
      'appointments:view', 'appointments:create', 'appointments:edit',
      'dental:view', 'dental:create', 'dental:edit',
      'attachments_clinical:view', 'attachments_clinical:create', 'attachments_clinical:delete', 'attachments_clinical:export',
      'attachments_administrative:view', 'attachments_administrative:create', 'attachments_administrative:export',
      'orthopedics:view', 'orthopedics:create', 'orthopedics:edit',
      'encounters:view', 'encounters:create', 'encounters:edit', 'encounters:sign',
      'prescriptions:view', 'prescriptions:create', 'prescriptions:sign', 'prescriptions:print', 'prescriptions:export',
      'billing:view', 'billing:create', 'billing:collect', 'billing:print', 'billing:export', 'profits:view', 'profits:create', 'profits:edit',
    },
    'receptionist': {
      'dashboard:view', 'patients:view', 'patients:create', 'patients:edit',
      'appointments:view', 'appointments:create', 'appointments:edit',
      'billing:view', 'billing:create', 'billing:print', 'billing:export',
      'attachments_administrative:view', 'attachments_administrative:create', 'attachments_administrative:export',
    },
    'accountant': {
      'dashboard:view', 'patients:view', 'appointments:view',
      'billing:view', 'billing:create', 'billing:edit', 'billing:print', 'billing:export', 'profits:view', 'profits:create', 'profits:edit',
      'attachments_administrative:view',
    },
    'manager': {
      'dashboard:view', 'patients:view', 'appointments:view', 'appointments:create',
      'appointments:edit', 'billing:view', 'billing:create', 'billing:print', 'billing:export', 'profits:view', 'profits:create', 'profits:edit',
      'users:view',
      'attachments_administrative:view', 'attachments_administrative:create',
    },
  };

  /// Explicit deny always wins. An override of `false` beats role defaults.
  static bool permitted(String role, String resource, String action, {bool? override}) {
    if (!resources.containsKey(resource) || !actions.contains(action)) return false;
    if (role == 'owner') return true;
    if (override == false) return false;
    if (override == true) return true;
    return roleDefaults[role]?.contains('$resource:$action') ?? false;
  }

  /// Clinical fields are never replicated/exposed to roles without clinical access.
  static bool seesClinical(String role) =>
      role == 'owner' || role == 'doctor';

  static bool seesFinance(String role) =>
      role == 'owner' || role == 'doctor' || role == 'accountant' || role == 'manager';
}

class DateFmt {
  DateFmt._();

  static const List<String> arabicMonths = [
    'كانون الثاني',
    'شباط',
    'آذار',
    'نيسان',
    'أيار',
    'حزيران',
    'تموز',
    'آب',
    'أيلول',
    'تشرين الأول',
    'تشرين الثاني',
    'كانون الأول',
  ];

  static const List<String> arabicWeekdays = [
    'الإثنين',
    'الثلاثاء',
    'الأربعاء',
    'الخميس',
    'الجمعة',
    'السبت',
    'الأحد',
  ];

  static String date(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  static String time(DateTime d) =>
      '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

  static String dateTime(DateTime d) => '${date(d)} ${time(d)}';

  /// Arabic 12-hour formatted time (e.g. 04:30 م or 09:15 ص).
  static String arabicTime(DateTime d) {
    final period = d.hour >= 12 ? 'م' : 'ص';
    var hour = d.hour % 12;
    if (hour == 0) hour = 12;
    final min = d.minute.toString().padLeft(2, '0');
    return '$hour:$min $period';
  }

  /// Arabic formatted date (e.g. 14 تشرين الثاني 2026).
  static String arabicDate(DateTime d) {
    final mIndex = (d.month - 1).clamp(0, 11);
    return '${d.day} ${arabicMonths[mIndex]} ${d.year}';
  }

  /// Arabic formatted date with day name (e.g. السبت، 14 تشرين الثاني 2026).
  static String arabicDateWithDay(DateTime d) {
    final wIndex = (d.weekday - 1).clamp(0, 6);
    return '${arabicWeekdays[wIndex]}، ${arabicDate(d)}';
  }

  /// Arabic formatted date and 12-hour time (e.g. 14 تشرين الثاني 2026 · 04:30 م).
  static String arabicDateTime(DateTime d) => '${arabicDate(d)} · ${arabicTime(d)}';

  /// Smart humanized date: اليوم, أمس, غداً, or relative within 7 days, else Arabic date.
  static String smart(DateTime d) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final target = DateTime(d.year, d.month, d.day);
    final dayDiff = target.difference(today).inDays;

    if (dayDiff == 0) return 'اليوم (${arabicTime(d)})';
    if (dayDiff == -1) return 'أمس (${arabicTime(d)})';
    if (dayDiff == 1) return 'غداً (${arabicTime(d)})';

    if (dayDiff > 1 && dayDiff <= 7) return 'بعد $dayDiff أيام';
    if (dayDiff < -1 && dayDiff >= -7) return 'منذ ${-dayDiff} أيام';

    return arabicDate(d);
  }

  /// Safe helper that formats an ISO string or returns placeholder if null/empty.
  static String formatIso(String? raw, {bool smartMode = true}) {
    if (raw == null || raw.trim().isEmpty) return '—';
    final parsed = DateTime.tryParse(raw.trim());
    if (parsed == null) return raw;
    return smartMode ? smart(parsed) : arabicDate(parsed);
  }

  static String relative(DateTime d) {
    final diff = DateTime.now().difference(d);
    if (diff.inMinutes < 1) return 'الآن';
    if (diff.inMinutes < 60) return 'منذ ${diff.inMinutes} دقيقة';
    if (diff.inHours < 24) return 'منذ ${diff.inHours} ساعة';
    if (diff.inDays < 30) return 'منذ ${diff.inDays} يوم';
    return date(d);
  }

  static String monthLabel(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}';
}

class ReportRules {
  ReportRules._();

  /// Groups integer minor amounts by a date key.
  static Map<String, int> groupByDay(Iterable<({DateTime at, int amount})> rows) {
    final out = <String, int>{};
    for (final r in rows) {
      final key = DateFmt.date(r.at);
      out[key] = (out[key] ?? 0) + r.amount;
    }
    return out;
  }

  static List<({String label, int value})> lastDays(Map<String, int> byDay, {int days = 14}) {
    final now = DateTime.now();
    final out = <({String label, int value})>[];
    for (var i = days - 1; i >= 0; i--) {
      final d = now.subtract(Duration(days: i));
      out.add((label: DateFmt.date(d), value: byDay[DateFmt.date(d)] ?? 0));
    }
    return out;
  }

  static double growth(double previous, double current) {
    if (previous == 0) return current == 0 ? 0 : 1;
    return (current - previous) / previous;
  }

  static int clampNonNegative(int v) => math.max(0, v);
}
