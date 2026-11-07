# 04 — الأمن، الصلاحيات، التراخيص التجارية

## 1. الأصول الحساسة والتهديدات

الأصول: PHI/PII، الصور، المفاتيح، رخصة العيادة، هوية المالك، صلاحيات، سجل الدفعات، سجلات التدقيق، نسخ الاستعادة. خصوم: جهاز مسروق، سكرتير فضولي/خبيث، جهاز Wi-Fi دخيل، نسخة APK معدلة، عميل يحاول مضاعفة عدد الأجهزة، ملف backup مسرب، إدخال USB ضار، Device rollback، تلف تخزين، حساب Google مخترق.

**مرجع ضبط:** OWASP MASVS للموبايل وASVS للواجهة المحلية المدمجة، مع مراجعة امتثال القانون الصحي بحسب البلد قبل بيع النظام. لا تدّعِ امتثالاً تنظيمياً بمجرد تبني المراجع.

## 2. منع الوصول من عميل غير مصرح

- Permission ID بالصيغة `module.resource.action`، مع `scope`: clinic, branch, doctor-owned, assigned-patient, specific record, field allowlist.
- deny-by-default؛ إذا اجتمعت صلاحية سماح ومنع مخصص فـexplicit deny wins؛ أدوار جاهزة مجرد قوالب قابلة للتخصيص.
- **فصل** سياسة المستخدم عن Device capabilities وعن data-sharing scope؛ effective permissions = intersection ثم policy exceptions المسموح بها.
- لا يعد UI hiding ضماناً؛ SQL DAO وخدمة الانضمام والنقل والملفات والطباعة والتصدير تتحقق من التفويض.
- حقوق الطبيب المالك لا تستلزم الاطلاع التلقائي على أسرار حساب Google لموظف آخر، ولا مفتاح أداة إصدار الرخص.

### 2.1 مصفوفة أدوار افتراضية — قابلة للتعديل من المالك

| وظيفة | Owner | Doctor | Reception 1 | Reception 2 | Accountant |
|---|---|---|---|---|---|
| مرضى: بيانات الاتصال | ALL | Assigned/ALL وفق سياسة | RWC | RWC | R حسب حاجة التحصيل |
| تاريخ طبي/أشعة | ALL | Assigned | DENY | DENY | DENY |
| تقويم المواعيد | ALL | Assigned | RWC | RWC | R عند الحاجة |
| تسجيل علاج | ALL | Assigned | DENY | DENY | DENY |
| إنشاء فاتورة | ALL | Assigned/Allowed | RW حسب التفويض | DENY | RW |
| سند قبض | ALL | Allowed | RC حسب التفويض | DENY | RWC |
| أرباح عمولات وتقارير | ALL | حسب الملكية | DENY | DENY | حسب التفويض |
| الصلاحيات والأجهزة | ALL | DENY | DENY | DENY | DENY |
| Google Drive backup/restore | ALL | DENY | DENY | DENY | DENY |
| تراخيص تجارية | عرض/تفعيل ضمن الرخصة | DENY | DENY | DENY | DENY |

`R=read W=write C=create ALL=مخولة كاملة DENY=منع`. البيانات والفروع المقيدة تتطلب policy engine وليس تنفيذ SQL قد يتجاوز النطاق.

## 3. تعديل صلاحيات لحظي

1. الطبيب مالك/مندوب صريح يعيد مصادقة عالية الثقة عند تغيير سياسات حساسة.
2. UI يرسل `PermissionPolicyChange` موقعة مع سبب وrevision أعلى للمنسق الموثوق؛ تحفظ وتبث للأجهزة المسموح بها.
3. الأجهزة المتصلة تبطل الجلسات/كاش البيانات وتحجب الواجهات المتأثرة فور وصول وتطبيق السياسة، وتقر `ack`.
4. غير المتصلة لا يمكن سحب بياناتها القديمة؛ نحدد Offline TTL قصير للبيانات الحساسة، وتشفير at-rest، وتقليل replicated dataset.
5. سجل تدقيق غير قابل للمحو الصامت يظهر من غيّر صلاحية من ومتى وعلى أي جهاز.

## 4. حسابات المستخدمين

- كلمات مرور باستخدام Argon2id أو خوارزمية قوية مُراجعة مع salts فريدة ومعاملات معايرة على الأجهزة الفعلية.
- قفل بعد محاولات فاشلة ومراقبة إساءة الاستخدام، وخيار إعادة مصادقة حساسة وبصمة عند دعم النظام.
- Role assignment وليست مشاركة كلمة مرور الطبيب مع السكرتيرة.
- Session TTL/renewal وقفل عند عدم النشاط؛ تغيير مستخدم على جهاز مشترك يمسح شاشة/كاش مستخدم سابق.
- أرقام الطوارئ/مرضى وبيانات حساسة في logs ممنوعة.

## 5. مفاتيح الأجهزة والعيادة

