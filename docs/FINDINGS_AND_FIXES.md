# CLINIT Findings and Fixes Report (تقرير الثغرات والإصلاحات المعمارية)

## نظرة عامة
تم إجراء تدقيق أمني وهندسي شامل ومطابقة دقيقة لمتطلبات `docs/00_MASTER_SRS.md` في مستودع CLINIT، وتنفيذ إصلاحات معمارية متكاملة عبر المراحل P0 و P1 بدون كسر التوافق المحلي وبدون خوادم وسيطة إلزامية.

---

## 1. الثغرات الأمنية الحرجة والإصلاحات (P0 Security & Access Control)

### 1.1 قناة الاتصال المشفرة `SecureChannel` (lib/services/device_identity.dart)
- **الثغرة:** استخدام مفتاح تشفير واحد `AES-256-GCM` ومؤشرات عدادات متعارضة للاتجاهين (sendCounter/recvCounter)، مما يسمح بهجمات Nonce Reuse و Reflection والتلاعب بالتسلسل.
- **الإصلاح:**
  - اشتقاق مفتاحين مستقلين باتجاهين عبر HKDF-SHA256:
    - مفتاح الإرسال من البادئ: `CLINIT-CHANNEL-V1:INITIATOR-TO-RESPONDER`
    - مفتاح الإرسال من المجيب: `CLINIT-CHANNEL-V1:RESPONDER-TO-INITIATOR`
  - تمييز عدادات الـ Nonce (96 بت) ببادئة اتجاهية صارمة (`0x01` للبادئ و `0x02` للمجيب) لمنع أي تداخل.
  - إغلاق الجلسة فوراً عند حدوث أي خطأ في فك التشفير أو التوثيق أو كشف تلاعب (`_closed = true`).
  - التحقق من رفض رسائل Replay القديمة أو المعاد إرسالها.
  - **الدليل:** `test/secure_channel_test.dart` (6 اختبارات ناجحة).

### 1.2 إلغاء الـ Generic Remote CRUD وحماية الحقول الحساسة (lib/storage/store_sync.dart)
- **الثغرة:** قبول عمليات Remote CRUD عامة دون فرض وجود معرف فاعل المستخدم `actor_user_id`، والسماح بتمرير بيانات الاعتماد المشفرة (`pass_hash`, `pass_salt`) إلى الأجهزة النظيرة، وإمكانية تعديل حساب المالك (`owner`) أو إلغاء الأجهزة من غير المالك.
- **الإصلاح:**
  - فرض رفض أي غلاف مزامنة يفتقد `actor_user_id`.
  - تجريد بيانات الاعتماد (`pass_hash`, `pass_salt`, `pass_iterations`) تماماً من حمولات المزامنة، واستبدالها بحراس يمنعون تسجيل الدخول من الأجهزة المتزامنة (`!synced_user_no_remote_auth!`).
  - حصر تعديل وإلغاء الأجهزة (`device.revoke`) وإدارة الصلاحيات بـ `owner` الموثق حصراً، ومنع تعديل حساب المالك عبر المزامنة.
  - التحقق من النطاق السريري (`originClinical` / `deviceClinicalAccess`) قبل تطبيق الأحداث السريرية.
  - **الدليل:** `test/store_sync_test.dart` (16 اختباراً ناجحاً).

### 1.3 حماية نظام الترخيص وتدوير المفاتيح (lib/storage/store_admin.dart)
- **الثغرة:** إمكانية قيام العميل باستبدال `licensePublicKey` بمفتاح من اختياره دون إثبات تفويض من جهة الإصدار.
- **الإصلاح:**
  - حظر التعديل غير الموثق لمفتاح الترخيص.
  - إضافة دالة `rolloverLicensePublicKey` التي تشترط توقيعاً رقمياً `Ed25519` من المفتاح الحالي يثبت تفويض المفتاح الجديد.
  - جعل `moduleEnabled()` يفشل بأمان (`fail-safe: false`) في حال كانت الرخصة غير صالحة أو مزورة أو غير موثقة.
  - **الدليل:** `test/licensing_test.dart` (5 اختبارات ناجحة).

---

## 2. اتساق المزامنة وأحداث النطاق (P0 Sync Consistency)

### 2.1 شمولية المزامنة MutationToSyncCoverage
- **الثغرة:** وجود دوال تعديل بيانات مشتركة (حساسيات، سوابق، أدوية، وصفات، طابور انتظار، ورديات الصندوق) دون استدعاء `enqueueOperation`.
- **الإصلاح:**
  - تغطية كافة طفرات البيانات السريرية والمالية بدوال `enqueueOperation` داخل المعاملة الذرية نفسها (`database.transaction`).
  - معالجات صريحة ذات نطاق محدد (`invoice` مع كامل بنوده `invoice_lines`, `prescription` مع كامل بنوده `prescription_items`).
  - **الدليل:** `test/mutation_to_sync_coverage_test.dart` (8 اختبارات ناجحة).

---

## 3. النسخ والاستعادة والربط السحابي (P0 Backup & Safe Restore)

