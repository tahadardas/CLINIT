# 05 — النسخ الاحتياطي والتشفير وGoogle Drive والاستعادة

## 1. القواعد الحاكمة

- **كل نسخة** تشمل يدوي/تلقائي/قبل تحديث/قبل Migration تُضغط وتُشفر **قبل مغادرة جهاز النسخ**.
- نسخ قاعدة البيانات النشطة لا يتم عبر Copy-Paste لملف `.db`؛ استخدم SQLite Online Backup API أو snapshot متسق ومثبت عبر اختبار.
- المرفقات والصور يتم تجميد مرجع نسختها باستخدام content-addressed/immutable manifest، بحيث تتوافق مع نقطة Snapshot DB.
- ملفات النسخ غير قابلة للفك ببرنامج ZIP عادي، ومعلومات metadata الظاهرة قليلة وغير سريرية.
- كلمة المرور وحدها لا تستخدم كمفتاح AES مباشرة؛ مفتاح عشوائي للبيانات وWrap بمفتاح مشتق من Recovery Phrase عبر Argon2id أو آلية قوية موثقة.
- Google Drive ليس بديلاً عن نسخة محلية وقرص مستقل؛ يجب اختبار الاستعادة بصورة دورية.

## 2. تنسيق Clinic Backup Archive (CBA v1)

```text
[Magic: CLINICBAK] [FormatVersion] [PublicHeader]
[Encrypted Stream Header (salt, KDF params, keywrap metadata)]
[AEAD Encrypted Chunk 00001]
[AEAD Encrypted Chunk 00002] ...
[Authenticated Final Manifest / Integrity Summary]
```

`PublicHeader` لا يحتوي مرضى أو أسماء ملفات حساسة. `Encrypted Manifest` يحتوي:

```text
clinic_id, snapshot_id, created_at_utc, app/db/schema/protocol versions,
coordinator_epoch + commit_sequence + pending_outbox_count,
DB snapshot file + SHA256, attachments[] + content hashes,
license-independent owner recovery context, format_version,
backup_type(full/incremental), parent_snapshot_id if incremental,
archive_validation_results, encryption parameters
```

**لا** ننفذ AES-GCM بحزمة واحدة عملاقة أو نكرر nonce. نستخدم AEAD record framing أو تنسيق محكم بحقول `chunk_counter`, `unique nonce`, `AAD(header hash + chunk index + snapshot_id)`؛ توقيع ومراجعة التصميم التشفيري قبل بيانات حقيقية. تجنب ابتكار خوارزمية تشفير؛ ابتكارنا في framing/integrity والتحقق فقط اعتماداً على primitives معروفة.

## 3. Pipeline النسخ

1. `Preflight`: كفاية مساحة، مفتاح الاستعادة متاح، User permission، عدم وجود restore/migration، صحة DB.
2. `Quiescent View`: Snapshot من SQLite مع `checkpoint`, policy revision, outbox counts.
3. `Attachment Manifest`: جمع معرفات/نسخ الملفات المرتبطة بSnapshot، ثم قفل مرجعي/retention حتى نهاية العملية.
4. `Consistency`: integrity_check وforeign_key_check وخريطة وجود الملفات.
5. `Stream Compression`: Zstd على chunks أو tar-like container، تجنب تحميل الكل في RAM، واحتفظ بالملف الأصل دون ضغط فقدي.
6. `Stream Encryption`: مفتاح عشوائي + nonces فريدة وAEAD مع authenticated header.
7. `Write temp`: كتابة إلى ملف مؤقت مع flush/fsync ثم rename ذري حيث تدعم المنصة.
8. `Verify`: إعادة فتح header، فحص tag/manifest/hash بتيار مستقل، ويفضل اختبار restore-to-temp دورياً.
9. `Publish`: نسخة محلية في مجلد مملوك للعيادة، ثم إن اختار الطبيب Google Drive يبدأ رفع resumable.
10. `Remote verification`: تأكيد نجاح الرفع ومعلومات الحجم + تنزيل عينات/اختبار فك لاحقاً، وعدم حذف آخر نسخة سليمة.
11. `Retention`: سياسة عدد نسخ/أيام + weekly/monthly snapshots، لا حذف قبل وجود مجموعة مستقلة صالحة.

## 4. RPO / RTO / schedule

| Deployment | Default schedule | RPO target | RTO test target |
|---|---|---|---|
| Solo Android | يومي عند توفر runtime/Power/WiFi، مع تحذير عند فوات نسخة | حتى آخر نسخة متحققة + تغييرات محلية غير مزامنة | يتحدد حسب حجم العيادة؛ اختبار 5GB |
| LAN with Windows preferred | نسخ يومي آلي ومتابعة آخر Backup | تقييد المخاطر بين النسخ بتكرار معلوم | اختبار استعادة عيادة 20k patient و5GB media |
| Cloud optional | حسب جدولة سياسة المالك | RPO/RTO تعاقدي في الخدمة المدفوعة | مراقبة الخدمة والأعطال |

أهداف RTO أرقام قبول محددة فقط بعد قياس الأجهزة وسرعة اتصال العيادة؛ لا تعد المستخدم باستعادة فورية عند 100GB أشعة.

