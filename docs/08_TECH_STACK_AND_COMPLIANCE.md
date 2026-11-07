# 08 — مكتبات التنفيذ والقيود التقنية والتراخيص

## 1. الاعتماد التقني الرسمي

**إجباري:** Flutter/Dart للواجهات، Drift+SQLite مدمجة مشفرة للتخزين على الأجهزة، مكون Dart محلي لخدمة LAN والمزامنة، أمان على منصة Windows/Android، لا Node.js ولا API خارجي في التشغيل المحلي.

**نسخ الحزم:** لا تُثبّت أرقام إصدارات قديمة من هذه الوثيقة. أثناء التنفيذ اختر إصدارات مستقرة متوافقة رسمياً مع Flutter/Dart الحاليين، وسجّلها في `pubspec.lock`, `dependency_audit.md`, SBOM، وأكد رخصها قبل اعتماد Build. يجب إعادة التحقق من صيانة المكتبة على pub.dev/GitHub.

## 2. قائمة مكتبات مرشحة/معتمدة وظيفياً

| الوحدة | package / API | سبب الاختيار وحالة الاعتماد |
|---|---|---|
| State | `flutter_riverpod` | إدارة الحالة وتقليل rebuilds؛ معتمدة وظيفياً |
| Router | `go_router` | تنقل مع route guards، مع التحقق الحقيقي داخل use cases |
| DB ORM | `drift`, `drift_flutter`, `drift_dev` | migrations, streams, typed SQL |
| Native DB | `sqlite3` + `sqlite3mc` via build hooks | SQLite مشفرة، runtime cipher verification مطلوب |
| Codegen | `freezed`, `json_serializable`, `build_runner` | بيانات typed/immutable |
| UUID | `uuid` | معرفات stable للـrecords/operations |
| Discovery | `bonsoir` | mDNS/DNS-SD على Windows/Android؛ يجب اختبار إصدار وخيارات OS |
| Transport | `web_socket_channel`, `shelf`, `shelf_web_socket` | قناة WS داخل التطبيق نفسه، وتشفير/توثيق custom services |
| Network | `connectivity_plus`, `dio` | حالات الاتصال ونقل الملفات، connectivity ليس ضمان الإنترنت |
| Local secrets | `flutter_secure_storage` | حماية tokens/keys wrapped مع native key stores |
| Crypto | `cryptography`, `cryptography_flutter` | AES-GCM/Ed25519/KDF حيث مُختبر على المنصات؛ بعض KDF تحتاج native audited lib |
| Platform | Android Keystore/Kotlin; Windows CNG/TPM/DPAPI native bridges | device binding/attestation/security |
| PIN/QR | `qr_flutter` (+scanner package مُراجع) | Pairing/License activation |
| Search | SQLite FTS5, `flutter_typeahead`, `dropdown_search` | learning/autocomplete/multi select |
| Forms | `flutter_form_builder`, `form_builder_validators` | Dynamic forms بعد فحص دعم/اختبارات |
| Dental visuals | Flutter `CustomPainter`, `Canvas`, `Path`, `InteractiveViewer`, `flutter_svg`, `vector_graphics` | تفاعل سريع وتحديد سطح دون مكتبة مغلقة |
| Scheduler UI | `calendar_view` | ابدأ بمفتوح المصدر، اختبار multi-doctor/resource calendar |
| Grid | `pluto_grid` أو `two_dimensional_scrollables` | قرار Spike بعد الاختبار، لا تستخدم الاثنين في نفس الشاشة بلا سبب |
| Desktop | `window_manager` | نافذة Windows |
| Files | `path_provider`, `file_picker`, `image_picker`, `photo_view` | ملفات/كاميرا/صور |
| Archive | `archive`, Zstd plugin/native bindings tested | streaming compression; لا تحميل أرشيف كامل إلى RAM |
| Backup API | SQLite Online Backup API via Drift/native | Snapshot متسق |
| Google | `googleapis`, platform auth adapters (Android Google sign-in / Desktop OAuth2+PKCE) | Drive file upload/download/resumable |
| PDFs | `pdf`, `printing` | طباعة تقارير وفواتير؛ RTL/shaping تحت فحص حقيقي |
| RTL shaping | `pdf_text_shaper` (candidate) | فحص ترخيص ومخرجات قبل اعتماد نهائي |
| Charts | `fl_chart` | Dashboard إن كان ذا قيمة |
| Money | `decimal` (أو money2 اختياري) | لا double للمال |
| Notifications | `flutter_local_notifications` | محلي؛ اختبار Windows-specific |
| Android tasks | `workmanager` | قيود background Android واضحة، ليس بديل سيرفر دائم |
| Permissions | `permission_handler` | طلب الصلاحيات اللازمة فقط |
| Packages | `melos` | Monorepo / packages |
| Tests | `flutter_test`, `integration_test`, `mocktail`, optionally `patrol` | اختبارات وحدات/تكامل وأجهزة |
| Logging | `talker_flutter` أو structured logger | تجريد PHI ووثائق retention |
| Windows installer | `msix` / official packaging, sign builds | Windows signed install |

