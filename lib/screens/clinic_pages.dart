import 'package:flutter/material.dart';
import '../domain/rules.dart';
import '../storage/clinic_store.dart';
import '../services/auth_service.dart';
import '../services/backup_service.dart';
import '../main.dart';

void notifyError(BuildContext context,Object e){
  if(!context.mounted)return;
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(e.toString()),backgroundColor:Colors.red.shade800));
}
void notifySuccess(BuildContext context,String msg){
  if(!context.mounted)return;
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(msg),backgroundColor:ClinicColors.teal));
}
Widget pageTitle(String label,{Widget? action})=>Padding(padding:const EdgeInsets.only(bottom:12),child:Row(children:[Expanded(child:Text(label,style:const TextStyle(fontSize:21,fontWeight:FontWeight.bold))),if(action!=null)action]));
Widget blank(String label)=>Center(child:Padding(padding:const EdgeInsets.all(20),child:Text(label,style:const TextStyle(color:Colors.blueGrey))));
Widget labelField(String text,TextEditingController controller,{int lines=1,TextInputType? type})=>Padding(padding:const EdgeInsets.only(bottom:12),child:TextField(controller:controller,maxLines:lines,keyboardType:type,decoration:InputDecoration(labelText:text)));
Future<void> openDialog(BuildContext context,String title,Widget content)=>showDialog<void>(context:context,builder:(c)=>AlertDialog(title:Text(title),content:ConstrainedBox(constraints:const BoxConstraints(maxWidth:520),child:SingleChildScrollView(child:content))));

class DashboardPage extends StatelessWidget {
  const DashboardPage({super.key,required this.store});final ClinicStore store;
  @override Widget build(BuildContext context){
    Widget stat(String name,String value,IconData icon,Color color)=>SizedBox(width:210,child:Card(child:Padding(padding:const EdgeInsets.all(18),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Icon(icon,color:color),const SizedBox(height:8),Text(name,style:const TextStyle(color:Colors.blueGrey)),Text(value,style:const TextStyle(fontSize:27,fontWeight:FontWeight.bold))]))));
    return ListView(children:[
      pageTitle('نظرة عامة على العيادة'),
      Wrap(spacing:12,runSpacing:12,children:[
        if(store.can('patients','view'))stat('المرضى',store.count('patients').toString(),Icons.people,ClinicColors.teal),
        if(store.can('appointments','view'))stat('المواعيد',store.count('appointments').toString(),Icons.calendar_month,Colors.blue),
        if(store.can('dental','view'))stat('النتائج السنية',store.count('dental_findings').toString(),Icons.medical_services,Colors.purple),
        if(store.can('billing','view')&&store.can('profits','view'))stat('إجمالي الفواتير',MoneyRules.format(store.billedTotal()),Icons.payments,Colors.orange),
      ]),
      const SizedBox(height:18),Card(child:Padding(padding:const EdgeInsets.all(22),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        const Text('حالة التشغيل',style:TextStyle(fontSize:18,fontWeight:FontWeight.bold)),const SizedBox(height:10),
        const ListTile(leading:Icon(Icons.lock,color:ClinicColors.teal),title:Text('تخزين محلي مشفر'),subtitle:Text('sqlite3mc / SQLCipher — مفتاح محفوظ في مخزن أسرار الجهاز')),
        const ListTile(leading:Icon(Icons.wifi_off,color:Colors.orange),title:Text('المزامنة عبر الشبكة غير جاهزة للاستخدام السريري'),subtitle:Text('لا توجد مزامنة فعلية ولا نقل سجل طبي إلى أجهزة أخرى في هذه النسخة')),
        ListTile(leading:const Icon(Icons.storage_outlined),title:const Text('عمليات محلية معلقة'),subtitle:Text('${store.count('outbox')} عملية بانتظار تطوير محرك المزامنة')),
      ]))),
    ]);
  }
}