- per-device asymmetric keys في Android Keystore/Windows CNG TPM عند دعم العتاد؛ فحص capabilities.
- عند غياب Hardware-backed ضمان: تسجيل مستوى الحماية وتقليل قدرات Offline أو إلزام إعادة اعتماد وفق سياسة، لا الادعاء بحماية متكافئة.
- Clinic data keys منفصلة عن signing/identity keys وbackup keys وlicense issuer signing keys.
- **مفتاح إصدار الرخص التجاري الخاص** يبقى فقط بأداة خارج التطبيق في بيئة حماية/توقيع؛ التطبيق يحتوي public verification key.
- الاحتفاظ بـRecovery Kit محمية خارج الأجهزة؛ اختبار نقل هوية Owner دون عمل «backdoor» مطور.

## 6. ترخيص منتج قابل للترقية دون فقد بيانات

### 6.1 Payload الترخيص

```json
{
  "format": 1,
  "license_id": "uuid",
  "clinic_id": "uuid",
  "revision": 4,
  "plan": "dental_clinic",
  "max_active_users": 3,
  "max_registered_devices": 3,
  "max_doctors": 1,
  "enabled_modules": ["core", "dental", "billing"],
  "valid_from": "2026-11-07",
  "valid_until": null,
  "issuer_key_id": "key-id",
  "signed_claims": "signature over canonical bytes"
}
```

- لا تخزّن حداً ثابتاً داخل الكود للأطباء/المحاسبين؛ العدد من certificate + local consumption ledger.
- تعداد المستخدمين **النشطين** يختلف عن الأجهزة **المسجلة** والأطباء **النشطين**؛ يجب تعريف متى يُحرر المقعد عند الإيقاف.
- إضافة محاسب: Request Upgrade → license revision signed → Install → validate issuer and clinic → update entitlements → create restricted account → optional new device pairing. `patients` و`clinical_*` لا تتغير.
- Upgrade ترفض رخصة revision أقل أو license clinic غير مطابقة. عدم القدرة على تواصل Online يعني لا يمكن ضمان منع كل نوع من ترخيص مقلد/ساعة معيبة/تلاعب جهاز؛ نستخدم defense in depth وفحص دورات التفعيل.
- إذا انتهى الترخيص، يتيح Safe Records Access/Export/Restore policy دون إتلاف PHI أو محاسبة منشأة.
- Transfer seat بعملية معتمدة، تُبطل هوية الجهاز القديم عند عودته Online؛ تبقى ثغرة نافذة Offline موثقة.

## 7. تصنيف البيانات والسجلات

- `Public` أسماء وحدات/مكتبات؛ `Internal` تشغيل/مؤشرات؛ `Sensitive` معلومات مالية خاصة؛ `Clinical PHI` بيانات حساسة.
- أي analytics افتراضي محلي، وTelemetry خارجي opt-in وبأحداث مجردة لا تحتوي PHI أو أسماء مرضى.
- Audit events سلسلة تتبع مع منع حذف صامت وحماية ضد التلاعب (hash chaining / signed checkpoints)، وليس log قابل للتعديل من السكرتيرة.
- تصدير أو طباعة PHI يتطلب permission مخصص وسجلاً سبب/وقت/جهة؛ إخفاء حقول حسب الدور.
- Support mode لا يفتح ملف عيادة عن بعد دون تصريح مؤقت مرئي ومسجل؛ لا «admin كلمة مرور سرية».

## 8. أمان التخزين والاتصال

- `sqlite3mc` مع Drift NativeDatabase، مفتاح قبل أي Query، تحقق Runtime أن محرك التشفير متاح، Fail-Closed إذا غير متاح.
- الملفات encrypt-at-rest؛ تخزين thumbnails حساس مثل الأصل.
- قناة شبكة مصادقة للطرفين، تشفير، nonce، freshness، replay detection، rate limits، size limits.
- فحص كل مدخل واستيراد ملفات DICOM/PDF/Excel ضد malicious payload/path traversal/zip bombs.
- منع نسخ/فتح PHI من شاشة غير مصرح على مستوى app service. Android screenshots prevention للحقول شديدة الحساسية حسب سياسة وليس كضمان مطلق.

## 9. اختبارات أساسية

`SEC-001` استقبال يحاول استدعاء قراءة clinical_notes مباشرة فترفض؛ `SEC-002` سرقة SQLite أو attachments لا تظهر plaintext؛ `SEC-003` جهاز Peer مجهول يفشل handshake؛ `SEC-004` replay Policy أقدم لا يوسع الصلاحية؛ `SEC-005` نسخة APK على جهاز جديد لا تحمل الترخيص وحدها؛ `SEC-006` فقد device owner وتفعيل Recovery Kit؛ `SEC-007` رخصة clinic A لا تعمل مع clinic B؛ `SEC-008` نسخ احتياطية لا تُفتح بلا مفتاح؛ `SEC-009` إيقاف مستخدم/جهاز وتحقق TTL أثناء Offline؛ `SEC-010` لا PHI في logs.
