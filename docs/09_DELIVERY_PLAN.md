# 09 — خطة تنفيذ متسلسلة للوكلاء البرمجيين (Codex / Claude / Antigravity)

## 1. أسلوب العمل

**نفّذ شيئاً قابلاً للتشغيل والاختبار في كل مرحلة. لا تنشئ 200 ملف placeholder ولا تختبئ خلف Mock UI.** وثائق SRS تحدد المنتج النهائي؛ الـPhase Plan يحدد ترتيب الإنجاز. نقل متطلب من المرحلة الحالية إلى backlog لا يعني إسقاطه، ويجب إظهار السبب للمستخدم.

## 2. الخطوات التنفيذية وبوابات القبول

### P0 — Audit & Scaffold

**Deliverables:** Repo structure `apps/ packages/ docs/ tools/ integration_tests/`, Melos setup, Flutter desktop/android build, lint, CI, LICENSE audit template, demo fixtures, `requirements_catalog.json` import, traceability.

**Gate:** Windows وAndroid Build ناجح؛ tests/lints نظيفة؛ لا مفاتيح مخفية؛ Docker/Node.js غير مطلوبين للتشغيل.

### P1 — Security & Local DB proof

**Deliverables:** schema/migrations, encrypted DB executor, runtime cipher verification, secure key store native adapters, clinic wizard/owner identity, permission domain + deny enforcement, signed policies, authenticated local transport spike.

**Gate:** SQLite stolen unreadable؛ access refused without role/device؛ wrong key failure؛ migration/recovery test؛ device pair Windows↔Android.

### P2 — Peer LAN Sync proof (Safety Gate)

**Deliverables:** discovery+fallback, pairing approval, outbox/inbox idempotency, protocol negotiation, single-coordinator embedded service, versions/epochs, conflict queue, audit, simulated faults.

**Gate:** all `SYNC-001..010` mandatory tests pass on physical Windows/Android where relevant. **لا تبنِ فواتير إنتاجية قبل إثبات sync safety.**

### P3 — Clinic Core & Smart Input

**Deliverables:** patients/appointments/encounters/forms/smart input, responsive theme, Arabic RTL numbers, medical history, preflight duplicate search, patient-based scopes, autosave, baseline reports.

**Gate:** registration → appointment → visit → document flows end-to-end، UI fast targets measured، denied patient history not replicated to secretary.

### P4 — Commercial Licensing & Backup

**Deliverables:** Offline license issuer **separate** from application, signed entitlements, seat counting/revision, add accountant/no data change, backup encrypted+compressed, local/Drive OAuth adapters, restore into new device, recovery key kit.

**Gate:** no ability to access clinic on extra copied device, no patient data loss on upgrade, wrong-key backup fails, cloud upload resumes, restore with authorized owner.

### P5 — Dental MVP

**Deliverables:** FDI chart 32 permanent+20 primary, mixed dentition, tooth/surface hit-tests, findings, historical layers, plan, pricing, procedures, images, consents, prescriptions, print.

**Gate:** real workflows `DEN-001..008` with clinical reviewer sign-off; performance stable; all relevant authorizations tested.

### P6 — Release Candidate & Pilot

**Deliverables:** 2+ real tablet device classes + Windows, security review, installer/signing, full migration, backup drill, support tooling, user docs, test suite, training, demo data, pilots with permissioned test data.

**Gate:** Release checklist sign-off; no blocker security/sync/data loss; clinic owner formally approves.

### P7 — Expansion (planned, not omitted)

Periodontal chart, laboratory orders, orthodontics/implant module, advanced inventory/finance, multi-branch, additional specialties, DICOM/FHIR adapters, optional VPS/Hybrid sync. Maintain backward compatibility and migration plan.

## 3. Definition of Done لأي Feature

- Requirement ID & acceptance criterion explicit.
- Domain/DB/ACL/Sync/UI/Backup/Reports impacts checked.
- Unit + Integration + role-negative tests + scenario test green.
- Windows and Android relevant smoke tested.
- No insecure demo fixtures in prod, no runtime keys hardcoded, no PHI in logs.
- Schema migration safe and tested from previous supported version.
- UI Arabic/RTL/English digits + keyboard/touch tested.
- Docs & traceability updated, version/commit details in PR.
- Feature flag default state documented; changes to SRS through recorded CR, not deleted.

## 4. Required coding conventions

- packages with clean boundaries; `domain` no Flutter import, repos/interfaces and use cases decoupled.
- Explicit Dart `sealed` failures/Result pattern, no swallowed exceptions.
- `async/await`/Isolates for CPU-heavy work and background sqlite where appropriate, no UI blocking.
- Request cancellation/debounce, pagination and virtualization.
- No `double` for money, no unscoped PHI caching, no raw credentials in log files.
- No blind retries on irreversible or monetary ops; idempotency and status lookup mandatory.
- All docs primarily Arabic, identifiers English, comments concise and accurate.

## 5. إدارة التغييرات دون حذف القديم

- قبل تعديل قاعدة أو مسار: افحص تاريخ git وأثبت Snapshot / Branch آمن.
- ممنوع أوامر rm -rf واسعة أو إعادة إنشاء Repo فارغ أو استبدال ملفات مشروع قائم دون Audit.
- PRs صغيرة ومراجعة؛ تغييرات DB تقدم migration وليس schema reset.
- عند تعارض متطلبين: سجل قراراً ADR وCR وعرض الأثر على المالك، لا تتخذ قراراً يُبطل SRS بصمت.
- إذا توقف التنفيذ بسبب قيود منصة، قدم PoC واقتراح بديل مع Test evidence، ولا تدّع إنجازاً وهمياً.

## 6. قالب تقرير نهاية كل مرحلة

```text
Phase:
Implemented Requirements: REQ-...
Deferred Requirements: REQ-... (with approved reason)
Code Changes:
Migrations:
Tests Passed/Failed/Skipped:
Windows Build:
Android Build:
Security/PHI review:
Benchmarks:
Open risks/blockers:
What is next:
```
