# 03 — بروتوكول LAN Sync وملحق الاعتماد والتعارض

## 1. النطاق والهدف

هذا بروتوكول تطبيق مخصص؛ **ليس** استنساخاً لسجلات SQLite ولا shared database ولا مجرد بث WebSocket. يجب أن يضمن عدم فقد صامت، عدم مضاعفة المعاملة المالية، عدم تزوير جهاز أو سياسة، عدم نقل بيانات لا يحق للمتلقي الاطلاع عليها، واستكمال العمل بعد الانقطاع.

## 2. الهوية والاقتران

1. عند إنشاء العيادة يُولد Clinic ID وهوية مالك ومفاتيح بيانات منفصلة؛ تحفظ المفاتيح في مخزن النظام الآمن حيث أمكن.
2. mDNS ينشر فقط `service_type`, `protocol_version`, `clinic_alias`, `ephemeral_endpoint` دون أسماء مرضى أو أسرار.
3. ينشئ العميل الجديد device key pair؛ يعرض QR يحوي public key وبصمة/رمز قصير مؤقت وnonce.
4. المالك يوافق على جهاز، دور، نطاق بيانات، seat/license، وتاريخ/أسباب الارتباط؛ يتم إنشاء Trust Certificate موقعة.
5. النقل يتم عبر TLS/تشفير مصادق وتوثيق طرفين مع ربط هوية الجهاز بالمفتاح العام وcertificate pinning أو بروتوكول مُراجع؛ اسم mDNS أو عنوان IP **ليس** ثقة.
6. أي اتصال مجهول أو إصبع بصمة خاطئ يُرفض قبل عرض بيانات.
7. آلية إعادة اقتران ونقل جهاز لا تستنسخ المفتاح الخاص من جهاز قديم ولا تفتح بيانات المريض لمجرد معرفة كلمة مرور المستخدم.

## 3. Envelope: قيود إلزامية

```json
{
  "protocol_version": 1,
  "message_type": "operation",
  "clinic_id": "uuid",
  "op_id": "uuid",
  "aggregate_type": "appointment",
  "aggregate_id": "uuid",
  "base_version": 12,
  "actor_user_id": "uuid",
  "origin_device_id": "uuid",
  "policy_version": 9,
  "schema_version": 3,
  "created_at_utc": "2026-11-07T00:00:00Z",
  "coordinator_epoch": 20,
  "payload_cipher_or_structured": "typed payload",
  "prev_commit_hash": "digest",
  "signature": "detached authenticated signature"
}
```

هذا مثال شكل فقط؛ يجب تحديد Canonical Serialization قبل توقيع payload؛ لا توقّع JSON حر قابل لتغيير ترتيب الحقول. يجب توثيق حجم الرسالة والنسخة والتحقق من schema قبل فكها. مفاتيح الأجهزة لا يُسمح باستخدامها خارج مجالها المصرح.

## 4. آلة حالات العملية

`CreatedLocal -> OutboxQueued -> Sent -> Received -> Validated -> Committed -> Applied -> Acked`

أو `Rejected / Conflict / NeedsCoordinator / ExpiredPolicy / Quarantined`.

**قاعدة ACID:** كتابة سجل Domain وOutbox داخل معاملة SQLite واحدة؛ وبعد الاستقبال، إضافة Inbox وApply وAck مع الحفاظ على idempotency في المعاملة المناسبة. التكرار المقصود بسبب الشبكة **لا** يُنتج أثرين.

## 5. أنواع العمليات وقواعد الاعتماد

| Aggregate | Local pending | Commit rule | Conflict resolution |
|---|---|---|---|
| User preferences | نعم | محلي + مشاركة اختيارية | آخر نسخة داخل نفس المستخدم وفق vector/version |
| Clinical draft | نعم | إنشاء مستقل مؤرخ | إذا ملاحظتان فاحتفظ بهما، لا تمحُ إحداهما |
| Signed clinical note | Amendment pending | موافقة مسجل/توقيع إصدار | لا Last-write-wins؛ Correction record |
| Appointment booking | نعم، غير نهائي | منسق يتحقق من تداخل الطبيب/الغرفة/الكرسي | رفض أو اقتراح موعد آخر |
| Payment | Pending غير نهائي | منسق + idempotency key + authoritative sequence | reject duplicate أو reconcile |
| Invoice finalization | Pending | منسق، رقم إصدار موحد، عدم تعديل صامت | إلغاء/تعديل مستندي |
| Role/permission policy | لا اعتماد Offline | توقيع مالك + revision أعلى + trusted coordinator | reject older version |
| Device/license seats | طلب اقتران فقط | موافقة المالك + تحقق شهادة الترخيص | reject if limit exceeded |
| Attachment | محلي + queue | ينقل chunks وفق ACL وبصمات | retry missing chunks, dedupe hash |

## 6. منسق دون خادم منفصل