class PatientsPage extends StatefulWidget {const PatientsPage({super.key,required this.store});final ClinicStore store;@override State<PatientsPage> createState()=>_PatientsPageState();}
class _PatientsPageState extends State<PatientsPage>{
  final search=TextEditingController();
  void add() {
    final name=TextEditingController(),phone=TextEditingController(),birth=TextEditingController(),allergies=TextEditingController(),history=TextEditingController();
    var sex='male';
    showDialog<void>(context:context,builder:(c)=>StatefulBuilder(builder:(c,change)=>AlertDialog(
      title:const Text('إضافة ملف مريض'),content:SizedBox(width:480,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
        labelField('الاسم الكامل',name),labelField('رقم الهاتف',phone,type:TextInputType.phone),
        DropdownButtonFormField<String>(initialValue:sex,decoration:const InputDecoration(labelText:'الجنس'),items:const [DropdownMenuItem(value:'male',child:Text('ذكر')),DropdownMenuItem(value:'female',child:Text('أنثى'))],onChanged:(v)=>change(()=>sex=v??'male')),
        const SizedBox(height:12),labelField('تاريخ الميلاد YYYY-MM-DD (اختياري)',birth),
        if(widget.store.can('encounters','create'))...[
          labelField('الحساسية (طبي — محمي)',allergies),labelField('التاريخ المرضي (طبي — محمي)',history,lines:3),
        ],
      ]))),actions:[TextButton(onPressed:()=>Navigator.pop(c),child:const Text('إلغاء')),FilledButton(onPressed:(){try{
        widget.store.addPatient(name:name.text,sex:sex,phone:phone.text,birth:birth.text,allergies:allergies.text,history:history.text);
        Navigator.pop(c);notifySuccess(context,'تم حفظ المريض');
      }catch(e){notifyError(context,e);}},child:const Text('حفظ'))],
    )));
  }
  void details(Patient p) {
    showDialog<void>(context:context,builder:(c)=>AlertDialog(title:Text('${p.name} — ${p.mrn}'),content:SizedBox(width:480,child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text('الهاتف: ${p.phone}'),Text('الجنس: ${p.sex=='male'?'ذكر':'أنثى'}'),Text('الميلاد: ${p.birth.isEmpty?'غير محدد':p.birth}'),
      if(widget.store.can('encounters','view'))...[
        const Divider(),Text('الحساسية: ${p.allergies.isEmpty?'غير مدخلة':p.allergies}'),Text('التاريخ المرضي: ${p.history.isEmpty?'غير مدخل':p.history}'),
      ],
    ])),actions:[TextButton(onPressed:()=>Navigator.pop(c),child:const Text('إغلاق'))]));
  }
  @override Widget build(BuildContext context){
    final patients=widget.store.patients.where((p)=>ArabicSearch.matches(search.text,[p.name,p.mrn,p.phone])).toList();
    return Column(children:[pageTitle('المرضى',action:widget.store.can('patients','create')?FilledButton.icon(onPressed:add,icon:const Icon(Icons.person_add_alt),label:const Text('مريض جديد')):null),
      Padding(padding:const EdgeInsets.only(bottom:10),child:TextField(controller:search,onChanged:(_)=>setState((){}),decoration:const InputDecoration(prefixIcon:Icon(Icons.search),hintText:'بحث بالاسم أو الهاتف أو رقم الملف — يدعم التطبيع العربي'))),
      Expanded(child:Card(child:patients.isEmpty?blank('لا توجد ملفات مرضى بعد'):ListView.separated(itemCount:patients.length,separatorBuilder:(_,__)=>const Divider(height:1),itemBuilder:(c,i){final p=patients[i];return ListTile(title:Text(p.name),subtitle:Text('${p.mrn}  ·  ${p.phone}'),leading:CircleAvatar(child:Text(p.name.substring(0,1))),trailing:const Icon(Icons.chevron_left),onTap:()=>details(p));}))),
    ]);
  }
}

class AppointmentsPage extends StatefulWidget {const AppointmentsPage({super.key,required this.store});final ClinicStore store;@override State<AppointmentsPage> createState()=>_AppointmentsPageState();}
class _AppointmentsPageState extends State<AppointmentsPage>{
  void add() async {
    final store=widget.store;
    final patients=store.patients;
    if(patients.isEmpty){notifyError(context,'أضف مريضاً أولاً');return;}
    final doctors=store.users.where((u)=>u['role']=='doctor'||u['role']=='owner').toList();
    var patient=patients.first.id,doctor=doctors.first['id'] as String,chair='كرسي 1';
    var date=DateTime.now().add(const Duration(hours:1));
    TimeOfDay time=TimeOfDay.fromDateTime(date);
    var duration=30;
    if(!mounted)return;
    showDialog<void>(context:context,builder:(c)=>StatefulBuilder(builder:(c,change)=>AlertDialog(title:const Text('موعد جديد'),content:SizedBox(width:480,child:Column(mainAxisSize:MainAxisSize.min,children:[
      DropdownButtonFormField<String>(initialValue:patient,isExpanded:true,decoration:const InputDecoration(labelText:'المريض'),items:patients.map((p)=>DropdownMenuItem(value:p.id,child:Text(p.name,overflow:TextOverflow.ellipsis))).toList(),onChanged:(v)=>change(()=>patient=v??patient)),const SizedBox(height:10),
      DropdownButtonFormField<String>(initialValue:doctor,decoration:const InputDecoration(labelText:'الطبيب'),items:doctors.map((d)=>DropdownMenuItem(value:d['id'] as String,child:Text(d['name'] as String))).toList(),onChanged:(v)=>change(()=>doctor=v??doctor)),const SizedBox(height:10),
      DropdownButtonFormField<String>(initialValue:chair,decoration:const InputDecoration(labelText:'الكرسي'),items:['كرسي 1','كرسي 2','كرسي 3'].map((v)=>DropdownMenuItem(value:v,child:Text(v))).toList(),onChanged:(v)=>change(()=>chair=v??chair)),const SizedBox(height:10),
      Row(children:[Expanded(child:OutlinedButton(onPressed:()async {final v=await showDatePicker(context:c,firstDate:DateTime(2020),lastDate:DateTime(2100),initialDate:date);if(v!=null)change(()=>date=v);},child:Text('${date.year}-${date.month}-${date.day}'))),const SizedBox(width:10),Expanded(child:OutlinedButton(onPressed:()async{final t=await showTimePicker(context:c,initialTime:time);if(t!=null)change(()=>time=t);},child:Text(time.format(c))))]),
      DropdownButtonFormField<int>(initialValue:duration,decoration:const InputDecoration(labelText:'المدة'),items:[15,30,45,60,90,120].map((x)=>DropdownMenuItem(value:x,child:Text('$x دقيقة'))).toList(),onChanged:(v)=>change(()=>duration=v??duration)),
    ])),actions:[TextButton(onPressed:()=>Navigator.pop(c),child:const Text('إلغاء')),FilledButton(onPressed:(){try{
      final start=DateTime(date.year,date.month,date.day,time.hour,time.minute);
      store.addAppointment(patient,doctor,chair,start,start.add(Duration(minutes:duration)));
      Navigator.pop(c);notifySuccess(context,'تم اعتماد الموعد محلياً');
    }catch(e){notifyError(context,e);}},child:const Text('حجز'))])));
  }
  @override Widget build(BuildContext context){final all=widget.store.appointments;return Column(children:[pageTitle('المواعيد والكراسي',action:widget.store.can('appointments','create')?FilledButton.icon(onPressed:add,icon:const Icon(Icons.add),label:const Text('حجز موعد')):null),Expanded(child:Card(child:all.isEmpty?blank('لا توجد مواعيد'):ListView.separated(itemCount:all.length,separatorBuilder:(_,__)=>const Divider(height:1),itemBuilder:(c,i){final a=all[i];return ListTile(leading:const Icon(Icons.event_available,color:ClinicColors.teal),title:Text(a.patientName),subtitle:Text('${a.start.year}-${a.start.month}-${a.start.day}  ${a.start.hour.toString().padLeft(2,'0')}:${a.start.minute.toString().padLeft(2,'0')}  ·  ${a.chair}'),trailing:DropdownButton<String>(value:a.status,underline:const SizedBox(),items:const [('scheduled','محجوز'),('arrived','وصل'),('in_progress','جارٍ'),('completed','مكتمل'),('cancelled','ملغي'),('no_show','لم يحضر')].map((e)=>DropdownMenuItem(value:e.$1,child:Text(e.$2))).toList(),onChanged:widget.store.can('appointments','edit')?(v){if(v!=null){try{widget.store.updateAppointment(a.id,v);}catch(e){notifyError(context,e);}}}:null));}))),]);}
}

