# 11 — القرارات النهائية، القرارات الافتراضية، Backlog مؤجل دون حذف

## 1. قرارات المنتج المعتمدة نهائياً في هذا الخط الأساسي

| Decision | Status | Meaning |
|---|---|---|
| DEC-001 | ACCEPTED | المنتج تجاري متعدد العملاء، وليس برنامجاً مخصصاً لطبيب واحد |
| DEC-002 | ACCEPTED | الأسنان أولاً، النواة العامة قابلة لعدة اختصاصات |
| DEC-003 | ACCEPTED | Flutter/Dart Windows + Android أساسي |
| DEC-004 | ACCEPTED | لا Node.js، لا خادم مستقل إجباري، لا إنترنت دائم محلياً |
| DEC-005 | ACCEPTED | SQLite مشفرة لكل جهاز، LAN discovery/sync | 
| DEC-006 | ACCEPTED | الطبيب المالك يتحكم بحقوق كل مستخدم وجهاز وحقل وشاشة |
| DEC-007 | ACCEPTED | رخصة تجارية قابلة للترقية بعد بيع أول نسخة، مستقلة عن بيانات المرضى |
| DEC-008 | ACCEPTED | كل النسخ الاحتياطية مضغوطة ومشفرة؛ Google Drive اختياري |
| DEC-009 | ACCEPTED | إدخال سريع/يتعلم من قيم تاريخية دون تشخيص ذاتي أو كشف PHI |
| DEC-010 | ACCEPTED | Medical Premium sidebar البترولي `#164E63` وخلفية فاتحة `#F5F8FA` وتركواز `#0F766E` |
| DEC-011 | ACCEPTED | RTL عربية كاملة وأرقام إنكليزية |
| DEC-012 | ACCEPTED | VPS لاحقاً خيار، لا شرط MVP |

## 2. افتراضات تنفيذية محسوبة — لا تعطل الشروع

| Assumption ID | الافتراض الآمن الحالي | متى يُراجع |
|---|---|---|
| ASM-001 | Coordinator واحد معروف في Phase 0/1 والعمليات الحرجة Pending عند غيابه | عند اكتساب دليل قوي لانتخاب آمن |
| ASM-002 | بيانات الموظفين المفوضين تُستنسخ **بالحد الأدنى** لا قاعدة طبية كاملة | بناء Permission model في DB |
| ASM-003 | backup يومي افتراضياً + نسخ قبل Migrations، وOwner يحفظ recovery kit | قبل إطلاق بيانات حقيقية |
| ASM-004 | Clinic واحد لكل مساحة قاعدة محلية، مع إمكانية فصل أكثر من Clinic على الجهاز | عند احتياج multi-clinic فعلي |
| ASM-005 | ترخيص seats وأطباء ووحدات، وتفعيل offline QR | قبل اختيار سياسة التسعير النهائية |
| ASM-006 | أسعار/ضرائب/عملات قابلة للتهيئة حسب السوق؛ لا فرض تشريع دولة بعينها | قبل البيع لأول بلد |
| ASM-007 | تقويم مفتوح المصدر أولاً مع تجربة 2–10 أطباء و20 كرسي/غرفة | Spike الجدولة |
| ASM-008 | مخطط Dental 2D قبل أي 3D | مراجعة طبيب/اختبار استخدام |
| ASM-009 | لا ذكاء اصطناعي طبي آلي في النسخة الأولى | أي تغيير غرض طبي/قانوني |

## 3. فهرس المتطلبات المؤجلة المخطط لها (P2)

**P2 لا تعني dropped.** كل متطلب يبقى في `requirements_catalog.json`/`requirements_progress.json` مع الحالة Planned، وينفذ في مرحلة Growth أو Future حسب المجال:

- Periodontal full chart، orthodontics، implants، dental labs، inventory، doctor commissions، advanced cash sessions، multi-branch.
- Other specialty modules (cardiology/ophthalmology/gynecology/pediatrics/etc.) built via SDK.
- DICOM PACS, FHIR integration, insurance claims, patient mobile portal, appointment notifications عبر مزود خارجي عند موافقة العميل.
- VPS gateway optional, WAN/hybrid sync, encrypted cross-site replication, remote observability privacy-safe.
- Incremental backup encryption with full snapshot periodically, more storage providers.
- Advanced Analytics/KPIs if role authorized, export interoperability/HL7-specific mappings.

## 4. الفجوات التي تحتاج مراجعة لاحقة دون سؤال يوقف التنفيذ

| Open issue | Default for now | Decision evidence |
|---|---|---|
| العلامة التجارية واسم المنتج | `Clinic Platform` placeholder | موافقة المستخدم على اسم تجاري قبل نشر MVP |
| الحد الأدنى لإصدارات Android/Windows | مصفوفة تعتمد بعد PoC على جهازين فعليين | `hardware_compatibility.md` |
| سوق البيع الأول | تخزين قانوني قابل للتخصيص، لا فرض قانون بلد | `country_compliance_checklist.md` |
| مستويات تجديد الرخص وتفاصيل الأسعار | حقل `valid_until` يدعم دائم/مدة؛ لا سعر hardcoded | نموذج مبيعات تجاري |
| صاحب مفاتيح Recovery Kit البديلة | Owner-managed offline recovery فقط | اختبار Legal & Owner recovery |
| صيغة/أجهزة DICOM المتوافقة | الملفات JPEG/PNG/PDF أساسية، DICOM adapter مؤجل | عينات بيانات غير سريرية ومراجعة الترخيص |
| عدد فروع المركز الكبير | Schema يدعمه، UI متعدد الفروع P2 | اختبار العميل المؤسسي |
| تسوية المالية الدقيقة بحسب البلد | مبالغ/قيود قابلة للتكوين مع السجلات المدققة | مراجعة محاسب حسب التشريع |
| الطابعات الحرارية | PDF/A4 أولاً؛ حرارية حسب plugin hardware test | طابعة اختبارية فعلية |
| مستوى اعتماد التوقيع الإلكتروني | موافقة مؤرخة مع سند، ولا ادعاء توقيع قانوني معتمد عالمياً | القانون المحلي والسوق المستهدف |

## 5. قواعد حل التعارضات

1. إذا تعارض طلب جديد مع قرار معتمد، سجّل `CHANGE_REQUEST.md` مع السبب والأثر والبدائل قبل التغيير.
2. إذا اختيرت مكتبة لا تدعم Windows/Android، استخدم Adapter بديل مع PoC ولا تلغ الميزة.
3. إذا تعارض السرعة مع سلامة PHI/المال، الأمان والاتساق أولوية؛ يجوز UI Optimistic فقط مع حالة Pending غير مضللة.
4. إذا لم تكف المرحلة الحالية للتنفيذ، اكتب `Deferred` في تقدم المتطلبات دون حذفها.
5. نهاية كل مرحلة يجب أن تذكر المتطلبات غير المنفذة صراحة، وليس «كل شيء مكتمل».