## 3. معايير اختيار المكاتب

ممنوع اختيار مكتبة لمجرد أنها تعمل في Screenshot. يجب توثيق: آخر إصدار وصيانة، مستوى اختبار Windows/Android الفعلي، الترخيص، تبعيات native، حجم bundle، Memory، أمان، أخطاء مفتوحة، compatibility Flutter، وحالة البديل.

- أي AGPL/GPL/ترخيص مدفوع يحتاج مراجعة قانونية صريحة؛ لا تضم مكتبة ذات التزام غير مقبول في منتج تجاري مغلق دون ترخيص مناسب.
- مكتبات Syncfusion مثلاً تخضع لترخيص مختلف وليست بديلاً تلقائياً مجانياً.
- DICOM Viewer/Parser اختيار مستقل بعد تحديد صيغة أجهزة الأشعة/توافق الرخص؛ **لا تعتمد `dicom_parser` المتوقفة** كأساس المنتج.
- لا تستخدم `sqlcipher_flutter_libs` القديمة أو `sqlite3_flutter_libs` بغير مراجعة المستندات الحديثة؛ المسار الجديد drift/native + sqlite3mc.
- لا تضم مفتاح Google OAuth client secret داخل التطبيق؛ native apps public clients.

## 4. التحقق من دعم المنصات

| Capability | Windows | Android | Policy |
|---|---|---|---|
| Encrypted SQLite | Required | Required | Release blocker إذا plaintext |
| mDNS discover/advertise | Required | Required | QR/manual fallback |
| Local WS accept/listen | Required | Active app foreground | لا 24/7 background claim |
| Hardware key | CNG/TPM preferred | Android Keystore preferred | Capability detection/fallback policy |
| OAuth Drive | Browser PKCE loopback | Official platform Sign-in | Test separate adapters |
| PDF preview/print | Required | Required | Arabic text and fonts tested |
| File import/export | Required | Required | Scoped storage / permissions |
| Scheduled backups | native OS scheduling | workmanager/opportunistic | Last successful backup warning |
| Installer updates | signed MSIX/installer | signed APK/AAB | Schema/protocol compatibility |

## 5. مصادر تقنية رسمية مؤرخة عند إعداد الملف

- Flutter adaptive/UI: https://docs.flutter.dev/ui/adaptive-responsive
- Flutter keyboard/focus: https://docs.flutter.dev/ui/interactivity/focus
- Drift encryption with sqlite3mc: https://drift.simonbinder.eu/platforms/encryption/
- Drift supported platforms: https://drift.simonbinder.eu/platforms/
- SQLite Online Backup API: https://sqlite.org/backup.html
- Android NSD discovery: https://developer.android.com/reference/android/net/nsd/NsdManager
- Google OAuth Desktop PKCE: https://developers.google.com/identity/protocols/oauth2/native-app
- Google Drive limited scopes: https://developers.google.com/workspace/drive/api/guides/api-specific-auth
- Google Drive resumable upload: https://developers.google.com/workspace/drive/api/guides/manage-uploads
- Flutter Windows distribution: https://docs.flutter.dev/platform-integration/windows/building
- OWASP MASVS: https://mas.owasp.org/MASVS/
- OWASP ASVS stable: https://asvs.owasp.org/
- HL7 FHIR Appointment/Encounter distinction: https://hl7.org/fhir/R4/appointment.html

## 6. تخطيط للاختصاصات الطبية الجديدة

استخدم Module SDK لتسجيل FormDefinitions/Validators/Reports/PermissionScopes/Routes ومigrations، مع resolver يفحص license entitlements. التوسع بسكيما منظمة، لا تجعل حزمة أسنان حاضرة في كل مجال core. دعم FHIR/DICOM من خلال adapters لاحقاً وليس فرض API خارجي على تشغيل العيادة المحلي.

## 7. مخرجات فحص المكتبات المطلوبة قبل كتابة الإنتاج

- `docs/DEPENDENCY_AUDIT.md` جدول نسخة/رخصة/صيانة/Windows/Android/status/gaps.
- `pubspec.yaml`, `pubspec.lock`, قرار logger/crypto/QR scanner/calendar/grid.
- Build اختباري مع drift encrypted SQLite + Bonjour + WS على Windows وAndroid.
- تحقق runtime أن SQLite المستخدمة تدعم Cipher وأن query فشلت بدون المفتاح الصحيح.
- اختبار OCR غير مطلوب؛ لا تدخل مكتبة OCR أو AI لمجرد تحسين مظهر المنتج.
