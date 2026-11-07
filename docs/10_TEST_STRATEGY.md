# 10 — خطة الاختبارات ومعايير القبول

## 1. منظومة الاختبارات

**لا يكتمل المنتج دون نتائج موثقة.** مستويات الاختبار: Unit/Property/Schema Migration/Contract/Integration/End-to-End/Security/Fault Injection/Performance/Usability/Accessibility/Backup Recovery/Release.

الأدوات: `flutter_test`, `integration_test`, mocks/fakes محكومة، physical devices، test harness لتأخير/حذف/reorder رسائل LAN، فحص SQLite integrity وencrypted storage، CI static analysis وlicense audit.

## 2. بيئات الاختبار

- `DEV-WIN`: Windows 11 x64 متوسّط، إصدار Release mode؛ اختبر Windows 10 إن تبنى ضمن supported matrix.
- `DEV-AND-MID`: Android Tablet RAM 4–6GB وسعة تخزين معقولة، Developer options لا يعطلون battery management.
- `DEV-AND-ALT`: Android Tablet من شركة مختلفة + اختبار إصدار OS آخر.
- Router Wi-Fi محلي مع Internet disabled؛ شبكات مع Client Isolation؛ حجم 20,000 patients و200,000 appointments و100,000 clinical events و5GB media (fixtures وهمية).
- Network impairment: 0–500ms jitter, 0–15% packet loss, disconnects 30s–30min, duplicate/reordered messages, app force-kill.
- Profile execution on release builds not debug/hot reload.

## 3. أهداف أداء قابلة للقياس

| Test | Metric | Target |
|---|---|---|
| PERF-001 | Open cached patient after warm-up P95 | ≤150ms on reference device |
| PERF-002 | Suggestion query P95 | ≤120ms local with index |
| PERF-003 | Tooth selection UI | Interaction displayed next frame nominal / smooth 60fps target |
| PERF-004 | LAN change acknowledged/display P95 | ≤500ms healthy LAN ordinary event |
| PERF-005 | Scroll 10k patient list | No full materialization, bounded memory & smooth scrolling |
| PERF-006 | Add/edit 50 invoice lines | No noticeable input freeze, correct Tab/Enter |
| PERF-007 | Backup 5GB media | Streaming bounded RAM, no app freeze, restore exact hashes |
| PERF-008 | Offline reconnect 1000 ops | all committed/recorded, no duplicates or silent loss |

أهداف الأداء قابلة للمراجعة بعد baseline benchmark بسبب اختلاف الأجهزة. أي تغيير في الهدف يوثّق ولا يترك كـ«سريع جداً» غامض.

## 4. اختبارات القبول الوظيفي حسب المجال

