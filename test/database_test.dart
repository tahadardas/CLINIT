import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:clinit/storage/database.dart';

void main() {
  late Directory temp;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('clinit_db_test');
  });

  tearDown(() async {
    try {
      await temp.delete(recursive: true);
    } catch (_) {}
  });

  test('encrypted engine is active and plaintext is refused', () {
    final path = '${temp.path}${Platform.pathSeparator}a.db';
    final key = ClinicDatabase.generateKeyHex();
    final db = ClinicDatabase.openAt(path, key);
    expect(db.currentVersion, ClinicDatabase.latestSchemaVersion);
    db.close();

    final raw = sqlite3.open(path);
    expect(() => raw.select('SELECT count(*) FROM sqlite_master'), throwsA(isA<SqliteException>()));
    raw.close();
  });

  test('wrong key cannot open an existing database', () {
    final path = '${temp.path}${Platform.pathSeparator}b.db';
    final db = ClinicDatabase.openAt(path, ClinicDatabase.generateKeyHex());
    db.close();
    expect(
      () => ClinicDatabase.openAt(path, ClinicDatabase.generateKeyHex()),
      throwsA(isA<Object>()),
    );
  });

  test('migration from legacy v1 preserves data and builds audit chain', () {
    final path = '${temp.path}${Platform.pathSeparator}legacy.db';
    final key = ClinicDatabase.generateKeyHex();
    final raw = sqlite3.open(path);
    raw.execute("PRAGMA cipher = 'sqlcipher'");
    raw.execute('PRAGMA key = "x\'$key\'"');
    raw.execute('CREATE TABLE settings(k TEXT PRIMARY KEY,v TEXT NOT NULL) STRICT');
    raw.execute('CREATE TABLE users(id TEXT PRIMARY KEY,name TEXT NOT NULL,role TEXT NOT NULL,pass_hash TEXT NOT NULL,pass_salt TEXT NOT NULL,active INTEGER NOT NULL DEFAULT 1,created_at TEXT NOT NULL) STRICT');
    raw.execute('CREATE TABLE permission_overrides(user_id TEXT NOT NULL,resource TEXT NOT NULL,action TEXT NOT NULL,allowed INTEGER NOT NULL,policy_version INTEGER NOT NULL,PRIMARY KEY(user_id,resource,action)) STRICT');
    raw.execute("CREATE TABLE patients(id TEXT PRIMARY KEY,mrn TEXT NOT NULL UNIQUE,name TEXT NOT NULL,normalized_name TEXT NOT NULL,sex TEXT NOT NULL,birth TEXT NOT NULL DEFAULT '',phone TEXT NOT NULL DEFAULT '',allergies TEXT NOT NULL DEFAULT '',history TEXT NOT NULL DEFAULT '',created_at TEXT NOT NULL,version INTEGER NOT NULL DEFAULT 1) STRICT");
    raw.execute("CREATE TABLE appointments(id TEXT PRIMARY KEY,patient_id TEXT NOT NULL,doctor_id TEXT NOT NULL,chair TEXT NOT NULL,start_at TEXT NOT NULL,end_at TEXT NOT NULL,status TEXT NOT NULL,commit_state TEXT NOT NULL DEFAULT 'committed',version INTEGER NOT NULL DEFAULT 1) STRICT");
    raw.execute("CREATE TABLE dental_findings(id TEXT PRIMARY KEY,patient_id TEXT NOT NULL,tooth INTEGER NOT NULL,surface TEXT NOT NULL,condition TEXT NOT NULL,notes TEXT NOT NULL DEFAULT '',doctor_id TEXT NOT NULL,created_at TEXT NOT NULL) STRICT");
    raw.execute("CREATE TABLE dental_procedures(id TEXT PRIMARY KEY,patient_id TEXT NOT NULL,tooth INTEGER NOT NULL,surface TEXT NOT NULL,procedure_name TEXT NOT NULL,status TEXT NOT NULL,price_minor INTEGER NOT NULL DEFAULT 0,doctor_id TEXT NOT NULL,created_at TEXT NOT NULL) STRICT");
    raw.execute("CREATE TABLE encounters(id TEXT PRIMARY KEY,patient_id TEXT NOT NULL,doctor_id TEXT NOT NULL,visit_at TEXT NOT NULL,complaint TEXT NOT NULL DEFAULT '',notes TEXT NOT NULL DEFAULT '',diagnosis TEXT NOT NULL DEFAULT '',is_signed INTEGER NOT NULL DEFAULT 0,signed_at TEXT) STRICT");
    raw.execute('CREATE TABLE encounter_amendments(id TEXT PRIMARY KEY,encounter_id TEXT NOT NULL,reason TEXT NOT NULL,old_notes TEXT NOT NULL,new_notes TEXT NOT NULL,doctor_id TEXT NOT NULL,created_at TEXT NOT NULL) STRICT');
    raw.execute("CREATE TABLE invoices(id TEXT PRIMARY KEY,no TEXT NOT NULL UNIQUE,patient_id TEXT NOT NULL,issued_at TEXT NOT NULL,total_minor INTEGER NOT NULL,paid_minor INTEGER NOT NULL DEFAULT 0,status TEXT NOT NULL DEFAULT 'unpaid') STRICT");
    raw.execute('CREATE TABLE invoice_lines(id TEXT PRIMARY KEY,invoice_id TEXT NOT NULL,description TEXT NOT NULL,qty INTEGER NOT NULL,price_minor INTEGER NOT NULL,discount_minor INTEGER NOT NULL DEFAULT 0) STRICT');
    raw.execute('CREATE TABLE payments(id TEXT PRIMARY KEY,invoice_id TEXT NOT NULL,amount_minor INTEGER NOT NULL,method TEXT NOT NULL,receipt_no TEXT NOT NULL UNIQUE,idempotency_key TEXT NOT NULL UNIQUE,user_id TEXT NOT NULL,created_at TEXT NOT NULL) STRICT');
    raw.execute("CREATE TABLE audit_events(id TEXT PRIMARY KEY,actor_id TEXT NOT NULL,event TEXT NOT NULL,target_id TEXT NOT NULL,created_at TEXT NOT NULL,details TEXT NOT NULL DEFAULT '') STRICT");
    raw.execute("CREATE TABLE outbox(id TEXT PRIMARY KEY,entity TEXT NOT NULL,entity_id TEXT NOT NULL,action TEXT NOT NULL,created_at TEXT NOT NULL,delivery_state TEXT NOT NULL DEFAULT 'pending') STRICT");
    raw.execute("INSERT INTO settings VALUES('clinic_name','عيادة الاختبار')");
    raw.execute("INSERT INTO users VALUES('owner','طبيب','owner','h','s',1,'2026-01-01T00:00:00.000Z')");
    raw.execute("INSERT INTO patients(id,mrn,name,normalized_name,sex,created_at) VALUES('p1','MRN-000001','مريض تجريبي','مريض تجريبي','male','2026-01-01T00:00:00.000Z')");
    raw.execute("INSERT INTO encounters(id,patient_id,doctor_id,visit_at,notes,diagnosis,is_signed) VALUES('e1','p1','owner','2026-01-01T00:00:00.000Z','ملاحظة أصلية','تشخيص محفوظ',1)");
    raw.execute("INSERT INTO encounter_amendments VALUES('am1','e1','تصحيح ملاحظة','ملاحظة أصلية','ملاحظة مصححة','owner','2026-01-02T00:00:00.000Z')");
    raw.execute("INSERT INTO invoices VALUES('i1','INV-1','p1','2026-01-01T00:00:00.000Z',10000,2500,'partially_paid')");
    raw.execute("INSERT INTO invoice_lines VALUES('l1','i1','حشوة',1,10000,0)");
    raw.execute("INSERT INTO audit_events VALUES('a1','owner','clinic.setup','owner','2026-01-01T00:00:00.000Z','')");
    raw.execute('PRAGMA user_version=1');
    raw.close();

    final db = ClinicDatabase.openAt(path, key);
    expect(db.currentVersion, ClinicDatabase.latestSchemaVersion);
    expect(db.query("SELECT v FROM settings WHERE k='clinic_name'").first['v'], 'عيادة الاختبار');
    expect(db.query('SELECT * FROM patients').length, 1);
    final patientColumns = db.query('PRAGMA table_info(patients)').map((r) => r['name']).toSet();
    expect(patientColumns, containsAll(['latin_name', 'alias']));
    expect(patientColumns, contains('registration_state'));
    expect(db.query("SELECT registration_state FROM patients WHERE id='p1'").single['registration_state'],
      'committed');
    final dentalColumns = db.query('PRAGMA table_info(dental_procedures)').map((r) => r['name']).toSet();
    expect(dentalColumns, containsAll(['encounter_id', 'attachment_id', 'addon_name', 'addon_price_minor']));
    final expenseColumns = db.query('PRAGMA table_info(expenses)').map((r) => r['name']).toSet();
    expect(expenseColumns, containsAll(['vendor', 'invoice_no']));
    expect(db.query('SELECT * FROM dental_lab_orders'), isEmpty);
    expect(db.query('SELECT * FROM orthopedic_bones'), isEmpty);
    expect(db.query('SELECT * FROM orthopedic_procedures'), isEmpty);
    expect(db.query('SELECT * FROM procedure_consumables'), isEmpty);
    expect(db.query('SELECT * FROM clinical_referrals'), isEmpty);
    expect(db.query('SELECT * FROM clinical_form_definitions').length, greaterThanOrEqualTo(3));
    expect(db.query('SELECT * FROM clinical_form_responses'), isEmpty);
    final invoice = db.query('SELECT * FROM invoices').first;
    expect(invoice['subtotal_minor'], 10000);
    final line = db.query('SELECT * FROM invoice_lines').first;
    expect(line['unit_minor'], 10000);
    expect(line['line_total_minor'], 10000);
    final audit = db.query('SELECT * FROM audit_events').first;
    expect((audit['hash'] as String).length, 64);
    expect(db.query('SELECT * FROM service_catalog').length, greaterThanOrEqualTo(10));
    final invoiceColumns = db.query('PRAGMA table_info(invoices)').map((r) => r['name']).toSet();
    expect(invoiceColumns, containsAll(['commit_state', 'doctor_id', 'encounter_id']));
    final paymentColumns = db.query('PRAGMA table_info(payments)').map((r) => r['name']).toSet();
    expect(paymentColumns, containsAll(['commit_state', 'shift_id']));
    final amendmentColumns = db.query('PRAGMA table_info(encounter_amendments)').map((r) => r['name']).toSet();
    expect(amendmentColumns, containsAll(['old_diagnosis', 'new_diagnosis']));
    final migratedAmendment = db.query("SELECT * FROM encounter_amendments WHERE id='am1'").single;
    expect(migratedAmendment['old_diagnosis'], 'تشخيص محفوظ');
    expect(migratedAmendment['new_diagnosis'], 'تشخيص محفوظ');
    expect(db.query('SELECT * FROM cash_shifts'), isEmpty);
    expect(db.query('SELECT * FROM service_price_history'), isEmpty);
    expect(db.query('PRAGMA table_info(devices)').map((r) => r['name']), contains('clinical_access'));
    expect(db.query('PRAGMA table_info(sync_peer_state)').map((r) => r['name']), contains('inbound_sequence'));
    expect(db.query('SELECT * FROM sync_transfers'), isEmpty);
    expect(db.integrityProblems(), isEmpty);
    db.close();
  });

  test('snapshot is consistent and encrypted', () async {
    final path = '${temp.path}${Platform.pathSeparator}c.db';
    final db = ClinicDatabase.openAt(path, ClinicDatabase.generateKeyHex());
    db.execute("INSERT INTO settings(k,v) VALUES('clinic_name','x')");
    final snap = '${temp.path}${Platform.pathSeparator}snap.db';
    db.snapshotTo(snap);
    expect(await File(snap).length(), greaterThan(0));
    final bytes = await File(snap).readAsBytes();
    expect(String.fromCharCodes(bytes.take(15)), isNot('SQLite format 3'));
    db.close();
  });

  test('v13 migration retains existing expense amounts', () {
    final path = '${temp.path}${Platform.pathSeparator}expense-v12.db';
    final key = ClinicDatabase.generateKeyHex();
    final old = ClinicDatabase.openAt(path, key);
    old.execute(
      "INSERT INTO expenses(id,category,amount_minor,incurred_at,created_by,created_at) "
      "VALUES('exp-old','اختبار',4300,'2026-01-01','owner','2026-01-01')",
    );
    old.execute('DROP INDEX expense_voided_at');
    old.execute('ALTER TABLE expenses DROP COLUMN void_reason');
    old.execute('ALTER TABLE expenses DROP COLUMN voided_at');
    old.execute('DELETE FROM schema_migrations WHERE version=13');
    old.execute('PRAGMA user_version=12');
    old.close();

    final migrated = ClinicDatabase.openAt(path, key);
    expect(migrated.currentVersion, 13);
    final row = migrated.query(
      "SELECT amount_minor,voided_at,void_reason FROM expenses WHERE id='exp-old'",
    ).single;
    expect(row['amount_minor'], 4300);
    expect(row['voided_at'], isNull);
    expect(row['void_reason'], '');
    expect(migrated.integrityProblems(), isEmpty);
    migrated.close();
  });
}
