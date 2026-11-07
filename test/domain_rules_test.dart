import 'package:flutter_test/flutter_test.dart';
import 'package:clinit/domain/rules.dart';

void main(){
  test('FDI permanent + primary teeth, correctly arranged',(){
    expect(DentalRules.permanent.length,32);
    expect(DentalRules.primary.length,20);
    expect(DentalRules.permanent.toSet().length,32);
    expect(DentalRules.primary.toSet().length,20);
    expect(DentalRules.isPrimary(51),true);
    expect(DentalRules.isAnterior(11),true);
    expect(DentalRules.surfaces(26),contains('O'));
    expect(DentalRules.surfaces(11),contains('I'));
  });
  test('Arabic search normalization',(){
    expect(ArabicSearch.normalize('أَحْمَدُ'),'احمد');
    expect(ArabicSearch.normalize('فاطمة'),'فاطمه');
    expect(ArabicSearch.matches('ابراهيم',['إبراهيم سعيد']),true);
  });
  test('Money conversion precise integer cents',(){
    expect(MoneyRules.parseMinor('250.50'),25050);
    expect(MoneyRules.parseMinor('0.01'),1);
    expect(MoneyRules.lineTotal(unitMinor:25050,quantity:1,discountMinor:2000),23050);
    expect(MoneyRules.tax(38050,1500),5708);
    expect(MoneyRules.format(43758),'437.58');
    expect(()=>MoneyRules.parseMinor('1.005'),throwsFormatException);
  });
  test('Role security denies defaults',(){
    expect(AccessRules.permitted('receptionist','dental','view'),false);
    expect(AccessRules.permitted('accountant','encounters','view'),false);
    expect(AccessRules.permitted('receptionist','billing','create'),true);
    expect(AccessRules.permitted('owner','users','edit'),true);
    expect(AccessRules.permitted('doctor','licensing','edit'),false);
    expect(AccessRules.permitted('unknown','patients','view'),false);
  });
  test('Appointment overlap with adjacent intervals',(){
    final a=DateTime.utc(2026,11,7,10),b=DateTime.utc(2026,11,7,11);
    expect(AppointmentRules.overlaps(a,b,a.add(const Duration(minutes:30)),b.add(const Duration(hours:1))),true);
    expect(AppointmentRules.overlaps(a,b,b,b.add(const Duration(minutes:30))),false);
  });
  test('Age class derives from birth and never from sex',(){
    expect(PatientRules.ageGroup(PatientRules.ageFrom('2020-01-01')),'طفل');
    expect(PatientRules.ageGroup(PatientRules.ageFrom('2000-01-01')),'بالغ');
    expect(PatientRules.ageGroup(null),'غير محدد');
    expect(PatientRules.ageFrom('1890-01-01'),null);
    expect(PatientRules.sexLabel('male'),'ذكر');
    expect(PatientRules.validate(name:'ع',sex:'male'),isNotNull);
    expect(PatientRules.validate(name:'علي',sex:'male'),null);
    expect(PatientRules.validate(name:'علي أحمد',sex:'child'),isNotNull);
    expect(PatientRules.validate(name:'علي أحمد',sex:'male',birth:'2020-01-01'),null);
  });
}