const dentalConditions=<String,String>{
  'healthy':'سليم','caries':'تسوس','restoration_composite':'حشوة كومبوزيت',
  'restoration_amalgam':'حشوة أملغم','crown':'تاج / تلبيسة',
  'endodontic':'معالجة عصب','missing':'مفقود','implant':'زرعة سنية',
  'fracture':'كسر','extraction':'قلع مخطط','sealant':'سد الشقوق',
};
Color conditionColor(String? name)=>switch(name){
  'caries'=>const Color(0xFFEF4444),
  'restoration_composite'=>const Color(0xFF3B82F6),
  'restoration_amalgam'=>const Color(0xFF64748B),
  'crown'=>const Color(0xFFF59E0B),
  'endodontic'=>const Color(0xFF8B5CF6),
  'missing'=>const Color(0xFFE2E8F0),
  'implant'=>const Color(0xFF0D9488),
  'fracture'=>const Color(0xFFF97316),
  'extraction'=>const Color(0xFFBE123C),
  'sealant'=>const Color(0xFF10B981),
  _=>Colors.white,
};
class ToothSurfacePainter extends CustomPainter {
  ToothSurfacePainter({required this.code,required this.conditions,required this.selected});
  final int code;final Map<String,String> conditions;final String selected;
  @override void paint(Canvas canvas,Size size){
    final w=size.width,h=size.height;
    final rect=Rect.fromLTWH(w*.30,h*.30,w*.40,h*.40);
    final paths=<String,Path>{
      'B':Path()..moveTo(1,1)..lineTo(w-1,1)..lineTo(rect.right,rect.top)..lineTo(rect.left,rect.top)..close(),
      'L':Path()..moveTo(rect.left,rect.bottom)..lineTo(rect.right,rect.bottom)..lineTo(w-1,h-1)..lineTo(1,h-1)..close(),
      'M':Path()..moveTo(1,1)..lineTo(rect.left,rect.top)..lineTo(rect.left,rect.bottom)..lineTo(1,h-1)..close(),
      'D':Path()..moveTo(w-1,1)..lineTo(w-1,h-1)..lineTo(rect.right,rect.bottom)..lineTo(rect.right,rect.top)..close(),
      DentalRules.isAnterior(code)?'I':'O':Path()..addRect(rect),
    };
    for(final entry in paths.entries){
      canvas.drawPath(entry.value,Paint()..color=conditionColor(conditions[entry.key])..style=PaintingStyle.fill);
      canvas.drawPath(entry.value,Paint()..color=entry.key==selected?ClinicColors.teal:const Color(0xFF64748B)..strokeWidth=entry.key==selected?3:1..style=PaintingStyle.stroke);
    }
  }
  @override bool shouldRepaint(covariant ToothSurfacePainter old)=>old.selected!=selected||old.conditions.toString()!=conditions.toString()||old.code!=code;
}

