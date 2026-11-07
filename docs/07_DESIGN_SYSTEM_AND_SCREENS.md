# 07 — هوية Medical Premium، خرائط الشاشات، الإدخال الذكي

## 1. هوية معتمدة — لا تغيير دون Change Request

العميل يستعمل البرنامج ساعات طويلة، ويجب الجمع بين الجمالية وكثافة معلومات عملية. **القائمة اليمنى بترولية غامقة، والمحتوى فاتح، والتركيز تركوازي، RTL كامل والأرقام إنكليزية.** لا تعطيل وظائف لأجل الزخرفة.

| Design token | Light | Dark (مسودة تخضع لاختبار التباين) | Usage |
|---|---|---|---|
| `brand.sidebar` | `#164E63` | `#102F3B` | Sidebar |
| `brand.primary` | `#0F766E` | `#35B1A3` | Primary button/selection |
| `surface.canvas` | `#F5F8FA` | `#101923` | الخلفية |
| `surface.card` | `#FFFFFF` | `#1B2732` | بطاقات/جداول |
| `text.primary` | `#1E293B` | `#EDF4F7` | النص الأساسي |
| `border.default` | `#DCE5E9` | `#35424D` | فواصل |
| `selection.soft` | `#E7F5F3` | `#193B3E` | اختيار/تركيز |
| `status.error` | Semantic token tested | Semantic token tested | تحذير/خطأ لا يتعارض مع Dental legend |
| `status.success` | Semantic token tested | Semantic token tested | حفظ/نجاح |

**الخط:** IBM Plex Sans Arabic أو خط عربي متاح تجارياً مع تدقيق الترخيص. الحجم Body 15–16، Header 22–24، جدول Windows 14–15، مساعد 12–13، مع Text scaling. أرقام عربية هندية غير مقبولة في العرض؛ 0-9 دائماً. أرقام الهواتف وMRN تبقى LTR حتى داخل نص RTL.

## 2. قواعد تخطيط Responsive

- Breakpoints *نقاط بدء اختبار* حسب عرض نافذة التطبيق لا الجهاز: `<600`: single column؛ `600–1023`: tablet split optional؛ `>=1024`: desktop 2–3 panes. تُعدّل بعد اختبار actual screen real estate.
- Windows: Sidebar rechts قابلة للطي، Header/search/actions، جداول كثيفة مدروسة، اختصارات، dialogs غير محجوبة، تعدد tabs/screens.
- Android Tablet: side navigation متكيف، touch targets ≥ 44–48dp، pane قابل للطي، chart كامل الشاشة عند الحاجة، keyboard-aware layout.
- Android phone: حالة supported minimal tasks (مواعيد/ملف/ملاحظات) إن تقرر دعمها؛ لا تحشر 32 سناً في عرض 360px بلا zoom/pan.
- كل UI يعكس permission filtering؛ State `Offline`, `Pending`, `Synced`, `Conflict`, `Read Only`, `License Upgrade Needed` ظاهر ومستقل عن لون فقط.
- مكونات مشتركة: `ClinicScaffold`, `Sidebar`, `TopSearch`, `StatusChip`, `DataGrid`, `SmartTextField`, `SmartSelect`, `FormSection`, `DentalSurfacePicker`, `ConfirmDialog`, `SaveIndicator`, `SyncStatus`, `ErrorBoundary`, `EmptyState`.

## 3. خريطة الواجهات الرئيسية