- يحوي تطبيق كل جهاز حزمة Coordinator Service اختيارية.
- اختيار جهاز مفضل يقرره الطبيب، ويمكن Windows ثابت العمل ليكون المفضل.
- لا يعني «ربط جهازين» تلقائياً وجود ضمان خطي (linearizability) عند فقدان الشبكة؛ العمليات الحرجة تستخدم coordinator term/epoch and fencing token.
- Failover آلي **مسموح فقط** إذا توافر بروتوكول انتخاب موثوق يمنع split brain في cluster المعروف، وإلا تبقى العمليات الحساسة Pending حتى عودة الجهاز المفضل أو اعتماد إعادة انتخاب يدوي موثوق.
- لا تنفذ عملية دفع «نهائية» على جهازين مفصولين ثم يتم دمجها عشوائياً؛ هذه تجربة قبول فشل صريحة.
- في مرحلة أولى، يوصى بتعيين منسق واحد واضح/بديل يدوي مع التحقق من عدم وجود المنسق القديم؛ ذلك أبسط وأأمن من انتخاب غير مكتمل.

## 7. إدارة التغييرات والنسخ

- لكل Aggregate `row_version`، لكل Peer checkpoint، ولـCoordinator `epoch + sequence`.
- تزامن Delta وليس reload شامل؛ يدعم Catch-Up بعد أسابيع، مع Pagination/Batch Size/Backpressure.
- قبل إرسال معلومات حساسة: `Authorize(actor? receiving device/user context, record, fields, purpose)`؛ لا يُرسَل ما لا يجوز تخزينه.
- إبطال السياسة الأعلى يحجب نقل/فتح معلومات، ويصدر إجراءات تنظيف مخازن مشتقة على الجهاز حين يصل؛ البيانات الخارجة من جهاز سابق غير متصل لا يمكن سحبها مادياً.
- بروتوكول مصادقة handshake يتأكد من `min/max protocol`، `db_schema`, `clinic_id`, `license_revision`, `policy_version`.
- استعادة backup قديمة تخضع لفحص anti-rollback في policy/license وتحقق تفرد قاعدة سجل الالتزام؛ لا تستبدل قاعدة جديدة صامتاً.

## 8. نقل الأشعة والمرفقات

- File encryption عند التخزين، وChunked streaming عند النقل، مع per-chunk hash وfile SHA256 نهائي.
- لا عرض حجم الملف كله في RAM؛ chunk sizes يحددها اختبار الأداء (مثل 256KiB–1MiB كنقطة اختبار لا كالتزام نهائي).
- حالة نقل `queued/transferring/paused/verified/failed` مع progress.
- Prioritization: أحداث حجز/صلاحيات صغيرة قبل ملفات الأشعة الضخمة.
- التحميل الجزئي: metadata أولاً وthumbnail فقط للأجهزة المرخصة، والمحتوى الكامل بطلب مصرح عند الحاجة وفق سياسة offline caching.

## 9. سياسة الفشل والاستئناف

| الفشل | السلوك الإجباري |
|---|---|
| فقد Wi-Fi | استمرار قراءة المصرح به محلياً ومسودات Pending، حالة Offline ظاهرة |
| تطبيق توقف فجأة | Recovery من Outbox/Inbox/WAL دون تكرار العملية |
| جهاز يحمل ساعة خاطئة | لا يجعل UTC المحلي أساس تسلسل المعاملة؛ يستخدم commit sequence وإشعار فرق الوقت |
| جهاز قديم | compatibility gate قبل Sync، Read-only عند الحاجة |
| وصول عملية من جهاز ملغى | reject + audit، ولو كانت op id جديدة |
| إعادة إرسال قديمة | dedupe/op_id + epoch fencing + no downgrade |
| تعارض سريري | سجل Conflict واضح وتدخل مخوّل قبل اعتماد الحل |
| خطأ مرفق | إعادة طلب chunks وتحقق hash، وعدم إظهار ملف ناقص كأصل |
| فصل شبكة إلى مجموعتين | لا commit مالي مزدوج ولا حجز نهائي متضارب |

## 10. Observability آمنة

قياس latency P50/P95/P99، retries، حجم Outbox، عدد conflicts، آخر checkpoint، version skew، انتقالات coordinator، عدد rejected ops، مع `correlation_id`. يمنع تسجيل محتوى PHI في Logs العامة. صلاحية الاطلاع على سجل مزامنة التفاصيل الإدارية للمالك/الدعم بموافقة.

## 11. اختبار عقد البروتوكول

- `SYNC-001` قران أجهزة Android↔Windows مع PINning والتحقق من QR.
- `SYNC-002` بث 1000 عملية مع إعادة/ترتيب/فقد رسائل؛ نتيجة واحدة لكل `op_id`.
- `SYNC-003` فصل الجهازين وقت حجز نفس الكرسي ثم إعادة الاتصال؛ عقد نهائي واحد، الآخر تعارض.
- `SYNC-004` اختبار الدفع المكرر بين نسختين، وتوقف المنسق فور الاستلام وقبل ACK؛ لا مضاعفة.
- `SYNC-005` إلغاء صلاحية طبيب/سكرتيرة ثم إرسال عملية من جهاز بPolicy قديم؛ تُرفض.
- `SYNC-006` محاولة جهاز مجهول مسح/إرسال/سحب ملفات؛ ترفض كل العملية.
- `SYNC-007` نقل مرفق كبير، فصل وإعادة اتصال، checksum مطابق.
- `SYNC-008` انهيار جهاز مالك واستعادة policy وtrust دون قبول admin forging.
- `SYNC-009` إعادة نسخة قديمة على جهاز ثالث ومحاولة sync؛ anti-rollback/dedup يعمل.
- `SYNC-010` Android background kill لا ينتج فقد صامت، ولا وعد بمزامنة فورية حتى يعود التطبيق.