class DentalPage extends StatefulWidget {const DentalPage({super.key,required this.store});final ClinicStore store;@override State<DentalPage> createState()=>_DentalPageState();}
class _DentalPageState extends State<DentalPage>{
  String? patientId;int selectedTooth=26;String selectedSurface='O';bool primary=false;
  final procedures=['حشوة كومبوزيت','حشوة أملغم','معالجة عصب','قلع سن','تركيب تاج','زرعة سنية','تنظيف أسنان','مراجعة علاج'];
  void finding(){
    final note=TextEditingController();var cond='caries';
    showDialog<void>(context:context,builder:(c)=>StatefulBuilder(builder:(c,change)=>AlertDialog(title:Text('تشخيص السن $selectedTooth — السطح $selectedSurface'),content:Column(mainAxisSize:MainAxisSize.min,children:[
      DropdownButtonFormField<String>(initialValue:cond,decoration:const InputDecoration(labelText:'الحالة'),items:dentalConditions.entries.map((x)=>DropdownMenuItem(value:x.key,child:Text(x.value))).toList(),onChanged:(v)=>change(()=>cond=v??cond)),const SizedBox(height:14),labelField('ملاحظات التشخيص',note,lines:3)
    ]),actions:[TextButton(onPressed:()=>Navigator.pop(c),child:const Text('إلغاء')),FilledButton(onPressed:(){try{
      widget.store.addFinding(patientId!,selectedTooth,selectedSurface,cond,note.text);
      Navigator.pop(c);notifySuccess(context,'تم تسجيل تشخيص مستقل');
    }catch(e){notifyError(context,e);}},child:const Text('تسجيل'))])));
  }
  void procedure(){
    final price=TextEditingController(text:'0.00');var name=procedures.first,status='planned';
    showDialog<void>(context:context,builder:(c)=>StatefulBuilder(builder:(c,change)=>AlertDialog(title:Text('خطة معالجة السن $selectedTooth'),content:Column(mainAxisSize:MainAxisSize.min,children:[
      DropdownButtonFormField<String>(initialValue:name,decoration:const InputDecoration(labelText:'الإجراء'),items:procedures.map((x)=>DropdownMenuItem(value:x,child:Text(x))).toList(),onChanged:(v)=>change(()=>name=v??name)),const SizedBox(height:12),
      DropdownButtonFormField<String>(initialValue:status,decoration:const InputDecoration(labelText:'الحالة'),items:const [('planned','مخطط'),('in_progress','جارٍ'),('completed','مكتمل'),('cancelled','ملغي')].map((e)=>DropdownMenuItem(value:e.$1,child:Text(e.$2))).toList(),onChanged:(v)=>change(()=>status=v??status)),const SizedBox(height:12),labelField('التكلفة المقدرة',price,type:const TextInputType.numberWithOptions(decimal:true)),
    ]),actions:[TextButton(onPressed:()=>Navigator.pop(c),child:const Text('إلغاء')),FilledButton(onPressed:(){try{
      widget.store.addProcedure(patientId!,selectedTooth,selectedSurface,name,status,MoneyRules.parseMinor(price.text));
      Navigator.pop(c);notifySuccess(context,'تم تسجيل الخطة');
    }catch(e){notifyError(context,e);}},child:const Text('حفظ'))])));
  }
  String surfaceAt(Offset local,double size,int tooth){
    final x=local.dx/size,y=local.dy/size;
    if(x>.3&&x<.7&&y>.3&&y<.7)return DentalRules.isAnterior(tooth)?'I':'O';
    if(y<x&&y<1-x)return 'B';
    if(y> x && y>1-x)return 'L';
    if(x<.5)return 'M';return 'D';
  }
  Widget tooth(int code,Map<int,Map<String,String>> states){
    final active=code==selectedTooth;
    return InkWell(onTapDown:(e)=>setState((){selectedTooth=code;selectedSurface=surfaceAt(e.localPosition,46,code);}),child:Container(margin:const EdgeInsets.all(2),width:52,decoration:BoxDecoration(border:Border.all(color:active?ClinicColors.teal:Colors.transparent,width:2),borderRadius:BorderRadius.circular(7),color:active?const Color(0xFFE7F5F3):Colors.white),padding:const EdgeInsets.all(3),child:Column(children:[SizedBox(width:46,height:46,child:CustomPaint(painter:ToothSurfacePainter(code:code,conditions:states[code]??{},selected:active?selectedSurface:''))),Text('$code',style:const TextStyle(fontSize:11))])));
  }
  @override Widget build(BuildContext context){
    final store=widget.store,patients=store.patients;
    if(patients.isEmpty)return blank('أضف مريضاً أولاً لتفعيل مخطط الأسنان');
    patientId ??= patients.first.id;
    if(!patients.any((p)=>p.id==patientId))patientId=patients.first.id;
    final findings=store.findings(patientId!);
    final treatment=store.procedures(patientId!);
    final conditions=<int,Map<String,String>>{};
    for(final f in findings.reversed){(conditions[f['tooth'] as int]??={})[f['surface'] as String]=f['condition'] as String;}
    final rows=primary?DentalRules.primary:DentalRules.permanent;
    final half=rows.length~/2;
    Widget rowOfTeeth(List<int> codes)=>SingleChildScrollView(scrollDirection:Axis.horizontal,child:Row(mainAxisAlignment:MainAxisAlignment.center,children:codes.map((t)=>tooth(t,conditions)).toList()));
    return Column(children:[pageTitle('المخطط السريري التفاعلي'),Row(children:[Expanded(child:DropdownButtonFormField<String>(initialValue:patientId,isExpanded:true,decoration:const InputDecoration(labelText:'المريض الحالي'),items:patients.map((p)=>DropdownMenuItem(value:p.id,child:Text(p.name,overflow:TextOverflow.ellipsis))).toList(),onChanged:(v)=>setState((){patientId=v;selectedTooth=primary?55:26;selectedSurface='O';}))),const SizedBox(width:10),SegmentedButton<bool>(segments:const [ButtonSegment(value:false,label:Text('دائمة')),ButtonSegment(value:true,label:Text('لبنية'))],selected:{primary},onSelectionChanged:(s)=>setState((){primary=s.first;selectedTooth=primary?55:26;selectedSurface='O';}))]),
    const SizedBox(height:12),Expanded(child:ListView(children:[
      Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(children:[
        const Text('الفك العلوي',style:TextStyle(fontWeight:FontWeight.bold)),rowOfTeeth(rows.sublist(0,half)),const Divider(),rowOfTeeth(rows.sublist(half)),const Text('الفك السفلي',style:TextStyle(fontWeight:FontWeight.bold)),
      ]))),
      Card(child:Padding(padding:const EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text(DentalRules.description(selectedTooth),style:const TextStyle(fontWeight:FontWeight.bold,fontSize:17)),const SizedBox(height:9),
        Wrap(spacing:7,runSpacing:6,children:DentalRules.surfaces(selectedTooth).map((s)=>ChoiceChip(label:Text(s),selected:s==selectedSurface,onSelected:(_)=>setState(()=>selectedSurface=s))).toList()),const SizedBox(height:12),
        if(store.can('dental','edit'))Wrap(spacing:8,runSpacing:7,children:[FilledButton.icon(onPressed:finding,icon:const Icon(Icons.add),label:const Text('تسجيل حالة')),OutlinedButton.icon(onPressed:procedure,icon:const Icon(Icons.medical_services_outlined),label:const Text('خطة علاج'))]),
        const Divider(),const Text('التشخيصات الأخيرة',style:TextStyle(fontWeight:FontWeight.bold)),
        ...findings.where((f)=>f['tooth']==selectedTooth).take(5).map((f)=>ListTile(dense:true,leading:CircleAvatar(radius:8,backgroundColor:conditionColor(f['condition'] as String)),title:Text('${dentalConditions[f['condition']]} — ${f['surface']}'),subtitle:Text('${f['notes']} · ${f['created_at']}'))),
        const Divider(),const Text('خطط العلاج',style:TextStyle(fontWeight:FontWeight.bold)),
        ...treatment.where((f)=>f['tooth']==selectedTooth).take(5).map((f)=>ListTile(dense:true,title:Text(f['procedure_name'] as String),subtitle:Text('${f['status']} · ${MoneyRules.format(f['price_minor'] as int)}'))),
      ]))),
      const Padding(padding:EdgeInsets.all(8),child:Text('رسم أسطح توضيحي: لا يعتبر بديلاً عن الرسم التشريحي النهائي قبل الاستخدام السريري.',style:TextStyle(color:Colors.deepOrange,fontSize:12))),
    ]))]);
  }
}