### 3.1 استعادة متعددة المراحل مع حماية Rollback
- **الثغرة:** إمكانية تلف قاعدة البيانات إذا انقطعت الاستعادة أثناء الكتابة، وبقاء ملفات مؤقتة مفكوكة التشفير في `systemTemp`.
- **الإصلاح:**
  - تنفيذ مراحل: Preflight → Staging DB → فحص السلامة والمخطط ومطابقة العيادة → لقطة أمان `safety snapshot` → تبديل آمن مع إمكانية التراجع الفوري في حال الفشل.
  - مسح آمن بالحشو الصفري (`_secureZeroAndDelete`) للملفات المؤقتة المفكوكة قبل حذفها لحماية بيانات المرضى PHI.
  - التحقق من وجود كافة المرفقات المسجلة ومنع النسخ الجزئي الصامت.
  - **الدليل:** `test/backup_service_test.dart` (10 اختبارات ناجحة).

### 3.2 مزود النسخ السحابي Google Drive
- **التنفيذ:** إنشاء `lib/services/drive_backup_provider.dart` بنطاق `drive.file` ورفع مستأنف مجزأ (`Resumable Chunked Upload`).
- **الحماية:** عند عدم توفر بيانات الاعتماد أو مفاتيح OAuth المصرحة، تظهر الحالة صراحة برمز `BLOCKED_BY_CREDENTIALS` بدلاً من نجاح كاذب.
- **الدليل:** `test/drive_backup_provider_test.dart` (اختبارات fake transport ناجحة).

---

## 4. حدود النسخة المجانية والترخيص (P0 Free Tier Enforcement)

### 4.1 قيد FREE_25 الصارم
- **التنفيذ:**
  - دعم مجاني غير محدد زمنياً حتى 25 مريضاً فريداً للعيادة.
  - تنبيهات استباقية عند الوصول إلى 20 مريضاً و 23 مريضاً.
  - حظر إنشاء المريض رقم 26 وعرض نافذة الترقية، مع استمرار العمليات الكاملة (زيارات، فواتير، مواعيد، معالجات سنية وعظمية) للمرضى الـ 25 الحاليين.
  - دالة `mergePatients` لدمج السجلات المكررة مع ترحيل التاريخ والتدقيق الكامل (`patient.merge`).
  - **الدليل:** `test/free_tier_test.dart` (اختبارات حدود الـ 25 والدمج ناجحة).

---

## 5. دقة الحسابات المالية وسياق المريض (P1 UX & Money Precision)

### 5.1 منع الحساب العشري للعملات
- **الإصلاح:** استبدال كافة استدعاءات `double.tryParse` بالدالة الصارمة `MoneyRules.tryParseMinor` وتخزين المبالغ كوحدات صغرى صحيحة (`minor integer`) في شاشات المحاسبة والأسنان والعظام والمصروفات والتسعير.
- **سياق المريض النشط:** ربط `ActivePatientContext` في `AppController` ومزامنته بين دليل المرضى وشريط العنوان العلوي ومخطط الأسنان ومخطط العظام.

## 2026-11-12 — Radiology (Android/Windows), unified patient file, mobile layouts

Branch `fix/radiology-android`. Status of every item below is **implemented, not yet verified**: no
Flutter SDK was available in the authoring environment, so `flutter analyze`, `flutter test` and
the Windows/Android builds still have to be run (`tools/verify_radiology.ps1`).

- Attachments: bytes-based import (`AttachmentImporter`, `addAttachmentBytes`), content sniffing,
  atomic encrypted write, DICOM `DicomUnsupportedException`, viewer image lifecycle.
- Android release manifest: INTERNET / Wi-Fi / multicast permissions (LAN sync/discovery).
- `PatientWorkspace` (alias `PatientDossierPage`) with shared `PatientContext`; dental chart embedded
  through `DentalPage(patient:, embedded: true)`; lab tab (`PatientLabTab`); fixed-patient booking
  (`AppointmentFormDialog.initialPatient`); waiting room opens the file.
- Mobile: `lib/ui/adaptive.dart`; `DataGrid` renders cards below 600dp; dialogs/fields use
  `dialogWidth/fieldWidth`; text scale clamped to 1.6.
- Lab: `fitted` no longer overwrites `received_at`.
- Open: attachment inventory is keyed by SHA-256, so an identical file attached to a second patient is
  not replicated to a peer that already holds the bytes (needs a sync-protocol change request).

## Verified results (2026-11-14, run on the developer's Windows machine, Flutter at D:\DEV\flutter\flutter)

| Check | Result |
|---|---|
| `flutter analyze` | PASS — no issues |
| `flutter test` (full suite) | PASS — 193 passed in the last full run; the single failure was a harness bug (double dispose in `responsive_layout_test`), fixed and that file re-run: 7/7 PASS. Full suite not re-run after the final sync change except `sync_service_test.dart` (10/10 PASS) |
| Responsive sweep | PASS — all routes + patient file tabs at 360, 393, 600, 768, 1024 dp and 360 dp @ 1.6x text scale: zero RenderFlex overflows |
| `flutter build apk --release` | PASS — app-release.apk 66.8 MB (needed `kotlin.compiler.execution.strategy=in-process` in the user-level Gradle properties because the Kotlin daemon failed to connect) |
| `flutter build windows --release` | PASS — clinit.exe built |
| Sync: same file attached to two patients | FIXED + PASS — attachment inventory is now keyed by attachment id (hash fallback for older peers) |
| Device tests (Android gallery/camera upload + restart, Windows→Android transfer, large DICOM, keyboard) | NOT RUN — must be done manually on devices |