| Test ID | Precondition | Steps / Expected | Requirement mapping |
|---|---|---|---|
| ACC-001 | First install | Owner creates encrypted clinic, enters backup recovery, sees dashboard | SET,PLAT,BKP |
| ACC-002 | Android + Windows on LAN | Secretary joins after Owner approval, sees only approved data | SET,SYN,AUTH |
| ACC-003 | Secretary 1/2 | Owner denies financial profit to both, permits payment to one; cannot call restricted DAO | AUTH,FIN |
| ACC-004 | Offline secretary | Owner revokes access while offline; TTL blocks protected data when stale; reconnect rejects ops | AUTH,SYN |
| ACC-005 | One license 2 seats | Owner adds accountant seat via signed upgrade, no patients/finances altered | LIC,FIN |
| ACC-006 | Copy APK/database | New device not preactivated; no unwrapped keys; fails extra license join | LIC,SEC |
| ACC-007 | New patient | Create name, DOB, sex, age category computed, multiple contacts, no duplicate | PAT,INP |
| ACC-008 | Patient history | Yes/No/Unknown allergies, restricted receptionist cannot view PHI | PAT,AUTH |
| ACC-009 | Doctor 26/FDI | Click tooth 26 surface O, create finding and treatment planned; no procedure billed as complete | DEN,PAT,FIN |
| ACC-010 | Pediatric chart | Select FDI 54 and mixed dentition, no invalid FDI/surface | DEN |
| ACC-011 | Network split | Two appointments same chair/time; only one committed, other conflict | SYN,PAT |
| ACC-012 | Payment retry | ACK lost, resend same idempotency; balance changes exactly once | SYN,FIN |
| ACC-013 | Two clinicians | Same signed note modified in parallel; original preserved and amendment tracked | PAT,SYN |
| ACC-014 | Restore | Delete simulated device, restore backup local/Drive, retain original history and attachments | BKP,SEC |
| ACC-015 | Password/recovery | Recovery with valid key; wrong key fails without altering live clinic | BKP,AUTH |
| ACC-016 | English numbers | Arabic RTL table/pdf/fields show 0-9, keyboard and F4 picker correct | UX,INP,DOC |
| ACC-017 | Outdated device | Protocol mismatch refuses write without corruption | SYN,NFR |
| ACC-018 | Missing coordinator | Draft works, payment/booking finalization blocked/pending and visible | ARCH,SYN,FIN |
| ACC-019 | Google Drive | OAuth Windows and Android, resumable upload, retention, warning on missed run | BKP |
| ACC-020 | License expired | Medical export/restore safely available per policy, no data deletion | LIC |
| ACC-021 | Large file | 5GB mock medical attachments, thumbnails/mem/chunks, reliable checksums | DOC,SYN,BKP |
| ACC-022 | Medical correction | Change approved clinical note via signed amendment, retain original | PAT,DEN |
| ACC-023 | Export | Accountant exports allowed financial data only; receptionist denied medical export | AUTH,DOC |
| ACC-024 | Clinic isolation | Clinic A and B on same network never pair/copy data cross-tenant | PLAT,AUTH,SYN |
| ACC-025 | App kill | Crash after local DB txn before WS ACK; after restart no duplicate/no silent loss | SYN,NFR |
| ACC-026 | Owner device lost | Recover data/license/owner authorization on new device with separate device key | SET,SEC,LIC,BKP |
| ACC-027 | Clinical templates | Old encounter form uses old version after template update | INP,MOD |
| ACC-028 | Localization | Visual test RTL, English digits, dark mode readability | UX |
| ACC-029 | Consent | Consent version, signer, date, permission, approval in print and audit | PAT,DOC |
| ACC-030 | Multi-specialty SDK | Dummy non-dental module metadata + form + scope loaded without modifying patients schema | MOD |

## 5. Gate اختبارات الأمن

- Password hashing KDF tested, replay protection, encrypted DB and media, restricted data not sent, license issuer private key not in artifacts.
- Negative tests for every permission group including direct application use case/service invocation, file retrieval, printing/export, coordinator commands.
- Fuzz input: malformed QR, crafted WS payload, oversized attachment, corrupted archive, unsafe filename/path traversal.
- Source code/dependency scan، secret scan، SBOM، signed release reproducible to extent feasible.
- Backup recovery and cryptographic framing reviewed by security practitioner before production PHI.

## 6. Gate اختبارات الجودة السريرية

- عدد/ترقيم الأسنان أساسي مع external dentist review.
- طباعة الوصفات والتحذيرات والحساسية ونسبتك للقياس عبر طبيب مخول؛ توقيع سجل علاج من غير طبيب يُرفض.
- لا auto-prescription أو AI diagnosis في MVP.
- تجارب receptionist/doctor/accountant ببيانات وهمية عبر ثلاثة أجهزة.

## 7. CI / Release blocker

- Lints/formatter + unit + migration + analyzer green، مع platform builds.
- اختبارات SYNC الحرجة وBKP وSEC لا تسمح بوضع Skipped وتمرير release بلا سبب معتمد.
- P0 blockers: plaintext PHI, wrong authorization, split-brain payments, undecryptable backup, loss of record, undeclared license key in client, destructive migration.
- Regression لكل إصدار؛ أي Bug في نفس مجال REQ يضيف اختباراً يمنع عودته.

## 8. أدلة نتائج الاختبارات

تُحفظ ضمن `artifacts/qa/<build_version>/`: junit/json summary، performance CSV، sanitized logs، screenshots للواجهات، migration reports، backup restore verification hashes، قائمة أجهزة وإصدارات OS، release approval. لا بيانات حقيقية.
