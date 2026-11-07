# تعليمات ملزمة لأي وكيل برمجة داخل هذا المستودع

أنت تنفذ **منتجاً طبياً تجارياً حساساً**، لا مجرد Demo. اقرأ `README.md` و**جميع** الملفات من `docs/00_MASTER_SRS.md` إلى `docs/14_CHANGE_REQUEST_TEMPLATE.md` قبل تعديل أي كود. أنجز تقرير فجوات يربط ما هو موجود بما هو مطلوب، ثم نفذ بالتدريج وفق `docs/09_DELIVERY_PLAN.md`.

## قيود MUST

1. **لا تحذف أو تُسقط متطلباً** لأنه صعب أو مؤجل. وثّق حالته/سبب التأجيل في `schemas/requirements_progress.json`.
2. **لا تمسح كوداً موجوداً أو بيانات أو migrations** دون تفويض صريح؛ تفقد الملفات والخدمات والتاريخ، واستخدم git branch/commit أولاً. إن كان المستودع فارغاً ابنِ Scaffold جديداً.
3. استعمل Flutter+Dart Windows+Android، SQLite encrypted per-device، LAN direct sync، **دون Node.js أو خادم إلزامي**.
4. الطبيب Owner ذو سيطرة Admin على permissions/devices/fields/scopes، لكن Coordinator مجرد دور تقني لا يمتلك امتيازات مالك.
5. لا تمرر عمليات مالية/حجوزات متعارضة على أنها committed أثناء انقسام الشبكة؛ pending + conflict handling.
6. صلاحيات التطبيق تُنفذ عند DAO/use cases/transport/export/print، وليس في إخفاء UI فقط.
7. Backup لأي نسخة: snapshot صحيح + ضغط + تشفير قبل Local/Drive، وإثبات Restore. لا تفتح ملفات Google Drive أو أسرار على حساب المطور.
8. المفاتيح الخاصة لترخيص البرنامج لا توضع في تطبيق العميل أو المستودع؛ برنامج License Issuer مستقل.
9. لا بيانات مرضى حقيقية في Test Fixtures أو Git أو Logs؛ استخدم بيانات وهمية.
10. عند تعديل schema: migration ذات إصدار واختبار استعادة وتحقيق، لا `DROP` أو reset غير مصرح.
11. تذكر تصميم Medical Premium: قائمة يمين بترولية `#164E63`، تركواز `#0F766E`، Canvas `#F5F8FA`، Card أبيض `#FFFFFF`، نص `#1E293B`؛ RTL والأرقام 0-9.
12. لا تجعل تخصص الأسنان يلوّث schema core؛ وحدة Dental منفصلة مع Specialty SDK.
13. لا تعتمد مكتبة مدفوعة/AGPL أو غير متوافقة مع Android+Windows دون License Audit والتبرير.
14. لا تدّع اكتمال أي متطلب دون اختبار مقبول ودليل Build/bench/functional.

## دورة كل مهمة

**Read → Inventory → Plan linked to IDs → Implement smallest complete vertical slice → Unit/Integration tests → Windows/Android smoke → Update progress → Report gaps.**

- قبل الكود: اعرض IDs المستهدفة، التبعيات، حدود التعديل، مخاطر البيانات.
- أثناء الكود: اجعل العمل واضحاً قابلاً للتشغيل، لا ملفات placeholder وهمية أو TODOs مخفية في مسارات أساسية.
- بعد الكود: شغّل `python tools/validate_srs.py` وأدوات التحليل والاختبارات، واملأ `test_evidence` و`commit` للمتطلبات التي أصبحت Implemented.
- إن فشل الاختبار: صرّح بذلك وسجّل blocker؛ لا تقل PASS بلا تشغيل.
- إذا طلب المستخدم تغييراً يناقض هذه الوثيقة، ارفع Change Request توضح الآثار ولا تغيّر baseline بصمت.

## تقارير إلزامية مختصرة

```text
متطلبات منفذة: REQ-...
تغييرات الملفات:
مهاجرات قاعدة البيانات:
نتائج الاختبارات (Pass/Fail/Not Run):
بناء Windows:
بناء Android:
مخاطر الأمن/المزامنة/الترخيص/النسخ:
متطلبات معلقة (بأرقامها):
الخطوة التالية:
```
