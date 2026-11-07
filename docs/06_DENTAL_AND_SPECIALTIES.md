# 06 — المواصفات السريرية لطب الأسنان ومحرك الاختصاصات

## 1. المبدأ السريري

التطبيق يدير السجلات ويعرضها؛ **لا** يقرر التشخيص أو العلاج نيابة عن الطبيب. القاموس السريري والإجراءات الطبية والخطط والنماذج تطلب مراجعة سريرية قبل أي استخدام حقيقي. كل إجراء موثق بفاعل/زمن/زيارة/حالة وتصحيح متسلسل.

## 2. FDI والتسنين

- الأسنان الدائمة: 11–18،21–28،31–38،41–48 (حسب ترتيب الفكين والعرض بالعربية).
- الأسنان اللبنية: 51–55،61–65،71–75،81–85.
- مرحلة مختلطة: قد تظهر الأسنان الدائمة واللبنية في الوقت نفسه؛ لكل سن occurrence/episode عند الحاجة.
- لا نفترض وجود كل الأسنان أو شكلها الطبيعي؛ دعم ناقص التكوين/مفقود/مقلوع/غير بازغ/زرعة وبحث تاريخي.
- المخطط ثنائي الأبعاد تشريحياً قدر الإمكان، قابل للتكبير والضغط على Tooth + surfaces، مع Screenreader/accessibility hit targets.

## 3. الأسطح وحالات الأسنان

- الأسنان الخلفية: M Mesial، D Distal، B Buccal، L Lingual، P Palatal عند الأسنان العلوية، O Occlusal.
- الأسنان الأمامية: M/D وF Labial/Facial وL/P وI Incisal وفق السن.
- Field definitions تربط surface إلى tooth type، تمنع اختيار surface غير موجود في chart template.
- الحالات: caries, restoration composite/amalgam, crown, bridge abutment/pontic, endodontic, extraction, missing, implant, fissure sealant, fracture, unerupted، وغيرها بقاموس قابل للتوسعة.
- **الألوان حالة رسم فقط** لا مصدر الحقيقة؛ الواجهات تظهر Legend ثابتاً ورموزاً مع لون متعدد المعاني.

## 4. شاشة مخطط الأسنان

- Header: اسم/رقم المريض، الطبيب، الحساسية الحرجة، تاريخ الزيارة؛ لا تظهر أسرار غير مصرح بها.
- Center: chart دائم/لبني/مختلط، selection tool، multi select، zoom/pan، legend، filter by date/status.
- Right Panel RTL: ملخص المريض والأدوية/الحساسية حسب الصلاحيات.
- Left/Details pane: تاريخ السن، surfaces، findings، إجراءات، خطة، صورة أشعة، ملاحظات.
- Actions: تشخيص جديد، علاج مخطط، إجراء منفذ، تصحيح، صورة، إلغاء، طباعة ملخص.
- Search tooth by FDI input and key shortcuts؛ كل إجراء يطالب بزيارة/طبيب/إجراء/حالة وتاريخ عند الاعتماد.
- لا توليد Finding بمجرد تلوين السن؛ إنشاء كيان موثق أولاً ثم يعاد رسم chart.

## 5. سيناريوهات واجبة الدعم

1. مريض بالغ: فتح الملف → السن 26 → سطح O → تسوس موثق → خطة حشوة → كشف تكلفة → موافقة → إتمام الإجراء → تحديث السجل والمخطط والفاتورة.
2. طفل: فتح chart لبني واختيار السن 64، مع إمكانية mixed dentition؛ لا اعتبار طفل قيمة لحقل الجنس.
3. معالجة جذور متعددة جلسات: حالة plan item In Progress، توثيق visit 1/2 ثم completed.
4. قلع سن: يبقى التاريخ السابق موجوداً، وتُعرض الحالة الحالية بعد القلع مع حدث مؤرخ، لا حذف سجل السن.
5. جسر يربط عدة أسنان: `procedure ↔ dental_procedure_teeth`, وليس خانة نصية واحدة للسن.
6. تصحيح تشخيص سابق: correction/amendment مع سبب والطبيب المؤهل.
7. اختلاف صورتين في تاريخين: فتح chart as-of date مع نتائج وتوثيق المقارنة.
8. طلب تاج إلى مخبر (Phase 3): shade/material/lab/due/status/cost.

## 6. وحدة قياسات اللثة (Phase 3)

- مواقع لكل سن تحددها مراجعة طبيب الأسنان (مثلاً ستة مواقع)، عمق جيب mm، recession mm، bleeding on probing، plaque، mobility، furcation حسب القاموس السريري.
- تاريخ قياسات ومقارنة قبل/بعد بصورة رسومية واضحة، وعدم توقع قياسات من لون السن.
- طباعة Periodontal Chart مع دلالات واضحة.

## 7. قوالب سريرية

- Dental Intake / Medical History / Emergency alert.
- Dental Exam, Endodontic, Extraction, Crown/Bridge, Root Canal, Implant Planning, Orthodontic Progress, Pediatric Dentistry.
- Consent by procedure مع إصدار/توقيع.
- Prescription templates قابلة للتخصيص، تأكيد الطبيب قبل إصدار الوصفة.
- لا تحمل القوالب افتراضياً عبارة «كل شيء طبيعي» عند غياب فحص؛ خيارات yes/no/unknown.

## 8. Specialty SDK

```text
SpecialtyModule {
  module_id, semantic_version, compatible_core_versions,
  dependency_modules[], declared_permissions[], clinical_resources[],
  form_definitions[], validation_rules[], report_definitions[],
  workflow_actions[], migration_plan[], license_entitlement,
  localized_labels[], signed_manifest
}
```

- `core` لا يعرف الأسنان كأعمدة في `patients`.
- وحدات الاختصاصات **مجمعة في Build موقّع**، وتفعّل بمفتاح ترخيص؛ القوالب والبيانات يمكن تنزيل تحديثاتها بعد التحقق من توقيعها. لا Dart code hot-loading غير موثق.
- الإصدار الأول يضع `specialty_sdk` بواجهات وعينات اختبارية، ويطبق Dental بالكامل.
- رؤية مستقبلية: طب قلب ECG/ضغط/أعراض، عيون حدة البصر/ضغط العين، نسائية سوابق حمل ومتابعة، جلدية صور/خرائط، أطفال نمو، عظمية حركية/صور؛ لا يتم ادعاء اعتماد سريري قبل تحقق المختصين.

## 9. تعريفات إجراءات قابلة للتسعير

- `procedure_catalog(code, localized_name, specialty, expected_duration, billable, requires_consent, tooth_count_rule, surface_rule)`.
- سعر عند المعالجة snapshots، وليس تعديل سعر العلاج السابق بتغيير الكتالوج.
- خصومات حسب صلاحية؛ لا يحق للمساعد حفظ إجراء طبي مكتمل دون صلاحية الطبيب.

## 10. اختبار سريري

`DEN-001` كل الأرقام FDI للسن الدائم/اللبني صحيحة وثابتة بعد تدوير/RTL؛ `DEN-002` لمس/قلم/فأرة يحدد سطحاً بلا لمس الجار؛ `DEN-003` history as-of date يرجع حالة صحيحة؛ `DEN-004` استخراج فاتورة من إجراء منفذ واحد لا من خطة غير منفذة؛ `DEN-005` إجراء متعدد الأسنان يرتبط بالجميع؛ `DEN-006` تعديل سجل موقع ينتج Amendment؛ `DEN-007` صلاحيات استقبال لا تسمح بتحميل الصور الطبية؛ `DEN-008` اختبارات أداء chart مع 1000 events مريض واحد دون تجميد.
