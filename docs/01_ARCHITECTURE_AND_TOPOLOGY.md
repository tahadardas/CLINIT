# 01 — معمارية التطبيق والطوبولوجيا

## 1. مبادئ لا تقبل التفاوض

1. Flutter Desktop/Android، قاعدة كود مشتركة، وحزم Domain مستقلة.
2. بيانات كل جهاز تُقرأ من **قاعدة محلية مشفرة**؛ لا انتظار طلب HTTP عند فتح ملف موجود.
3. لا Node.js ولا خادم مستقل إلزامي. المنسق **دور ضمن نفس التطبيق** وبديله وفق سياسات موثقة.
4. لا P2P ساذجة لكل العمليات: بعض الأشياء Local Draft، وبعضها تحتاج **قراراً متسلسلاً** من منسق.
5. الطبيب هو **مالك الصلاحية** عبر مفتاح إداري موثق؛ المنسق ليس بالضرورة جهاز الطبيب ولا يمتلك ملكية.
6. العميل المستهدف عيادة واحدة على شبكة محلية أولاً، وتعدد الفروع/الشبكات والسحابة لاحقاً دون وعد بمزامنة لحظية خارج LAN.
7. التثبيت والمعمارية يعملان دون شبكة أو إنترنت على جهاز واحد؛ فقط الخدمات السحابية والتفعيل Online تستهلك الإنترنت.

## 2. المخطط المنطقي

```text
+---------------------- LAN / Wi-Fi / Ethernet -----------------------------+
| Android (Doctor)           Android (Reception)       Windows (optional) |
|  Flutter UI                  Flutter UI                 Flutter UI       |
|  Domain/Permissions          Domain/Permissions         Domain         |
|  Drift+SQLiteMC             Drift+SQLiteMC             Drift+SQLiteMC  |
|  Secure KeyStore             Secure KeyStore            TPM/DPAPI       |
|  Sync+Outbox                 Sync+Outbox                Sync+Outbox    |
|    <--------- encrypted authenticated peer communication ----------->   |
|                   Elected/assigned coordinator role                       |
+---------------------------------------------------------------------------+
          Optional INTERNET (never mandatory for local clinic)
            |                                         |
  Google Drive encrypted backups       Future VPS sync gateway/licensing
```

## 3. طبقات التطبيق

- **Presentation:** Design tokens, responsive layouts, Riverpod view models, keyboard/touch interactions.
- **Application services:** Use cases، مدقق صلاحيات، سيناريوهات المستخدم، المزامنة، التدقيق، إدارة الترخيص.
- **Domain:** Entities, Value Objects, State Machines, typed errors, business invariants (لا استيراد Flutter widgets).
- **Persistence:** Drift DAOs، migrations، per-device encrypted SQLite، FTS5، Outbox/Inbox.
- **Transport:** Bonsoir/mDNS، QR fallback، WS أو framed secure channels، framing/replay protection، attachments streaming.
- **Platform:** Android Keystore/NSD/scheduler، Windows CNG/DPAPI/installer، الكاميرا والطباعة والملفات.
- **Backup/License:** بنية مستقلة بحواجز أمان واضحة.

**ممنوع:** وضع SQL مباشرة داخل Widget، توزيع صلاحيات في UI فقط، جعل معاملات مالية تعتمد على optimistic UI دون اعتماد، نسخ SQLite عبر شبكة ملفات مشتركة.

## 4. أوضاع تشغيل العيادة

| Mode | الأجهزة | المنسق | اتصال Internet | سلوك البيانات |
|---|---|---|---|---|
| Solo | 1 | الجهاز نفسه | لا | محلي مع تشفير ونسخ احتياطي اختياري |
| LAN small | 2–5 | أحد الأجهزة الموثوقة عند تشغيله | لا | مزامنة فورية عند الاتصال |
| LAN center | 5+ | يفضل Windows ثابت التشغيل، **داخل التطبيق** | لا | تنسيق موحد + Peer caches |
| Hybrid future | عدة شبكات | Gateway/Coordinator مطور مستقل | اختياري | مواصفات Protocol نفسها، تسوية عبر WAN عند الاتصال |

### 4.1 المنسق ودوره

- اختيار الجهاز المفضل بمعرف موثق من المالك. وجود الجهاز ليس شرطاً لاستخدام *كل* الوظائف محلياً.
- إذا اختفى المنسق، عمليات كتابة ملاحظة/مسودة محلية تستمر حسب policy؛ الحجز النهائي والدفع والتحويلات والحقوق الإدارية تبقى Pending حتى يُستعاد منسق موثوق.
- يمكن اعتماد failover فقط ببروتوكول epoch/quorum/lease يضمن عدم وجود منسقين يثبتان نفس الماليات؛ إذا تعذر إثبات انفراد السلطة، **fail closed** للمعاملات المشتركة.
- كل Commit يحمل `coordinator_epoch`, `commit_sequence`, توقيع/إثباتاً وإقراراً. لا نقبل إدخالاً قديماً يناقض تسلسلاً أحدث.
- دعم Windows powered-on كمنسق اختياري هو تحسين للموثوقية، وليس شرط بيع أو تشغيل.