class EncountersPage extends StatefulWidget {const EncountersPage({super.key,required this.store});final ClinicStore store;@override State<EncountersPage> createState()=>_EncountersPageState();}
class _EncountersPageState extends State<EncountersPage>{
  void add(){
    final patients=widget.store.patients;
    if(patients.isEmpty){notifyError(context,'أضف مريضاً أولاً');return;}
    var patient=patients.first.id;final complaint=TextEditingController(),notes=TextEditingController(),diagnosis=TextEditingController();
    showDialog<void>(context:context,builder:(c)=>StatefulBuilder(builder:(c,change)=>AlertDialog(title:const Text('زيارة طبية جديدة'),content:SizedBox(width:480,child:Column(mainAxisSize:MainAxisSize.min,children:[
      DropdownButtonFormField<String>(initialValue:patient,isExpanded:true,decoration:const InputDecoration(labelText:'المريض'),items:patients.map((p)=>DropdownMenuItem(value:p.id,child:Text(p.name))).toList(),onChanged:(v)=>change(()=>patient=v??patient)),
      const SizedBox(height:12),labelField('سبب المراجعة',complaint),labelField('ملاحظات الفحص',notes,lines:3),labelField('التشخيص — بموافقة الطبيب',diagnosis,lines:2),
    ])),actions:[TextButton(onPressed:()=>Navigator.pop(c),child:const Text('إلغاء')),FilledButton(onPressed:(){try{
      widget.store.addEncounter(patient,complaint.text,notes.text,diagnosis.text);Navigator.pop(c);notifySuccess(context,'حفظت الزيارة كمسودة');
    }catch(e){notifyError(context,e);}},child:const Text('حفظ مسودة'))])));
  }
  void amend(Map<String,Object?> encounter){
    final reason=TextEditingController(),notes=TextEditingController(text:encounter['notes'] as String);
    showDialog<void>(context:context,builder:(c)=>AlertDialog(title:const Text('إضافة تصحيح موثق للزيارة'),content:Column(mainAxisSize:MainAxisSize.min,children:[labelField('سبب التصحيح',reason),labelField('نص ملاحظات التصحيح',notes,lines:4)]),actions:[TextButton(onPressed:()=>Navigator.pop(c),child:const Text('إلغاء')),FilledButton(onPressed:(){try{widget.store.amendEncounter(encounter['id'] as String,reason.text,notes.text);Navigator.pop(c);notifySuccess(context,'حفظ التصحيح دون حذف الأصل');}catch(e){notifyError(context,e);}},child:const Text('حفظ التصحيح'))]));
  }
  @override Widget build(BuildContext context){final all=widget.store.encounters;return Column(children:[pageTitle('الزيارات الطبية',action:widget.store.can('encounters','create')?FilledButton.icon(onPressed:add,icon:const Icon(Icons.note_add),label:const Text('زيارة جديدة')):null),Expanded(child:Card(child:all.isEmpty?blank('لا توجد زيارات بعد'):ListView.separated(itemCount:all.length,separatorBuilder:(_,__)=>const Divider(height:1),itemBuilder:(c,i){final e=all[i];final signed=e['is_signed']==1;return ExpansionTile(leading:Icon(signed?Icons.verified_user:Icons.edit_note,color:signed?ClinicColors.teal:Colors.orange),title:Text(e['patient_name'] as String),subtitle:Text('${e['complaint']} · ${e['visit_at']}'),children:[Padding(padding:const EdgeInsets.all(15),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text('التشخيص: ${e['diagnosis']}'),Text('الملاحظات الأصلية: ${e['notes']}'),const SizedBox(height:9),Wrap(spacing:8,children:[if(!signed&&widget.store.can('encounters','sign'))FilledButton(onPressed:(){try{widget.store.signEncounter(e['id'] as String);}catch(x){notifyError(context,x);}},child:const Text('اعتماد الزيارة')),if(signed&&widget.store.can('encounters','sign'))OutlinedButton(onPressed:()=>amend(e),child:const Text('إضافة تصحيح موثق'))])]))]);}))),]);}
}

