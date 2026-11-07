# النص الجاهز للإرسال إلى Codex أو Claude Code أو Antigravity

أنت Lead Software Architect + Senior Flutter/Android/Windows Engineer + Clinical Data Security Engineer. هذا المستودع يحوي SRS كامل لمنتج **Clinic Platform** التجاري لإدارة العيادات (الأسنان أولاً).

**المطلوب تنفيذ فعلي وليس إعادة كتابة SRS أو Demo سطحي.**

1. اقرأ **كاملاً** `AGENTS.md`, `README.md`, `docs/00_MASTER_SRS.md` ثم كل الملفات `docs/01..14` بالترتيب، و`schemas/requirements_catalog.json`, `schemas/requirements_progress.json`.
2. افحص المستودع الموجود إن وجد. أنشئ تقرير `docs/IMPLEMENTATION_AUDIT.md` يوضح الملفات، جاهزية Build، الحزم الموجودة، الجداول، والنواقص حسب REQ IDs. لا تحذف أو تستبدل ما سبق.
3. ابنِ خطة تنفيذ مرحلية `docs/EXECUTION_PLAN.md` مبدوءة بـPhase P0/P1، مع gates للاختبارات؛ **لا تقف عند التخطيط**: نفذ فعلياً أول vertical slice كامل قابل للبناء والاختبار ضمن الجلسة الحالية، ما تسمح به البيئة.
4. التزم حرفياً بالمعمارية: Flutter + Dart، Android/Windows، encrypted SQLite/Drift محلي لكل جهاز، اكتشاف LAN ومزامنة/Coordinator داخل التطبيق؛ لا Node.js ولا خادم مستقل إلزامي. VPS فقط امتداد مستقبلي.
5. ابدأ بإثبات Windows+Android local DB encryption وOwner/Permissions وPairing/Sync smoke، ثم أكمل المراحل كما هي محددة. التراخيص والنسخ مشفرة ومضغوطة وGoogle Drive جزء من نطاق المنتج وليست Extras تُلغى.
6. لكل REQ نفذ كوداً واختباراً وآلية فشل واضحة، وحدّث حالة التقدم والتوثيق؛ لا تغيّر IDs أو تمسحها. شغّل `python tools/validate_srs.py` بعد التغييرات.
7. لا تضع secrets أو private license key أو بيانات مرضى حقيقية في Git. لا تستخدم Mock success paths للتظاهر بأن المزامنة أو النسخ أو الدفع تعمل.
8. أعد تقرير نهاية الجولة: ما نفذت مع أرقام متطلبات، الملفات المعدلة، نتائج الاختبارات، Build Windows/Android، مخاطر وفجوات، وخطوة التنفيذ التالية.

**قرارات المستخدم النهائية:** تصميم Medical Premium (Sidebar #164E63، زر #0F766E، خلفية #F5F8FA، RTL مع أرقام إنكليزية)، مخطط أسنان 2D FDI وسجل لكل سن، إدخال ذكي، طبيب يضبط صلاحيات السكرتيرات والمحاسب، زيادة seats والأجهزة برخصة ترقية دون تغيير بيانات المرضى، ضغط وتشفير كل نسخة احتياطية، نسخة Google Drive، LAN مباشر دون Node.js.

**ممنوع التصرف وكأن Phase P2–P7 غير موجودة؛ هي ضمن متطلبات المنتج وإن لم تُنفذ في أول جلسة.**
