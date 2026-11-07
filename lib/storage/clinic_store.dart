import 'dart:io';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:uuid/uuid.dart';
import '../domain/rules.dart';

/// Local encrypted store. Never reads/writes the SQLite database across a network share.
/// For production deployment verify sqlite3mc and restore on physical Android/Windows devices.
class ClinicStore extends ChangeNotifier {
  ClinicStore._(this.db,this.dbPath,this.dbKey);
  Database db;
  final String dbPath;
  final String dbKey;
  static const secure = FlutterSecureStorage();
  static const uuid = Uuid();
  String get now => DateTime.now().toUtc().toIso8601String();
  String get newId => uuid.v4();
  String get clinicName => getSetting('clinic_name') ?? '';
  bool get configured => clinicName.isNotEmpty;
  String get ownerName => getSetting('owner_name') ?? '';
  String get ownerPinHash => getSetting('owner_pin_hash') ?? '';
  String get ownerSalt => getSetting('owner_salt') ?? '';
  String get currentUserId => _currentUserId;
  String get currentRole => _currentRole;
  String _currentUserId='';
  String _currentRole='';
  int version = 0;
  void updated(){version++;notifyListeners();}

  static Future<ClinicStore> open() async {
    final dir = await getApplicationSupportDirectory();
    if (!await dir.exists()) await dir.create(recursive:true);
    final path = '${dir.path}${Platform.pathSeparator}clinit.db';
    final exists = await File(path).exists();
    var key = await secure.read(key:'clinit_db_key_v1');
    if (exists && key == null) {
      throw StateError('توجد قاعدة بيانات لكن مفتاح تشفيرها غير متاح. لا يجوز توليد مفتاح بديل. استخدم الاستعادة الآمنة.');
    }
    if (key == null) {
      final random = Random.secure();
      key=List<int>.generate(32,(_)=>random.nextInt(256))
        .map((v)=>v.toRadixString(16).padLeft(2,'0')).join();
      await secure.write(key:'clinit_db_key_v1',value:key);
    }
    final db = sqlite3.open(path);
    try {
      // Requires pubspec hook sqlite3/source: sqlite3mc. Fail closed on plaintext SQLite.
      db.execute("PRAGMA cipher = 'sqlcipher'");
      db.execute('PRAGMA key = "x\'$key\'"');
      final cipher = db.select('PRAGMA cipher');
      if (cipher.isEmpty || cipher.first.values.first.toString().toLowerCase()!='sqlcipher') {
        throw StateError('محرك التشفير SQLite3MultipleCiphers غير مفعل');
      }
      db.select('SELECT count(*) FROM sqlite_master');
      db.execute('PRAGMA foreign_keys=ON');
      db.execute('PRAGMA journal_mode=WAL');
      final result = ClinicStore._(db,path,key);
      result._migrate();
      return result;
    } catch (_) {db.dispose();rethrow;}
  }