## 5. حالات الاتصال (مصوفة تشغيل)

| العمل | جهاز غير متصل محلياً | متصل بلا منسق | منسق متاح |
|---|---|---|---|
| فتح مريض مخزن ومصرّح | نعم ضمن صلاحية/TTL | نعم | نعم |
| إدخال مسودة ملاحظة | نعم، Pending | نعم، Pending | نعم، Commit عند الاعتماد |
| تعديل سجل طبي معتمد | تصحيح Pending دون إلغاء الأصل | Pending | اعتماد تصحيح بمراجعة/نسخة |
| إنشاء موعد نهائي | طلب Pending فقط | Pending | يُقبل أو يرفض بسبب تعارض |
| قبض نهائي/فاتورة مرحّلة | إيصال مؤقت غير معتمد فقط إذا فعّل المالك السياسة | Pending | اعتماد idempotent |
| تغيير صلاحيات/ترخيص | لا (طلب مؤجل) | لا (طلب مؤجل) | بعد توقيع المالك وفحص revision |
| إضافة بيانات حساسة من جهاز استقبال | فقط الصلاحيات المعروفة والنطاق المحلي | نفس الشيء | نفس الشيء |
| نسخ احتياطي | snapshot محلي مع وصف حالة sync | نعم | النسخة المعتمدة + حالة commit |

**المبدأ:** لا يُعرض Pending مالياً أو سريرياً كأنه Committed. واجهة المستخدم تظهر الحالة والسبب وزر إعادة المزامنة.

## 6. نموذج تعدد العيادات

- كل إنشاء عيادة يملك clinic_id + master clinic recovery identity + encryption keys + license certificate.
- يجب ألا تتشارك مفاتيح قواعد بين عيادتين أو بين جهازين دون غلاف مفاتيح منفصل.
- عند استخدام نفس الجهاز لعدة عيادات، لكل عيادة مساحة قاعدة/ملفات/سياق مستخدم مع Session isolation والتبديل بعد إغلاق جلسة سابقة.
- لا دمج سجلات مرضى بين مؤسستين تلقائياً؛ نقل ملفات بإذن وتصدير مُراجع.

## 7. تحديثات وموافقات الإصدار

- كل بناء يحمل `app_version, db_schema_version, sync_protocol_min/max, module_versions, license_format_version`.
- في Network handshake يقارن الطرفان النسخ قبل تبادل البيانات.
- Migrations تطبيقية وموثقة: `prepare -> backup -> migrate -> integrity check -> activate`.
- لا تنشيط schema أحدث مع Peer يكتب بنسخة أقدم غير متوافقة.
- تحديثات الموديولات/الشاشات لا تتطلب تغيير ملكية بيانات العيادة؛ الإصدارات القديمة للزيارات تحفظ schema_id/version.

## 8. ملفات المشروع المطلوبة

```text
clinic-platform/
  apps/clinic_app/                  Flutter Windows/Android
  packages/
    clinic_core/                   errors, ids, policies, domain
    clinic_database/               Drift schema, migrations, encrypted executor
    clinic_security/               crypto, identities, secure storage
    clinic_permissions/            policies, scoped access, enforcement
    clinic_licensing/              signed entitlement verifier
    clinic_network/                pairing, discovery, transport
    clinic_sync/                   outbox, inbox, coordinator, conflicts
    clinic_backup/                 snapshot, encrypted archive, Drive
    clinic_ui/                     theme, common widgets, accessibility
    clinic_smart_input/            forms, history, autocomplete
    clinic_printing/               PDF, printable templates
    patients/ appointments/ clinical_records/ dental_chart/
    billing/ inventory/ reports/ specialty_sdk/
  tools/license_issuer/            offline signer, PRIVATE KEY NEVER IN APP
  integration_tests/              Windows/Android/LAN fault injection
  docs/                            SRS and Architecture Decisions
```

## 9. قيود واقعية يجب عدم إخفائها

- Android قد يوقف الشبكة والخدمات عند إغلاق التطبيق/توفير الطاقة؛ لا ادعاء تزامن غير مشروط 24/7 على جهاز نائم.
- mDNS قد يفشل عند عزل العملاء أو اختلاف VLAN؛ يجب QR/manual fallback.
- لا ضمان إلغاء فوري لصلاحية جهاز غير متصل وكان لديه بيانات مخزنة؛ تقييد البيانات/TTL هو التعويض الأمني.
- اختبار استهلاك الذاكرة على أجهزة متوسطة السعر إلزامي؛ لا يُحمَّل كل جدول وكل أشعة دفعة واحدة.