class BillingPage extends StatefulWidget {const BillingPage({super.key,required this.store});final ClinicStore store;@override State<BillingPage> createState()=>_BillingPageState();}
class _BillingPageState extends State<BillingPage>{
  void newInvoice(){
    final ps=widget.store.patients;if(ps.isEmpty){notifyError(context,'أضف مريضاً أولاً');return;}
    var patient=ps.first.id;final desc=TextEditingController(),price=TextEditingController(text:'0.00'),quantity=TextEditingController(text:'1'),discount=TextEditingController(text:'0.00');
    showDialog<void>(context:context,builder:(c)=>StatefulBuilder(builder:(c,change)=>AlertDialog(title:const Text('فاتورة جديدة'),content:Column(mainAxisSize:MainAxisSize.min,children:[
      DropdownButtonFormField<String>(initialValue:patient,isExpanded:true,decoration:const InputDecoration(labelText:'المريض'),items:ps.map((p)=>DropdownMenuItem(value:p.id,child:Text(p.name))).toList(),onChanged:(v)=>change(()=>patient=v??patient)),const SizedBox(height:10),
      labelField('بيان الإجراء',desc),labelField('سعر الوحدة',price,type:const TextInputType.numberWithOptions(decimal:true)),labelField('الكمية',quantity,type:TextInputType.number),labelField('الحسم',discount,type:const TextInputType.numberWithOptions(decimal:true)),
    ]),actions:[TextButton(onPressed:()=>Navigator.pop(c),child:const Text('إلغاء')),FilledButton(onPressed:(){try{if(desc.text.trim().isEmpty)throw ArgumentError('بيان الفاتورة مطلوب');widget.store.createInvoice(patient,desc.text,MoneyRules.parseMinor(price.text),int.parse(quantity.text),MoneyRules.parseMinor(discount.text));Navigator.pop(c);notifySuccess(context,'حفظت الفاتورة');}catch(e){notifyError(context,e);}},child:const Text('حفظ'))])));
  }
  void payment(Map<String,Object?> inv){
    final remaining=(inv['total_minor'] as int)-(inv['paid_minor'] as int);
    final amount=TextEditingController(text:MoneyRules.format(remaining).replaceAll(',',''));
    var method='cash';
    showDialog<void>(context:context,builder:(c)=>StatefulBuilder(builder:(c,change)=>AlertDialog(title:Text('تحصيل فاتورة ${inv['no']}'),content:Column(mainAxisSize:MainAxisSize.min,children:[Text('المتبقي: ${MoneyRules.format(remaining)}'),const SizedBox(height:12),labelField('المبلغ المقبوض',amount,type:const TextInputType.numberWithOptions(decimal:true)),DropdownButtonFormField<String>(initialValue:method,decoration:const InputDecoration(labelText:'طريقة الدفع'),items:const [('cash','نقدي'),('card','بطاقة'),('bank','تحويل بنكي')].map((x)=>DropdownMenuItem(value:x.$1,child:Text(x.$2))).toList(),onChanged:(v)=>change(()=>method=v??method))]),actions:[TextButton(onPressed:()=>Navigator.pop(c),child:const Text('إلغاء')),FilledButton(onPressed:(){try{widget.store.collectPayment(inv['id'] as String,MoneyRules.parseMinor(amount.text),method);Navigator.pop(c);notifySuccess(context,'تم تسجيل سند القبض');}catch(e){notifyError(context,e);}},child:const Text('قبض'))])));
  }
  @override Widget build(BuildContext context){final all=widget.store.invoices;final profit=widget.store.can('profits','view');return Column(children:[pageTitle('الفواتير والتحصيل',action:widget.store.can('billing','create')?FilledButton.icon(onPressed:newInvoice,icon:const Icon(Icons.add),label:const Text('فاتورة جديدة')):null),if(profit)Card(child:Padding(padding:const EdgeInsets.all(14),child:Row(mainAxisAlignment:MainAxisAlignment.spaceAround,children:[Text('الفواتير: ${MoneyRules.format(widget.store.billedTotal())}'),Text('التحصيل: ${MoneyRules.format(widget.store.collectedTotal())}')]))),Expanded(child:Card(child:all.isEmpty?blank('لا توجد فواتير'):ListView.separated(itemCount:all.length,separatorBuilder:(_,__)=>const Divider(height:1),itemBuilder:(c,i){final a=all[i];final remaining=(a['total_minor'] as int)-(a['paid_minor'] as int);return ListTile(title:Text('${a['no']} — ${a['patient_name']}'),subtitle:Text('الإجمالي ${MoneyRules.format(a['total_minor'] as int)} · المتبقي ${MoneyRules.format(remaining)}'),trailing:remaining>0&&widget.store.can('billing','create')?OutlinedButton(onPressed:()=>payment(a),child:const Text('قبض')):const Icon(Icons.check_circle,color:ClinicColors.teal));}))),]);}
}

