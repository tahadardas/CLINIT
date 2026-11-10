import 'dart:math' as math;

/// Pure domain rules shared by Windows and Android. This library must not import Flutter.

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

  static String surfaceLabel(String code) => surfaceLabels[code] ?? code;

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
    return '$type — ${quadrants[q]} ($code)';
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

  static int parseMinor(String input) {
    final t = input.trim().replaceAll(',', '').replaceAll(' ', '').replaceAll('٬', '');
    final m = RegExp(r'^(-?)(\d+)(?:[.](\d{1,2}))?$').firstMatch(t);
    if (m == null) throw const FormatException('مبلغ غير صحيح، استخدم منزلتين عشريتين كحد أقصى');
    final whole = int.parse(m.group(2)!);
    final fraction = (m.group(3) ?? '').padRight(2, '0');
    return (m.group(1) == '-' ? -1 : 1) * (whole * 100 + int.parse(fraction));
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
  'appointments': 'المواعيد',
  'dental': 'مخطط الأسنان',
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

const actions = <String>['view', 'create', 'edit', 'delete', 'sign', 'export'];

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
      'encounters:view', 'encounters:create', 'encounters:edit', 'encounters:sign',
      'prescriptions:view', 'prescriptions:create', 'prescriptions:sign',
      'billing:view', 'billing:create', 'billing:collect', 'profits:view', 'profits:create', 'profits:edit',
    },
    'receptionist': {
      'dashboard:view', 'patients:view', 'patients:create', 'patients:edit',
      'appointments:view', 'appointments:create', 'appointments:edit',
      'billing:view', 'billing:create',
    },
    'accountant': {
      'dashboard:view', 'patients:view', 'appointments:view',
      'billing:view', 'billing:create', 'billing:edit', 'profits:view', 'profits:create', 'profits:edit',
    },
    'manager': {
      'dashboard:view', 'patients:view', 'appointments:view', 'appointments:create',
      'appointments:edit', 'billing:view', 'billing:create', 'profits:view', 'profits:create', 'profits:edit',
      'users:view',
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
      role == 'owner' || role == 'doctor' || role == 'manager';

  static bool seesFinance(String role) =>
      role == 'owner' || role == 'doctor' || role == 'accountant' || role == 'manager';
}

class DateFmt {
  DateFmt._();

  static String date(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  static String time(DateTime d) =>
      '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

  static String dateTime(DateTime d) => '${date(d)} ${time(d)}';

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
