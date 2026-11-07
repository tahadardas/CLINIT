import 'package:flutter/material.dart';
import 'storage/clinic_store.dart';
import 'services/auth_service.dart';
import 'screens/home_shell.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const StartupApp());
}

class ClinicColors {
  static const petrol=Color(0xFF164E63);
  static const teal=Color(0xFF0F766E);
  static const canvas=Color(0xFFF5F8FA);
  static const ink=Color(0xFF1E293B);
}
class StartupApp extends StatefulWidget {
  const StartupApp({super.key});
  @override State<StartupApp> createState()=>_StartupAppState();
}
class _StartupAppState extends State<StartupApp> {
  ClinicStore? store;
  String? error;
  @override void initState(){super.initState();_boot();}
  Future<void> _boot() async {
    try {final s=await ClinicStore.open();if(mounted)setState(()=>store=s);}
    catch(e){if(mounted)setState(()=>error='$e');}
  }
  @override Widget build(BuildContext context){
    return MaterialApp(
      debugShowCheckedModeBanner:false,
      title:'CLINIT | إدارة العيادات',
      theme:ThemeData(
        useMaterial3:true,
        colorScheme:ColorScheme.fromSeed(seedColor:ClinicColors.teal,primary:ClinicColors.teal,surface:Colors.white),
        scaffoldBackgroundColor:ClinicColors.canvas,
        inputDecorationTheme:InputDecorationTheme(
          filled:true,fillColor:Colors.white,contentPadding:const EdgeInsets.symmetric(horizontal:14,vertical:14),
          border:OutlineInputBorder(borderRadius:BorderRadius.circular(10),borderSide:const BorderSide(color:Color(0xFFDCE5E9))),
          enabledBorder:OutlineInputBorder(borderRadius:BorderRadius.circular(10),borderSide:const BorderSide(color:Color(0xFFDCE5E9))),
        ),
        cardTheme:CardThemeData(color:Colors.white,elevation:0,shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(14),side:const BorderSide(color:Color(0xFFE1E9EC)))),
      ),
      builder:(context,child)=>Directionality(textDirection:TextDirection.rtl,child:child??const SizedBox()),
      home:error!=null?Scaffold(body:Center(child:Padding(padding:const EdgeInsets.all(24),child:Column(mainAxisSize:MainAxisSize.min,children:[const Icon(Icons.security,color:Colors.red,size:40),const SizedBox(height:12),const Text('تعذر فتح قاعدة البيانات المشفرة'),SelectableText(error!,textAlign:TextAlign.center)])))):store==null?const Scaffold(body:Center(child:CircularProgressIndicator())):
        store!.configured?LoginPage(store:store!):SetupPage(store:store!),
    );
  }
}