## 5. Google Drive

- مزوّد التخزين مستقل `BackupProvider` interface: `Local`, `GoogleDrive`, future `S3/WebDAV` بعد مراجعة الأمن.
- على Android مصادقة Google رسمية مناسبة للمنصة؛ وعلى Windows OAuth installed app via system browser + PKCE + loopback redirect؛ **لا** embedded webview للحصول على كلمة مرور.
- النطاق الافتراضي `https://www.googleapis.com/auth/drive.file` عند توافق تجربة إنشاء الملفات/إعادة قراءتها، وليس `drive` كامل الصلاحيات.
- حساب Google للعيادة متصل فقط بجهاز النسخ المخول؛ access/refresh tokens في secure store، لا في DB plaintext.
- رفع `resumable` مع checkpoint, chunk retries, exponential backoff مع حدود، عدم مشاركة Drive URL كترخيص أو هوية.
- ملفات Google Drive مخزنة مشفرة بالفعل على جهة العميل؛ لا تعتمد على تشفير Google وحده.
- بيانات الحساب Google لا تُعطى لمطور المنتج، وليس هناك وصول تلقائي للشركة إلى حساب الطبيب.
- UI يظهر آخر نجاح وفشل وسبب، الحجم، المدة، الوجهة، ومفتاح التحذير في حال لم تُنفذ نسخة منذ عدد أيام محدد.

## 6. الاستعادة الآمنة

1. على جهاز جديد: Install → Restore Existing Clinic → select local `.clinicbak` أو Drive account → Recover key.
2. التحقق من `magic`, archive size, format, signatures/tags, `clinic_id`, schema compatibility قبل أي تعديل لقاعدة قائمة.
3. فك التشفير والبناء في sandbox temp بقائمة سماح مسارات وفحص path traversal/zip bombs.
4. SQLite integrity/foreign keys، مقارنة manifest hashes وعدد المرفقات ونسخها.
5. عرض اسم العيادة والوقت ونقطة المزامنة وعدد المسودات وتحذير من استعادة Snapshot أقدم من البيانات التي لدى الأجهزة الأخرى.
6. إذا استعادة داخل عيادة نشطة: إيقاف writes المعتمدة أو تنفيذ Recover/Reseed بروتوكول محدد يمنع divergence؛ **ممنوع overwrite صامت**.
7. تهيئة مفاتيح جهاز جديد ورخصته منفصلة عن ملفات البيانات؛ Owner recovery authorized، Re-pairing للأجهزة.
8. اختبار فتح المرضى/العلاج والفواتير/الأشعة قبل اعتبار الاستعادة ناجحة.
9. سجل restore_run مع outcome، ونقل الملفات المؤقتة بأمان وتنظيفها بعد التحقق.

## 7. حالات الفشل المحكومة

| فشل | النتيجة |
|---|---|
| Drive quota/full | تبقى نسخة محلية، status=cloud_failed، تنبيه واضح |
| انقطاع الإنترنت | resumable upload يعاود من نقطة رفع، لا نسخة ناقصة معتمدة |
| فقد عبارة الاسترداد | لا باب خلفي، مسار Recovery Kit بديل إن أنشئ مسبقاً |
| خطأ فك التشفير | لا تعديل بيانات تشغيلية، رسالة واضحة وAudit |
| corrupt attachment | فشل verification مع إمكانية استعادة DB فقط بعد موافقة وبيان نقص واضح؛ لا يدعي اكتمالاً |
| تنشيط رخصة جديدة | منفصل عن restore؛ لا تنقل الهوية العتادية القديمة |
| نفاد مساحة أثناء الضغط | أوقف المهمة وأزل temp بحذر، وأبقِ الأصل والنسخ الصحيحة |
| جهاز مفقود وعليه بيانات قديمة | فرض re-pair وpolicy checks عند عودة اتصاله |

## 8. اختبارات القبول

- `BKP-001` إنشاء نسخة DB نشطة أثناء كتابة 1000 سجل: تماسك DB واستعادة سليمة.
- `BKP-002` نسختان لنفس العيادة لهما أرقام snapshots مختلفة، ولا تستبدل إحداهما الأخرى.
- `BKP-003` رفع Drive مع انقطاع 3 مرات: يستأنف ويطابق SHA256.
- `BKP-004` سرقة `.clinicbak` دون مفتاح: لا قراءة بيانات المرضى.
- `BKP-005` تغيير بايت واحد بالملف المشفر: كشف تلف AEAD قبل اعتماد الاستعادة.
- `BKP-006` تنزيل ملف Drive ثم استعادة على Windows/Android ضمن خطة توافق الإصدارات.
- `BKP-007` رفض ZIP bomb/path traversal ومحاولات التلاعب بالmetadata.
- `BKP-008` استعادة نسخة قديمة في LAN نشطة: يظهر تحذير وتمنع الكتابة الخطرة قبل reconciliation.
- `BKP-009` فقد جهاز الطبيب واستعادة مع صلاحيات مالك موقعة ونقل رخصة، دون استنساخ هوية جهازه.
- `BKP-010` Android job لا يعمل في وقت الجدولة المحدد: يطلق تنبيه فوات النسخة ولا يعلن نجاحاً زائفاً.