| Route concept | شاشة | الحد الأدنى | اختلاف الدور |
|---|---|---|---|
| `/onboarding` | First Run Wizard | إنشاء/انضمام/لغة/مالك/نسخ/ترخيص/Recovery | مالك فقط |
| `/login` | الدخول | مستخدم/قفل/تبديل حساب/حالة جهاز | كل مستخدم مرخص |
| `/dashboard` | لوحة الدور | مواعيد اليوم/انتظار/إشعارات/مهام، بطاقات قابلة للترتيب | الطبيب يرى سريرياً، استقبال مواعيد، محاسب أموال |
| `/patients` | دليل المرضى | بحث عربي/هاتف/رقم، قائمة paginated، إضافة/كشف تكرار | إخفاء أعمدة غير مصرحة |
| `/patients/:id` | ملف مريض | ملخص/زيارات/مواعيد/تشخيصات/أشعة/مالية/موافقات | Tabs متاحة حسب role |
| `/schedule` | التقويم | يوم/أسبوع/شهر، طبيب/غرفة/كرسي، drag/drop مدقق | حسب حجز/عرض |
| `/queue` | الانتظار | وصول/دخل/خرج/مناداة/مهام | استقبال/طبيب |
| `/encounters/:id` | زيارة طبية | ملاحظة/تشخيص/إجراء/وصفة/مرفقات/اعتماد | طبيب/مساعد مفوض |
| `/dental/:patientId` | الأسنان | Odontogram/أسطح/خطة/تاريخ/أشعة | أطباء معتمدون |
| `/billing` | الفواتير | فواتير، دفعات، رصيد، تخفيض، طباعة | منع نسب الأرباح عن استقبال |
| `/reports` | التقارير | فلاتر → معاينة → طباعة/Excel/PDF، مراجعة صلاحيات | مقيدة لكل تقرير |
| `/users` | مستخدمون | حسابات، أدوار، صلاحيات فردية، جهاز/حقل/نطاق | مالك/مفوض |
| `/devices` | أجهزة العيادة | اكتشاف/اقتران/إلغاء/آخر اتصال/حالة الترخيص | مالك |
| `/license` | الترخيص | استحقاقات/طلب ترقية/QR وتفعيل/نقل جهاز | مالك |
| `/sync` | حالة المزامنة | peers, outbox, conflicts, checkpoints, retry | مالك/مشرف مخول |
| `/backup` | النسخ | ربط Drive، ضغط/تشفير، الجدولة، آخر نجاح، استعادة آمنة | مالك |
| `/settings` | الإعدادات | علامة تجارية/عملة/فروع/خط/ثيم/طباعة/خصوصية | ما يسمح به الدور |
| `/modules` | الاختصاصات | عرض الوحدات والمفعّل/غير المفعّل والنسخ | مالك/مشرف |
| `/support` | الدعم | تحديثات، نظام التشخيص، تصدير logs منقحة | المالك بعد الموافقة |

## 4. الشاشات الخمس المرجعية التي تُرسم قبل الباقي

**أ. First Run:** ترحيب مختصر → إنشاء/انضمام → بيانات منشأة → حساب مالك → Recovery Kit → License → Backup setup → اختبار شبكة. لا اختفاء للخطأ أو تجاوز قفل مفتاح الاسترداد دون تأكيد مستقل.

**ب. Dashboard:** يختلف لكل دور؛ بطاقات صغيرة مفيدة، ليس رسوم بيانية لمجرد الزينة. الأقسام: حالتي اليوم، مواعيد قادمة، انتظار، تنبيه حساسية، آخر نسخة احتياطية، مزامنة، فواتير غير مكتملة ضمن صلاحية.

**ج. ملف المريض:** Header ثابت يعرض الاسم ورقم الملف والتنبيهات ذات الأولوية، tabs منظمة، بيانات الاتصال منفصلة عن السريري/المالي، Actions عليا حفظ/زيارة/موعد/طباعة وفق role.

**د. مخطط الأسنان:** مركز واسع مخصص 2D chart، على اليمين ملخص المريض، وعلى اليسار اللوحة الجانبية لتفاصيل السن؛ على التابلت لوحات details قابلة للطي.

**هـ. جدول المواعيد:** Filter حسب الطبيب/الكرسي/الغرفة، اختصارات، لون status، تحذيرات التعارض وصراحة pending أو committed.

## 5. تصميم نموذج الصلاحيات لمالك العيادة

- قائمة مستخدمين على اليمين؛ التفاصيل على اليسار/الوسط.
- tabs: `الشاشات`, `الإجراءات`, `الحقول`, `المرضى/الفروع`, `الأجهزة`, `السجل`.
- Matrix لكل شاشة: عرض/إضافة/تعديل/إلغاء/اعتماد/طباعة/تصدير؛ زر `نسخ من دور` + `استثناءات` + `معاينة واجهة هذا المستخدم`.
- أي تعديل حساس يظهر مقارنة Before/After، سبب وموافقة المالك، وحالة نشر `N of M devices acknowledged`.
- توضيح صريح أن الأجهزة المنفصلة لن تُحدّث فوراً وأن Access TTL محدود.

## 6. محرك الإدخال الذكي — Smart Clinical Input

### 6.1 أنواع الحقول

