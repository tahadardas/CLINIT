# CLINIT — Source Audit & Flutter Migration

Source: https://github.com/tahadardas/CLINIT (main), reviewed 2026-11-07.

## Original code facts
- Frontend: React 19, TypeScript, Vite, Tailwind. Not Flutter. React mock application.
- App.tsx imports `MOCK_PATIENTS`, `MOCK_APPOINTMENTS`, `MOCK_INVOICES`, `MOCK_PAYMENTS`, `MOCK_LICENSE`, `MOCK_USERS`, and maintains them with `useState`. No durable medical database.
- Setup uses browser localStorage; provisioning does not create an encrypted clinic datastore.
- Permissions matrix has role checks but no cryptographically authorized device or network data filter.
- LicensingView includes simulate-add-accountant-seat; setupValidator accepts string pattern as license and never verifies Ed25519 signature.
- SyncBackupView includes simulated communication and backup; no verified device pairing, end-to-end sync, Drive OAuth.
- `runPreflightProductionCheck` returns hardcoded `passed` for RBAC, dental, LAN, and production mode, even when unconfigured; also claims pass with LAN off.
- Clinical encounters and amendments can be manipulated in client memory; not backed by append-only immutable audit persistence.
- `calculateLineTotalMinor` in domain/billing.ts mixes minor unit scaling and discount division erroneously. Total invoice calculator follows a different formula.
- Dental FDI domain defines 32 permanent and 20 primary teeth, comprehensive dental conditions and surfaces; usable source logic.
- Preserved design: petrol #164E63, teal #0F766E, background #F5F8FA and RTL.
- Existing TypeScript test suite includes valuable unit tests for FDI, role denial, appointment conflicts, and Arabic normalization, but these tests do not prove production security or sync.

## Ported to Dart/Flutter in this archive
- Flutter Material 3 RTL Windows/Android UI and desktop sidebar.
- Actual sqlite3mc-encrypted local SQLite database, with runtime engine verification. New clinic and owner created in local encrypted store.
- Separate user passwords, default-deny basic permission evaluator + persisted overrides, local enforcement (device-specific policy **not implemented**).
- Patient registration and Arabic search, appointment conflict checks, FDI 32/20 diagram with clickable surfaces, findings and treatment plans.
- Encounters/signing/amendments, one-line invoices and payments, financial minor units, idempotency key field.
- Local audit and outbox **schema only**; operations do not synchronize to another device.
- Experimental local `.clinicbak` snapshot, compressed and AES-GCM encrypted, requiring recovery passphrase. Restoration unimplemented.
- Flutter domain tests ported for highest-value deterministic logic.

## NOT IMPLEMENTED / BLOCKS COMMERCIAL USE
- SEC-01: LAN mDNS discovery, secure pairing, authenticated TLS session, encrypted filtered replication; coordinator epochs, signed operations, conflict reconciliation, re-key/revoke devices.
- SEC-02: Commercial Ed25519 license issuer/verification; hardware binding, device seat count and entitlement updates.
- SEC-03: Google Drive OAuth on Windows/Android, resumable encrypted upload, backup retention, full verified restore & key recovery.
- SEC-04: Signed immutable medical events, clinical document signature semantics, PDF consent / print / prescriptions, complete dental/periodontal features.
- SEC-05: Robust recovery and migration protocols, compatibility across mixed versions, clinical data minimization on reception devices.
- SEC-06: Additional specialties and module SDK, importers, multi-branch, inventory, analytics, device integration, notifications.
- SEC-07: Flutter Android/Windows builds and run-time tests on target devices: Flutter SDK is unavailable in the inspection container.
- SEC-08: Async background isolate for long DB queries; no production performance/scale proof; large encrypted backup streaming not implemented.
- SEC-09: Production device policy and genuine license upgrades; no claims of commercial anti-copy protection.
- UX-01: Current odontogram is a five-surface stylization, not accurate anatomical original reference.
- UX-02: Patient dossier is reduced compared with `ComprehensivePatientRecordModal.tsx` (many detailed fields are not yet ported).

## Safety gate
Treat all unimplemented components as BLOCKED, not PASS. Do not use real patient data, distribute as a clinical production app or sell licenses until technical, privacy/security, legal and medical acceptance tests pass. The migration retains the SRS as reference; it is **not** a full SRS-complete rewrite.