class PermissionsPage extends StatefulWidget {const PermissionsPage({super.key,required this.store});final ClinicStore store;@override State<PermissionsPage> createState()=>_PermissionsPageState();}
class _PermissionsPageState extends State<PermissionsPage>{
  String? selectedUserId;
  void addUser(){
    final name=TextEditingController(),pass=TextEditingController();var role='receptionist',busy=false;
    showDialog<void>(context:context,builder:(c)=>StatefulBuilder(builder:(c,change)=>AlertDialog(title:const Text('إضافة مستخدم مع حساب منفصل'),content:Column(mainAxisSize:MainAxisSize.min,children:[labelField('الاسم',name),const SizedBox(height:5),DropdownButtonFormField<String>(initialValue:role,decoration:const InputDecoration(labelText:'الدور'),items:const [('doctor','طبيب'),('receptionist','سكرتيرة'),('accountant','محاسب'),('manager','مدير')].map((e)=>DropdownMenuItem(value:e.$1,child:Text(e.$2))).toList(),onChanged:(v)=>change(()=>role=v??role)),const SizedBox(height:10),TextField(controller:pass,obscureText:true,decoration:const InputDecoration(labelText:'كلمة مرور الموظف (12 حرفاً على الأقل)'))]),actions:[TextButton(onPressed:()=>Navigator.pop(c),child:const Text('إلغاء')),FilledButton(onPressed:busy?null:()async{try{
      if(name.text.trim().length<3||pass.text.length<12)throw ArgumentError('اسم أو كلمة مرور غير صالحين');
      change(()=>busy=true);
      final salt=PasswordService.randomSalt();final hash=await PasswordService.derive(pass.text,salt);
      widget.store.createUser(name.text.trim(),role,hash,salt);
      if(c.mounted)Navigator.pop(c);
      notifySuccess(context,'تمت إضافة الحساب محلياً');
    }catch(e){notifyError(context,e);}finally{if(c.mounted)change(()=>busy=false);}},child:const Text('حفظ'))])));
  }
  @override Widget build(BuildContext context){final users=widget.store.users.where((u)=>u['role']!='owner').toList();
    selectedUserId ??=users.isNotEmpty?users.first['id'] as String:null;
    if(selectedUserId!=null&&!users.any((e)=>e['id']==selectedUserId))selectedUserId=users.isEmpty?null:users.first['id'] as String;
    return Column(children:[pageTitle('المستخدمون والصلاحيات',action:FilledButton.icon(onPressed:addUser,icon:const Icon(Icons.person_add),label:const Text('إضافة موظف'))),const Padding(padding:EdgeInsets.all(7),child:Text('الصلاحيات في هذه النسخة مطبقة محلياً. ربط الجهاز ومزامنة تغيير السياسة عبر الشبكة ما زالا غير متاحين.',style:TextStyle(color:Colors.deepOrange))),if(users.isEmpty)Expanded(child:blank('أضف سكرتيرة أو محاسباً لتخصيص الصلاحيات')) else ...[
      DropdownButtonFormField<String>(key:ValueKey(selectedUserId),initialValue:selectedUserId,decoration:const InputDecoration(labelText:'تعديل صلاحيات الموظف'),items:users.map((u)=>DropdownMenuItem(value:u['id'] as String,child:Text('${u['name']} — ${u['role']}'))).toList(),onChanged:(v)=>setState(()=>selectedUserId=v)),
      const SizedBox(height:10),Expanded(child:Card(child:ListView(children:resources.entries.expand((r)=>['view','create','edit','sign'].map((action){
        final user=users.firstWhere((e)=>e['id']==selectedUserId);
        final allowed=widget.store.can(r.key,action,userId:selectedUserId);
        return SwitchListTile(dense:true,value:allowed,title:Text('${r.value} · ${switch(action){'view'=>'عرض','create'=>'إضافة','edit'=>'تعديل',_=>'اعتماد'}}'),onChanged:(v){try{widget.store.overridePermission(user['id'] as String,r.key,action,v);setState((){});}catch(e){notifyError(context,e);}});
      })).toList()))),
    ]]);
  }
}