- Single select, Radio, Segmented, Multi-select with search, Autocomplete, Date/time, Numeric, Money, Yes/No/Unknown, ICD/local coded field, Tooth selector, Surface selector, Text/snippet, File/Image, Signature.
- InputMode بحسب نوع الحقل: الهاتف→numeric tel keyboard؛ مبلغ→decimal controlled؛ الزيارات→Clinical specific templates.
- Mandatory/Conditional/Hidden fields وفق Form Rule Engine ومراجعة نسخة القالب القديمة؛ `conditional visible != data deletion`.

### 6.2 تعلم الاقتراحات

```text
suggestion_score = weighted(
  user_pin, specialty_relevance, field_context, frequency_decay,
  recent_use, prefix_match, arabic_normalized_match
)
```

هذه معادلة ترتيب وليست تشخيصاً طبياً. آخر اختيار لا يُملأ آلياً في حقل خطير مثل الحساسية/الأدوية. أفضلية القيم تتغير لكل مستخدم، ويمكن للمالك تحديد القاموس الافتراضي. يحتفظ البرنامج بالتكرارات دون محتوى PHI غير لازم؛ لا يُعرض اقتراح مستمد من صلاحية أعلى لحساب أدنى.

- بحث عربي بعمود normalized منفصل؛ حافظ على الاسم الأصلي حتى مع `أحمد/احمد`, `إبراهيم/ابراهيم`، وأزل التشكيل لأغراض البحث فقط.
- 150–250ms debounce للبحث الكبير، أما lookup المحلي الصغير فلا ينبغي إضافة انتظار مفتعل.
- اختيار الاقتراح Enter، أسهم، click/touch؛ F4 يفتح القائمة حيث يوجد picker، Tab ينتقل حسب Focus traversal.
- زر اختيار منبثق (مثل عدسة/مسطرة) يعمل بطريقة موحدة عبر الشاشات عند وجود قائمة مرتبطة.
- Ctrl+S حفظ، Ctrl+F بحث، Ctrl+N جديد، Esc إغلاق، Shift+Tab عودة؛ مع اختبارات لضمان ألا يقفز Tab بشكل خاطئ.
- مسودة محفوظة محلياً مع `draft_status`, lastSavedAt, actor, ability to recover after crash.

### 6.3 قوالب قابلة لإعادة الاستخدام

- Templates per clinic/specialty/user; snippets text with placeholders and validation.
- مثال: قلع/علاج عصب/تنظيف/تاج؛ لا يضع افتراضات «كل القيم طبيعية» دون إدخال الطبيب.
- تحديث القوالب لا يغير سجلات قديمة؛ `form_revision` ثابت لكل Submission.

## 7. نماذج جداول وتقارير

- DataGrid Windows: virtualization، ترتيب وفلاتر، أعمدة قابلة لضبط العرض، مجموع/عدد عند الحاجة، Page size واضح، لا تحميل كل السجلات.
- PDF: Preview واضح وفيه Header/Date/Patient ID/Footer/Page number، اتجاه RTL وجداول محاذاة مستقيمة وقيم مالية Decimal.
- توافق طابعات Windows/Android ذات إمكانية الطباعة؛ تختبر طابعة A4 وحرارية فقط إذا اشتراها العميل، لا نفترض توافر كل درايفرات الأجهزة.
- Errors: رسالة معنى واضح، كود تتبع بلا PHI، خيار إعادة المحاولة عند العملية idempotent فقط، عدم إعادة دفع من دون فحص الحالة.

## 8. WCAG وقيود التصميم

- تباين النص العادي ≥4.5:1، المحتوى الكبير/الأشكال المهمة ≥3:1 حيث ينطبق.
- الحالة لا توصل بلون وحده؛ نص/أيقونة/shape.
- شريط المهام والحقول قابلة للوصول بالكيبورد وكبير الخط، واختبارات screen reader.
- Focus outline مرئي؛ confirm actions destructive؛ لا رسوم متحركة مفرطة في شاشة طبية.
- Night mode يغيّر السطوح لا الدلالات الطبية القانونية أو تنبيهات الأخطار.

## 9. بيانات تصميم اختبارية

استخدم 100% بيانات وهمية بأسماء عربية عامة ولا تُضمن بيانات مرضى فعلية في repository أو screenshots؛ استخدم Fixtures بأرقام إنكليزية وأسماء اصطناعية.