class SetupPage extends StatefulWidget {
  const SetupPage({super.key,required this.store});
  final ClinicStore store;
  @override State<SetupPage> createState()=>_SetupPageState();
}
class _SetupPageState extends State<SetupPage> {
  final clinic=TextEditingController(),owner=TextEditingController(),pass=TextEditingController(),confirm=TextEditingController();
  bool busy=false;
  String? error;
  Future<void> save() async {
    if(clinic.text.trim().length<3 || owner.text.trim().length<3 || pass.text.length<12 || pass.text!=confirm.text){
      setState(()=>error='أدخل اسم العيادة والطبيب، وكلمة مرور لا تقل عن 12 حرفاً مع تأكيدها');return;
    }
    setState(()=>busy=true);
    try {
      final salt=PasswordService.randomSalt();
      final hash=await PasswordService.derive(pass.text,salt);
      widget.store.configure(clinic.text.trim(),owner.text.trim(),hash,salt);
      widget.store.loginAs('owner');
      if(mounted)Navigator.of(context).pushReplacement(MaterialPageRoute(builder:(_)=>HomeShell(store:widget.store)));
    }catch(e){if(mounted)setState(()=>error='$e');}
    finally{if(mounted)setState(()=>busy=false);}
  }
  @override Widget build(BuildContext context)=>Scaffold(body:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:560),child:SingleChildScrollView(padding:const EdgeInsets.all(20),child:Card(child:Padding(padding:const EdgeInsets.all(28),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    const Icon(Icons.local_hospital,color:ClinicColors.teal,size:48),const SizedBox(height:12),const Text('إعداد CLINIT لأول مرة',style:TextStyle(fontSize:23,fontWeight:FontWeight.bold)),
    const Text('نسخة Flutter محلية مشفرة — لا تستخدم بيانات مرضى حقيقية حتى اكتمال اختبارات الأمان والمزامنة'),const SizedBox(height:20),
    TextField(controller:clinic,decoration:const InputDecoration(labelText:'اسم العيادة')),const SizedBox(height:12),
    TextField(controller:owner,decoration:const InputDecoration(labelText:'اسم الطبيب المالك')),const SizedBox(height:12),
    TextField(controller:pass,obscureText:true,decoration:const InputDecoration(labelText:'كلمة مرور المالك (12 حرفاً على الأقل)')),const SizedBox(height:12),
    TextField(controller:confirm,obscureText:true,decoration:const InputDecoration(labelText:'تأكيد كلمة المرور')),const SizedBox(height:12),
    if(error!=null)Text(error!,style:const TextStyle(color:Colors.red)),
    const SizedBox(height:14),FilledButton(onPressed:busy?null:save,child:Text(busy?'جارٍ الإعداد...':'إنشاء العيادة المشفرة')),
  ])))))));
}

class LoginPage extends StatefulWidget {
  const LoginPage({super.key,required this.store});
  final ClinicStore store;
  @override State<LoginPage> createState()=>_LoginPageState();
}
class _LoginPageState extends State<LoginPage> {
  String? userId;
  final password=TextEditingController();
  String? error;
  bool busy=false;
  Future<void> login() async {
    if(userId==null)return;
    setState(()=>busy=true);
    try{
      final u=widget.store.users.firstWhere((e)=>e['id']==userId);
      final hash=await PasswordService.derive(password.text,u['pass_salt'] as String);
      if(!PasswordService.same(hash,u['pass_hash'] as String))throw StateError('كلمة المرور غير صحيحة');
      widget.store.loginAs(userId!);
      if(mounted)Navigator.of(context).pushReplacement(MaterialPageRoute(builder:(_)=>HomeShell(store:widget.store)));
    }catch(e){if(mounted)setState(()=>error='$e');}
    finally{if(mounted)setState(()=>busy=false);}
  }
  @override void initState(){super.initState();userId=widget.store.users.first['id'] as String;}
  @override Widget build(BuildContext context)=>Scaffold(body:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:470),child:Card(child:Padding(padding:const EdgeInsets.all(28),child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    const Icon(Icons.health_and_safety,color:ClinicColors.teal,size:45),const SizedBox(height:10),Text(widget.store.clinicName,textAlign:TextAlign.center,style:const TextStyle(fontSize:22,fontWeight:FontWeight.bold)),
    const SizedBox(height:22),DropdownButtonFormField<String>(initialValue:userId,decoration:const InputDecoration(labelText:'المستخدم'),items:widget.store.users.where((e)=>e['active']==1).map((u)=>DropdownMenuItem(value:u['id'] as String,child:Text(u['name'] as String))).toList(),onChanged:(v)=>setState(()=>userId=v)),
    const SizedBox(height:14),TextField(controller:password,obscureText:true,onSubmitted:(_)=>login(),decoration:const InputDecoration(labelText:'كلمة المرور')),
    if(error!=null)Padding(padding:const EdgeInsets.only(top:10),child:Text(error!,style:const TextStyle(color:Colors.red))),
    const SizedBox(height:18),FilledButton(onPressed:busy?null:login,child:Text(busy?'جارٍ التحقق...':'دخول')),
    const SizedBox(height:8),const Text('إصدار تجريبي هندسي — لم يكتمل اعتماد LAN والتراخيص',textAlign:TextAlign.center,style:TextStyle(color:Colors.deepOrange,fontSize:12))
  ]))))));
}