class LicensingPage extends StatelessWidget {const LicensingPage({super.key});@override Widget build(BuildContext context)=>ListView(children:[pageTitle('التراخيص والأجهزة'),Card(child:Padding(padding:const EdgeInsets.all(26),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[const Icon(Icons.warning_amber,color:Colors.deepOrange,size:42),const SizedBox(height:12),const Text('الترخيص التجاري غير مفعل بعد',style:TextStyle(fontSize:19,fontWeight:FontWeight.bold)),const SizedBox(height:8),const Text('هذا مشروع تحويل حقيقي إلى Flutter/Dart، لكن لا يحتوي حالياً على إصدار والتحقق من شهادات Ed25519 أو ربط الجهاز بمفتاح عتادي. لذلك لم نضع ترخيصاً وهمياً يظهر على أنه صالح.'),const SizedBox(height:16),const Text('متطلبات المرحلة التالية: مفاتيح أجهزة، برنامج إصدار تراخيص منفصل، توقيعات Ed25519، نقل الترخيص، إدارة حدود المقاعد، وسياسات إبطال الأجهزة.')])))]);}

class BackupPage extends StatefulWidget {const BackupPage({super.key,required this.store});final ClinicStore store;@override State<BackupPage> createState()=>_BackupPageState();}
class _BackupPageState extends State<BackupPage>{
  bool busy=false;String? message;
  Future<void> create() async {
    final pass=TextEditingController();
    final answer=await showDialog<String>(context:context,builder:(c)=>AlertDialog(title:const Text('تشفير النسخة الاحتياطية'),content:Column(mainAxisSize:MainAxisSize.min,children:[const Text('استخدم عبارة استرداد قوية لا تقل عن 12 حرفاً واحفظها خارج الجهاز. إذا فقدتها لن نستطيع فك النسخة.'),const SizedBox(height:12),TextField(controller:pass,obscureText:true,decoration:const InputDecoration(labelText:'عبارة استرداد النسخة'))]),actions:[TextButton(onPressed:()=>Navigator.pop(c),child:const Text('إلغاء')),FilledButton(onPressed:()=>Navigator.pop(c,pass.text),child:const Text('إنشاء نسخة مشفرة'))]));
    if(answer==null)return;
    if(answer.length<12){notifyError(context,'عبارة الاسترداد قصيرة جداً');return;}
    setState(()=>busy=true);
    try{final path=await BackupService(widget.store).createEncryptedSnapshot(answer);setState(()=>message=path);if(mounted)notifySuccess(context,'تم حفظ نسخة محلية مشفرة');}
    catch(e){notifyError(context,e);}finally{if(mounted)setState(()=>busy=false);}
  }
  @override Widget build(BuildContext context)=>ListView(children:[pageTitle('النسخ الاحتياطي والاستعادة'),Card(child:Padding(padding:const EdgeInsets.all(24),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    const Text('CLINIT Secure Backup (تجريبي)',style:TextStyle(fontWeight:FontWeight.bold,fontSize:18)),const SizedBox(height:10),
    const Text('تُلتقط نسخة SQLite متسقة ثم تُضم معها مادة المفتاح داخل حزمة مضغوطة ومشفرة AES-GCM. لا تضع عبارة الاسترداد في الملف أو ترسلها عبر وسائل غير آمنة.'),
    const SizedBox(height:14),FilledButton.icon(onPressed:busy?null:create,icon:const Icon(Icons.enhanced_encryption),label:Text(busy?'العمل جارٍ...':'إنشاء نسخة محلية مشفرة')),
    if(message!=null)Padding(padding:const EdgeInsets.only(top:12),child:SelectableText('مكان الحفظ: $message')),
    const SizedBox(height:18),const Text('غير منفذ بعد: الاستعادة الكاملة، OAuth Google Drive، الرفع التزايدي، النسخ المجدولة والاختبار الآلي للاستعادة.',style:TextStyle(color:Colors.deepOrange)),
  ]))) ]);
}
