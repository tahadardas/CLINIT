import 'package:flutter/material.dart';
import '../storage/clinic_store.dart';
import '../main.dart';
import 'clinic_pages.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key,required this.store});
  final ClinicStore store;
  @override State<HomeShell> createState()=>_HomeShellState();
}
class _HomeShellState extends State<HomeShell> {
  int selected=0;
  final menu=<({String key,String label,IconData icon})>[
    (key:'dashboard',label:'لوحة المعلومات',icon:Icons.dashboard_outlined),
    (key:'patients',label:'المرضى',icon:Icons.people_outline),
    (key:'appointments',label:'المواعيد',icon:Icons.event_note_outlined),
    (key:'dental',label:'مخطط الأسنان',icon:Icons.health_and_safety_outlined),
    (key:'encounters',label:'الزيارات الطبية',icon:Icons.medical_information_outlined),
    (key:'billing',label:'الفواتير والتحصيل',icon:Icons.receipt_long_outlined),
    (key:'users',label:'المستخدمون والصلاحيات',icon:Icons.admin_panel_settings_outlined),
    (key:'licensing',label:'التراخيص والأجهزة',icon:Icons.vpn_key_outlined),
    (key:'backup',label:'النسخ والاستعادة',icon:Icons.backup_outlined),
  ];
  @override void initState(){super.initState();widget.store.addListener(_refresh);}
  @override void dispose(){widget.store.removeListener(_refresh);super.dispose();}
  void _refresh(){if(mounted)setState((){});}
  @override Widget build(BuildContext context){
    final s=widget.store;
    final visible=menu.where((m)=>s.can(m.key,'view')||(m.key=='dashboard'&&s.can('dashboard','view'))).toList();
    if(visible.isEmpty)return const Scaffold(body:Center(child:Text('لا توجد شاشات مرخصة لهذا المستخدم')));
    final index=selected.clamp(0,visible.length-1).toInt();
    final page=visible[index];
    final width=MediaQuery.sizeOf(context).width;
    final wide=width>=850;
    final nav=ListView(children:[
      const SizedBox(height:18),const Icon(Icons.local_hospital,color:Colors.white,size:35),
      Padding(padding:const EdgeInsets.symmetric(horizontal:16,vertical:12),child:Text(s.clinicName,textAlign:TextAlign.center,style:const TextStyle(color:Colors.white,fontWeight:FontWeight.bold,fontSize:17))),
      const Divider(color:Colors.white24),
      ...visible.asMap().entries.map((e)=>ListTile(
        leading:Icon(e.value.icon,color:e.key==index?const Color(0xFF8CE5D8):Colors.white70),
        title:Text(e.value.label,style:TextStyle(color:e.key==index?const Color(0xFF8CE5D8):Colors.white,fontWeight:e.key==index?FontWeight.bold:FontWeight.normal,fontSize:14)),
        selected:e.key==index,selectedTileColor:Colors.white12,
        onTap:(){setState(()=>selected=e.key);if(!wide)Navigator.pop(context);},
      )),
      const Divider(color:Colors.white24),
      ListTile(leading:const Icon(Icons.logout,color:Colors.white70),title:const Text('تسجيل الخروج',style:TextStyle(color:Colors.white)),onTap:(){s.logout();Navigator.of(context).pushAndRemoveUntil(MaterialPageRoute(builder:(_)=>LoginPage(store:s)),(r)=>false);}),
    ]);
    return Scaffold(
      drawer:wide?null:Drawer(backgroundColor:ClinicColors.petrol,child:nav),
      appBar:AppBar(
        backgroundColor:Colors.white,surfaceTintColor:Colors.white,
        title:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(page.label,style:const TextStyle(fontSize:19,fontWeight:FontWeight.w700)),Text(s.users.firstWhere((e)=>e['id']==s.currentUserId)['name'] as String,style:const TextStyle(fontSize:11,color:Colors.blueGrey))]),
        actions:[
          const Tooltip(message:'المزامنة غير مفعلة بعد — لا تُدخل بيانات مرضى حقيقية',child:Padding(padding:EdgeInsets.symmetric(horizontal:8),child:Icon(Icons.wifi_off,color:Colors.orange))),
          const SizedBox(width:12),
        ],
      ),
      body:Row(children:[
        if(wide)SizedBox(width:225,child:ColoredBox(color:ClinicColors.petrol,child:nav)),
        Expanded(child:Container(color:ClinicColors.canvas,child:Column(children:[
          MaterialBanner(backgroundColor:const Color(0xFFFFF3E0),content:const Text('نسخة Flutter للتطوير والتحويل. المزامنة والترخيص السحابي غير جاهزين — الاستخدام التجريبي فقط.',style:TextStyle(fontSize:12)),actions:[TextButton(onPressed:(){},child:const Text('CLINIT 0.1'))]),
          Expanded(child:Padding(padding:EdgeInsets.all(wide?20:8),child:KeyedSubtree(key:ValueKey(page.key),child:switch(page.key){
            'dashboard'=>DashboardPage(store:s),
            'patients'=>PatientsPage(store:s),
            'appointments'=>AppointmentsPage(store:s),
            'dental'=>DentalPage(store:s),
            'encounters'=>EncountersPage(store:s),
            'billing'=>BillingPage(store:s),
            'users'=>PermissionsPage(store:s),
            'licensing'=>const LicensingPage(),
            'backup'=>BackupPage(store:s),
            _=>const Center(child:Text('الشاشة قيد التطوير')),
          }))),
        ]))),
      ]),
    );
  }
}