  void _migrate(){
    final v=db.select('PRAGMA user_version').first.columnAt(0) as int;
    if(v>1) throw StateError('نسخة قاعدة البيانات أحدث من هذا البرنامج، يمنع الفتح لتجنب ضياع البيانات');
    if(v==0){
      transaction(() {
        db.execute('''CREATE TABLE settings(k TEXT PRIMARY KEY,v TEXT NOT NULL) STRICT''');
        db.execute('''CREATE TABLE users(id TEXT PRIMARY KEY,name TEXT NOT NULL,role TEXT NOT NULL,pass_hash TEXT NOT NULL,pass_salt TEXT NOT NULL,active INTEGER NOT NULL DEFAULT 1,created_at TEXT NOT NULL) STRICT''');
        db.execute('''CREATE TABLE permission_overrides(user_id TEXT NOT NULL,resource TEXT NOT NULL,action TEXT NOT NULL,allowed INTEGER NOT NULL,policy_version INTEGER NOT NULL,PRIMARY KEY(user_id,resource,action),FOREIGN KEY(user_id) REFERENCES users(id)) STRICT''');
        db.execute('''CREATE TABLE patients(id TEXT PRIMARY KEY,mrn TEXT NOT NULL UNIQUE,name TEXT NOT NULL,normalized_name TEXT NOT NULL,sex TEXT NOT NULL,birth TEXT NOT NULL DEFAULT '',phone TEXT NOT NULL DEFAULT '',allergies TEXT NOT NULL DEFAULT '',history TEXT NOT NULL DEFAULT '',created_at TEXT NOT NULL,version INTEGER NOT NULL DEFAULT 1) STRICT''');
        db.execute('''CREATE INDEX patients_search ON patients(normalized_name)''');
        db.execute('''CREATE INDEX patients_phone ON patients(phone)''');
        db.execute('''CREATE TABLE appointments(id TEXT PRIMARY KEY,patient_id TEXT NOT NULL,doctor_id TEXT NOT NULL,chair TEXT NOT NULL,start_at TEXT NOT NULL,end_at TEXT NOT NULL,status TEXT NOT NULL CHECK(status IN ('scheduled','arrived','in_progress','completed','cancelled','no_show')),commit_state TEXT NOT NULL DEFAULT 'committed',version INTEGER NOT NULL DEFAULT 1,FOREIGN KEY(patient_id) REFERENCES patients(id)) STRICT''');
        db.execute('''CREATE INDEX appt_time ON appointments(start_at,end_at,doctor_id,chair)''');
        db.execute('''CREATE TABLE dental_findings(id TEXT PRIMARY KEY,patient_id TEXT NOT NULL,tooth INTEGER NOT NULL,surface TEXT NOT NULL,condition TEXT NOT NULL,notes TEXT NOT NULL DEFAULT '',doctor_id TEXT NOT NULL,created_at TEXT NOT NULL,FOREIGN KEY(patient_id) REFERENCES patients(id)) STRICT''');
        db.execute('''CREATE INDEX finding_tooth ON dental_findings(patient_id,tooth,created_at)''');
        db.execute('''CREATE TABLE dental_procedures(id TEXT PRIMARY KEY,patient_id TEXT NOT NULL,tooth INTEGER NOT NULL,surface TEXT NOT NULL,procedure_name TEXT NOT NULL,status TEXT NOT NULL CHECK(status IN ('planned','in_progress','completed','cancelled')),price_minor INTEGER NOT NULL DEFAULT 0,doctor_id TEXT NOT NULL,created_at TEXT NOT NULL,FOREIGN KEY(patient_id) REFERENCES patients(id)) STRICT''');
        db.execute('''CREATE TABLE encounters(id TEXT PRIMARY KEY,patient_id TEXT NOT NULL,doctor_id TEXT NOT NULL,visit_at TEXT NOT NULL,complaint TEXT NOT NULL DEFAULT '',notes TEXT NOT NULL DEFAULT '',diagnosis TEXT NOT NULL DEFAULT '',is_signed INTEGER NOT NULL DEFAULT 0,signed_at TEXT,FOREIGN KEY(patient_id) REFERENCES patients(id)) STRICT''');
        db.execute('''CREATE TABLE encounter_amendments(id TEXT PRIMARY KEY,encounter_id TEXT NOT NULL,reason TEXT NOT NULL,old_notes TEXT NOT NULL,new_notes TEXT NOT NULL,doctor_id TEXT NOT NULL,created_at TEXT NOT NULL,FOREIGN KEY(encounter_id) REFERENCES encounters(id)) STRICT''');
        db.execute('''CREATE TABLE invoices(id TEXT PRIMARY KEY,no TEXT NOT NULL UNIQUE,patient_id TEXT NOT NULL,issued_at TEXT NOT NULL,total_minor INTEGER NOT NULL CHECK(total_minor>=0),paid_minor INTEGER NOT NULL DEFAULT 0 CHECK(paid_minor>=0),status TEXT NOT NULL DEFAULT 'unpaid',FOREIGN KEY(patient_id) REFERENCES patients(id)) STRICT''');
        db.execute('''CREATE TABLE invoice_lines(id TEXT PRIMARY KEY,invoice_id TEXT NOT NULL,description TEXT NOT NULL,qty INTEGER NOT NULL CHECK(qty>0),price_minor INTEGER NOT NULL CHECK(price_minor>=0),discount_minor INTEGER NOT NULL DEFAULT 0 CHECK(discount_minor>=0),FOREIGN KEY(invoice_id) REFERENCES invoices(id)) STRICT''');
        db.execute('''CREATE TABLE payments(id TEXT PRIMARY KEY,invoice_id TEXT NOT NULL,amount_minor INTEGER NOT NULL CHECK(amount_minor>0),method TEXT NOT NULL,receipt_no TEXT NOT NULL UNIQUE,idempotency_key TEXT NOT NULL UNIQUE,user_id TEXT NOT NULL,created_at TEXT NOT NULL,FOREIGN KEY(invoice_id) REFERENCES invoices(id)) STRICT''');
        db.execute('''CREATE TABLE audit_events(id TEXT PRIMARY KEY,actor_id TEXT NOT NULL,event TEXT NOT NULL,target_id TEXT NOT NULL,created_at TEXT NOT NULL,details TEXT NOT NULL DEFAULT '') STRICT''');
        db.execute('''CREATE TABLE outbox(id TEXT PRIMARY KEY,entity TEXT NOT NULL,entity_id TEXT NOT NULL,action TEXT NOT NULL,created_at TEXT NOT NULL,delivery_state TEXT NOT NULL DEFAULT 'pending') STRICT''');
        db.execute('''PRAGMA user_version=1''');
      });
    }
  }
  void transaction(void Function() task){
    db.execute('BEGIN IMMEDIATE');
    try{task();db.execute('COMMIT');}
    catch(_){db.execute('ROLLBACK');rethrow;}
  }
  String? getSetting(String key){final l=db.select('SELECT v FROM settings WHERE k=?',[key]);return l.isEmpty?null:l.first['v'] as String;}
  void setSetting(String k,String v){db.execute('INSERT INTO settings(k,v) VALUES(?,?) ON CONFLICT(k) DO UPDATE SET v=excluded.v',[k,v]);updated();}
  void configure(String clinic,String owner,String pinHash,String salt){
    if(configured)throw StateError('العيادة معدة مسبقاً');
    transaction((){
      for(final x in {'clinic_name':clinic,'owner_name':owner,'owner_pin_hash':pinHash,'owner_salt':salt,'clinic_id':newId,'currency':'USD','policy_version':'1'}.entries){
        db.execute('INSERT INTO settings(k,v) VALUES(?,?)',[x.key,x.value]);
      }
      db.execute('INSERT INTO users(id,name,role,pass_hash,pass_salt,created_at) VALUES(?,?,?,?,?,?)',['owner',owner,'owner',pinHash,salt,now]);
      _audit('clinic.setup','owner',actor:'owner');
    });
    updated();
  }
  void loginAs(String userId){
    final r=db.select('SELECT role FROM users WHERE id=? AND active=1',[userId]);
    if(r.isEmpty)throw StateError('المستخدم غير مفعل');
    _currentUserId=userId;
    _currentRole=r.first['role'] as String;
    updated();
  }
  void logout(){_currentUserId='';_currentRole='';updated();}
  bool can(String resource,String action,{String? userId}){
    final id=userId??_currentUserId;
    if(id.isEmpty)return false;
    final info=db.select('SELECT role FROM users WHERE id=? AND active=1',[id]);
    if(info.isEmpty)return false;
    final role=info.first['role'] as String;
    final ov=db.select('SELECT allowed FROM permission_overrides WHERE user_id=? AND resource=? AND action=?',[id,resource,action]);
    return AccessRules.permitted(role,resource,action,override:ov.isEmpty?null:(ov.first['allowed']==1));
  }
  void require(String resource,String action){if(!can(resource,action))throw StateError('ليس لديك صلاحية: $resource:$action');}
  List<Map<String,Object?>> get users=>db.select('SELECT * FROM users ORDER BY created_at').map((r)=>Map<String,Object?>.from(r)).toList();
  void createUser(String name,String role,String passwordHash,String salt){
    require('users','edit');
    if(!['doctor','receptionist','accountant','manager'].contains(role))throw ArgumentError('role');
    transaction((){
      final id=newId;
      db.execute('INSERT INTO users(id,name,role,pass_hash,pass_salt,created_at) VALUES(?,?,?,?,?,?)',[id,name,role,passwordHash,salt,now]);
      _audit('user.create',id,details:role);
    });updated();
  }
  void overridePermission(String userId,String res,String act,bool allowed){
    require('users','edit');
    if(userId=='owner'|| !resources.containsKey(res)|| !actions.contains(act))throw ArgumentError('Invalid policy');
    transaction((){
      final pv=int.parse(getSetting('policy_version')??'1')+1;
      db.execute('INSERT INTO permission_overrides(user_id,resource,action,allowed,policy_version) VALUES(?,?,?,?,?) ON CONFLICT(user_id,resource,action) DO UPDATE SET allowed=excluded.allowed,policy_version=excluded.policy_version',[userId,res,act,allowed?1:0,pv]);
      db.execute("UPDATE settings SET v=? WHERE k='policy_version'",[pv.toString()]);
      _audit('permission.override',userId,details:'$res:$act=$allowed');
    });updated();
  }
  List<Patient> get patients {
    require('patients','view');
    return db.select('SELECT * FROM patients ORDER BY created_at DESC').map((r){final data=Map<String,Object?>.from(r);if(!can('encounters','view')){data['allergies']='';data['history']='';}return Patient.fromDb(data);}).toList();
  }
  void addPatient({required String name,required String sex,String phone='',String birth='',String allergies='',String history=''}){
    require('patients','create');
    if(name.trim().length<3)throw ArgumentError('اسم المريض قصير');
    if(!['male','female'].contains(sex))throw ArgumentError('sex');
    // Receptionists cannot enter or receive clinical PHI through ordinary demographic forms.
    if((allergies.isNotEmpty||history.isNotEmpty) && !can('encounters','create'))throw StateError('لا يحق تسجيل التاريخ الطبي');
    transaction((){
      final serial=(db.select('SELECT COUNT(*) AS c FROM patients').first['c'] as int)+1;
      final id=newId;
      db.execute('INSERT INTO patients(id,mrn,name,normalized_name,sex,birth,phone,allergies,history,created_at) VALUES(?,?,?,?,?,?,?,?,?,?)',
        [id,'MRN-${serial.toString().padLeft(6,'0')}',name.trim(),ArabicSearch.normalize(name),sex,birth,phone,allergies,history,now]);
      _audit('patient.create',id);
      _outbox('patient',id,'insert');
    });updated();
  }
  List<Appointment> get appointments{
    require('appointments','view');
    return db.select('SELECT a.*,p.name AS patient_name FROM appointments a JOIN patients p ON a.patient_id=p.id ORDER BY a.start_at DESC').map((r)=>Appointment.fromDb(r)).toList();
  }
  void addAppointment(String patientId,String doctorId,String chair,DateTime start,DateTime end){
    require('appointments','create');
    if(!start.isBefore(end))throw ArgumentError('نهاية الموعد يجب أن تأتي بعد بدايته');
    transaction((){
      final rows=db.select("SELECT * FROM appointments WHERE status!='cancelled' AND start_at < ? AND end_at > ? AND (doctor_id=? OR chair=?)",[end.toUtc().toIso8601String(),start.toUtc().toIso8601String(),doctorId,chair]);
      if(rows.isNotEmpty)throw StateError('يوجد تعارض في حجز الطبيب أو الكرسي');
      final id=newId;
      db.execute('INSERT INTO appointments(id,patient_id,doctor_id,chair,start_at,end_at,status) VALUES(?,?,?,?,?,?,?)',[id,patientId,doctorId,chair,start.toUtc().toIso8601String(),end.toUtc().toIso8601String(),'scheduled']);
      _audit('appointment.create',id);
      _outbox('appointment',id,'insert');
    });updated();
  }
  void updateAppointment(String id,String status){
    require('appointments','edit');
    if(!['scheduled','arrived','in_progress','completed','cancelled','no_show'].contains(status))throw ArgumentError('status');
    transaction((){db.execute('UPDATE appointments SET status=?,version=version+1 WHERE id=?',[status,id]);_audit('appointment.status',id,details:status);_outbox('appointment',id,'update');});updated();
  }
  List<Map<String,Object?>> findings(String patientId){require('dental','view');return db.select('SELECT * FROM dental_findings WHERE patient_id=? ORDER BY created_at DESC',[patientId]).map((r)=>Map<String,Object?>.from(r)).toList();}
  List<Map<String,Object?>> procedures(String patientId){require('dental','view');return db.select('SELECT * FROM dental_procedures WHERE patient_id=? ORDER BY created_at DESC',[patientId]).map((r)=>Map<String,Object?>.from(r)).toList();}
  void addFinding(String patientId,int tooth,String surface,String condition,String notes){
    require('dental','edit');
    if(!DentalRules.valid(tooth)|| !DentalRules.surfaces(tooth).contains(surface))throw ArgumentError('سن أو سطح غير صالح');
    if(!['healthy','caries','restoration_composite','restoration_amalgam','crown','endodontic','missing','implant','fracture','extraction','sealant'].contains(condition))throw ArgumentError('condition');
    transaction((){
      final id=newId;
      db.execute('INSERT INTO dental_findings(id,patient_id,tooth,surface,condition,notes,doctor_id,created_at) VALUES(?,?,?,?,?,?,?,?)',[id,patientId,tooth,surface,condition,notes,_currentUserId,now]);
      _audit('dental.finding',id,details:'$tooth/$surface');_outbox('dental_finding',id,'insert');
    });updated();
  }
  void addProcedure(String patientId,int tooth,String surface,String procedureName,String status,int priceMinor){
    require('dental','edit');
    if(!DentalRules.valid(tooth)|| !DentalRules.surfaces(tooth).contains(surface))throw ArgumentError('Invalid tooth');
    if(!['planned','in_progress','completed','cancelled'].contains(status)||priceMinor<0)throw ArgumentError('Invalid procedure');
    transaction((){
      final id=newId;
      db.execute('INSERT INTO dental_procedures(id,patient_id,tooth,surface,procedure_name,status,price_minor,doctor_id,created_at) VALUES(?,?,?,?,?,?,?,?,?)',[id,patientId,tooth,surface,procedureName,status,priceMinor,_currentUserId,now]);
      _audit('dental.procedure',id);_outbox('dental_procedure',id,'insert');
    });updated();
  }
  List<Map<String,Object?>> get encounters{
    require('encounters','view');
    return db.select('SELECT e.*,p.name AS patient_name FROM encounters e JOIN patients p ON e.patient_id=p.id ORDER BY visit_at DESC').map((r)=>Map<String,Object?>.from(r)).toList();
  }
  void addEncounter(String patientId,String complaint,String notes,String diagnosis){
    require('encounters','create');
    transaction(() {
      db.execute('INSERT INTO encounters(id,patient_id,doctor_id,visit_at,complaint,notes,diagnosis) VALUES(?,?,?,?,?,?,?)',[newId,patientId,_currentUserId,now,complaint,notes,diagnosis]);
      _audit('encounter.create',patientId);
    });updated();
  }
  void signEncounter(String id){
    require('encounters','sign');
    transaction((){db.execute('UPDATE encounters SET is_signed=1,signed_at=? WHERE id=? AND is_signed=0',[now,id]);_audit('encounter.sign',id);});updated();
  }
  void amendEncounter(String id,String reason,String revised){
    require('encounters','sign');
    if(reason.trim().length<5)throw ArgumentError('سبب التصحيح مطلوب');
    transaction((){
      final e=db.select('SELECT notes FROM encounters WHERE id=? AND is_signed=1',[id]);
      if(e.isEmpty)throw StateError('فقط الزيارات المعتمدة قابلة للتصحيح عبر ملحق');
      db.execute('INSERT INTO encounter_amendments(id,encounter_id,reason,old_notes,new_notes,doctor_id,created_at) VALUES(?,?,?,?,?,?,?)',[newId,id,reason,e.first['notes'],revised,_currentUserId,now]);
      _audit('encounter.amend',id,details:reason);
    });updated();
  }
  List<Map<String,Object?>> get invoices{require('billing','view');return db.select('SELECT i.*,p.name AS patient_name FROM invoices i JOIN patients p ON i.patient_id=p.id ORDER BY issued_at DESC').map((r)=>Map<String,Object?>.from(r)).toList();}
  void createInvoice(String patientId,String description,int priceMinor,int qty,int discountMinor){
    require('billing','create');
    final total=MoneyRules.lineTotal(priceMinor:priceMinor,quantity:qty,discountMinor:discountMinor);
    transaction((){
      final no='INV-${(db.select('SELECT COUNT(*) AS c FROM invoices').first['c'] as int)+1}'.padLeft(8,'0');
      final id=newId;
      db.execute('INSERT INTO invoices(id,no,patient_id,issued_at,total_minor,status) VALUES(?,?,?,?,?,?)',[id,no,patientId,now,total,'unpaid']);
      db.execute('INSERT INTO invoice_lines(id,invoice_id,description,qty,price_minor,discount_minor) VALUES(?,?,?,?,?,?)',[newId,id,description,qty,priceMinor,discountMinor]);
      _audit('invoice.create',id);_outbox('invoice',id,'insert');
    });updated();
  }
  void collectPayment(String invoiceId,int amountMinor,String method){
    require('billing','create');
    if(amountMinor<=0)throw ArgumentError('يجب إدخال مبلغ أكبر من الصفر');
    transaction((){
      final l=db.select('SELECT total_minor,paid_minor FROM invoices WHERE id=?',[invoiceId]);
      if(l.isEmpty)throw StateError('الفاتورة غير موجودة');
      final total=l.first['total_minor'] as int, paid=l.first['paid_minor'] as int;
      if(amountMinor>total-paid)throw StateError('المبلغ يتجاوز المتبقي');
      final id=newId;
      final receipt='REC-${(db.select('SELECT COUNT(*) AS c FROM payments').first['c'] as int)+1}'.padLeft(8,'0');
      db.execute('INSERT INTO payments(id,invoice_id,amount_minor,method,receipt_no,idempotency_key,user_id,created_at) VALUES(?,?,?,?,?,?,?,?)',[id,invoiceId,amountMinor,method,receipt,newId,_currentUserId,now]);
      final next=paid+amountMinor;
      db.execute('UPDATE invoices SET paid_minor=?,status=? WHERE id=?',[next,next>=total?'paid':'partially_paid',invoiceId]);
      _audit('payment.collect',id,details:'$amountMinor');_outbox('payment',id,'insert');
    });updated();
  }
  void _audit(String event,String target,{String? details,String? actor})=>db.execute('INSERT INTO audit_events(id,actor_id,event,target_id,created_at,details) VALUES(?,?,?,?,?,?)',[newId,actor??_currentUserId,event,target,now,details??'']);
  void _outbox(String entity,String id,String action)=>db.execute('INSERT INTO outbox(id,entity,entity_id,action,created_at) VALUES(?,?,?,?,?)',[newId,entity,id,action,now]);
  int count(String table){const allowed={'patients','appointments','dental_findings','invoices','encounters','outbox'};if(!allowed.contains(table))throw ArgumentError('table');return db.select('SELECT COUNT(*) FROM $table').first.columnAt(0) as int;}
  int billedTotal(){require('billing','view');return (db.select('SELECT COALESCE(SUM(total_minor),0) FROM invoices').first.columnAt(0) as int);}
  int collectedTotal(){require('billing','view');return (db.select('SELECT COALESCE(SUM(paid_minor),0) FROM invoices').first.columnAt(0) as int);}
  void close(){db.dispose();}
}
