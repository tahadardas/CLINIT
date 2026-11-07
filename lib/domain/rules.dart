import 'package:flutter/foundation.dart';

/// Ported from src/domain/dental.ts, corrected for FDI numbering and anterior surfaces.
class DentalRules {
  static const permanent = <int>[
    18,17,16,15,14,13,12,11,21,22,23,24,25,26,27,28,
    48,47,46,45,44,43,42,41,31,32,33,34,35,36,37,38,
  ];
  static const primary = <int>[
    55,54,53,52,51,61,62,63,64,65,
    85,84,83,82,81,71,72,73,74,75,
  ];
  static bool valid(int code) => permanent.contains(code) || primary.contains(code);
  static bool isPrimary(int code) => primary.contains(code);
  static bool isAnterior(int code) => code % 10 <= 3;
  static List<String> surfaces(int code) =>
    <String>['M', 'D', 'B', 'L', isAnterior(code) ? 'I' : 'O'];
  static String description(int code) {
    if (!valid(code)) return 'رقم سن غير صالح';
    final q = code ~/ 10;
    final p = code % 10;
    final type = q > 4
      ? <String>['','قاطع مركزي لبني','قاطع جانبي لبني','ناب لبني','طاحن أول لبني','طاحن ثانٍ لبني'][p]
      : <String>['','قاطع مركزي','قاطع جانبي','ناب','ضاحك أول','ضاحك ثانٍ','طاحن أول','طاحن ثانٍ','ضرس العقل'][p];
    const quadrants = <int,String>{1:'علوي أيمن',2:'علوي أيسر',3:'سفلي أيسر',4:'سفلي أيمن',5:'لبني علوي أيمن',6:'لبني علوي أيسر',7:'لبني سفلي أيسر',8:'لبني سفلي أيمن'};
    return '$type - ${quadrants[q]} ($code)';
  }
}

class ArabicSearch {
  static String normalize(String source) {
    return source.trim().toLowerCase()
      .replaceAll(RegExp('[\u064B-\u065F\u0670]'), '')
      .replaceAll(RegExp('[أإآٱ]'), 'ا')
      .replaceAll('ة', 'ه')
      .replaceAll(RegExp('[ىي]'), 'ي');
  }
  static bool matches(String query, Iterable<String?> fields) {
    final q = normalize(query);
    return q.isEmpty || fields.any((s) => normalize(s ?? '').contains(q));
  }
}

/// Money is stored in minor units. No double arithmetic in persistence.
class MoneyRules {
  static int parseMinor(String input) {
    final t = input.trim().replaceAll(',', '').replaceAll(' ', '');
    final m = RegExp(r'^(-?)(\d+)(?:\.(\d{1,2}))?$').firstMatch(t);
    if (m == null) throw const FormatException('مبلغ غير صحيح، استخدم منزلتين عشريتين كحد أقصى');
    final whole = int.parse(m.group(2)!);
    final fraction = (m.group(3) ?? '').padRight(2, '0');
    return (m.group(1) == '-' ? -1 : 1) * (whole * 100 + (fraction.isEmpty ? 0 : int.parse(fraction)));
  }
  static String format(int minor) {
    final n = minor.abs();
    final whole = (n ~/ 100).toString();
    final b = StringBuffer();
    for (var i=0;i<whole.length;i++) {
      if (i>0 && (whole.length-i)%3==0) b.write(',');
      b.write(whole[i]);
    }
    return '${minor < 0 ? '-' : ''}${b.toString()}.${(n%100).toString().padLeft(2,'0')}';
  }
  static int lineTotal({required int priceMinor, required int quantity, int discountMinor=0}) {
    if (quantity <= 0 || priceMinor < 0 || discountMinor < 0) throw ArgumentError('Invalid financial inputs');
    return (priceMinor*quantity-discountMinor).clamp(0, 9223372036854775807).toInt();
  }
  static int tax(int taxableMinor, int basisPoints) {
    if (taxableMinor<0 || basisPoints<0) throw ArgumentError('Invalid tax');
    return ((taxableMinor*basisPoints)+5000) ~/ 10000;
  }
}

class AppointmentRules {
  static bool overlaps(DateTime start,DateTime end,DateTime otherStart,DateTime otherEnd) {
    if (!start.isBefore(end)) throw ArgumentError('Invalid appointment interval');
    return start.isBefore(otherEnd) && end.isAfter(otherStart);
  }
}

const resources = <String,String>{
  'dashboard':'لوحة المعلومات','patients':'المرضى','appointments':'المواعيد',
  'dental':'مخطط الأسنان','encounters':'الزيارات الطبية',
  'billing':'الفواتير والدفعات','profits':'تقارير الأرباح',
  'users':'إدارة المستخدمين','licensing':'التراخيص',
  'backup':'النسخ والاستعادة',
};
const actions = <String>['view','create','edit','delete','sign','export'];
class AccessRules {
  static const roleDefaults = <String,Set<String>>{
    'owner': {'*'},
    'doctor': {'dashboard:view','patients:view','patients:create','patients:edit','appointments:view','appointments:create','appointments:edit','dental:view','dental:create','dental:edit','encounters:view','encounters:create','encounters:sign','billing:view'},
    'receptionist': {'dashboard:view','patients:view','patients:create','patients:edit','appointments:view','appointments:create','appointments:edit','billing:view','billing:create'},
    'accountant': {'dashboard:view','patients:view','billing:view','billing:create','billing:edit','profits:view'},
    'manager': {'dashboard:view','patients:view','appointments:view','appointments:create','appointments:edit','billing:view','billing:create'},
  };
  static bool permitted(String role,String resource,String action,{bool? override}) {
    if (!resources.containsKey(resource) || !actions.contains(action)) return false;
    if (role=='owner') return true;
    if (override != null) return override;
    return roleDefaults[role]?.contains('$resource:$action') ?? false;
  }
}

@immutable
class Patient {
  const Patient({required this.id,required this.mrn,required this.name,required this.sex,required this.phone,required this.birth,required this.allergies,required this.history});
  final String id,mrn,name,sex,phone,birth,allergies,history;
  factory Patient.fromDb(Map<String,Object?> r)=>Patient(id:r['id'] as String,mrn:r['mrn'] as String,name:r['name'] as String,sex:r['sex'] as String,phone:r['phone'] as String,birth:r['birth'] as String,allergies:r['allergies'] as String,history:r['history'] as String);
}

@immutable
class Appointment {
  const Appointment({required this.id,required this.patientId,required this.patientName,required this.doctorId,required this.chair,required this.start,required this.end,required this.status});
  final String id,patientId,patientName,doctorId,chair,status;
  final DateTime start,end;
  factory Appointment.fromDb(Map<String,Object?> r)=>Appointment(id:r['id'] as String,patientId:r['patient_id'] as String,patientName:r['patient_name'] as String,doctorId:r['doctor_id'] as String,chair:r['chair'] as String,start:DateTime.parse(r['start_at'] as String).toLocal(),end:DateTime.parse(r['end_at'] as String).toLocal(),status:r['status'] as String);
}
