# TypeScript → Flutter Mapping (2026-11-07)

Source: `tahadardas/CLINIT@main`, Git tree 58210c5afd6def10bb8d08c7247ac58e68a68d07.
Mapping status means *source-code port*, not clinically verified feature-completeness.

| Original React/TS component | Flutter target | Status | Notes |
|---|---|---|---|
| `src/App.tsx` | `main.dart`, `home_shell.dart` | Partial | Replaced React mock `useState` persistence with actual encrypted local DB; original 10 tabs condensed to 9 |
| `Sidebar.tsx`, `Header.tsx` | `screens/home_shell.dart` | Partial | Petrol/teal RTL shell; no full desktop keyboard command palette |
| `DashboardView.tsx` | `DashboardPage` | Partial | Counts read actual DB; fake dashboard not preserved |
| `PatientsView.tsx` | `PatientsPage` | Partial | Fast Arabic search/create/details; no complete comprehensive history |
| `ComprehensivePatientRecordModal.tsx` | `PatientsPage` | **Missing** | Detailed medical forms and media tabs not ported |
| `ScheduleView.tsx` | `AppointmentsPage` | Partial | Interval conflict checks; not timeline/calendar resource scheduling |
| `DentalChartView.tsx` | `DentalPage` | Partial | FDI, touch surfaces, findings/procedures; shapes simplified |
| `AnatomicalDentalArchBoard.tsx` | `DentalPage` | **Missing** | Detailed anatomical arch requires new painter and per-quadrant geometry |
| `AnatomicalArchTooth.tsx` | `ToothSurfacePainter` | Partial | Five surface geometric representation, not original anatomy |
| `EncountersView.tsx` | `EncountersPage` | Partial | Draft/sign/amend; SOAP and prescriptions not yet complete |
| `BillingView.tsx` | `BillingPage` | Partial | Durable invoice/payment, integer cents; not complete original financial flow |
| `PermissionsView.tsx` | `PermissionsPage`, `AccessRules` | Partial | Persisted local overrides; no device scope or signed policy sync |
| `SyncBackupView.tsx` | `BackupPage` | Partial | Experimental encrypted local backup; no peer sync/Drive/restore |
| `LicensingView.tsx` | `LicensingPage` | **Not implemented** | Rejected simulated commercial license; no issuer/verifier yet |
| `FirstRunWizardModal.tsx` | `SetupPage` | Partial | Creates real clinic in SQLite; additional setup steps omitted |
| `LockScreenModal.tsx` | `LoginPage` | Partial | Per-account passwords; auto-lock not implemented |
| `PreflightDiagnosticsModal.tsx` | `docs/PORT_AUDIT.md` | **Not implemented** | Original had hardcoded PASS; must be replaced with measured tests |
| `FlutterCodePackageView.tsx` | Dart source files | Replaced | Previous TS rendered Dart snippets; now actual executable Dart source |
| `src/domain/dental.ts` | `domain/rules.dart` | Partial | FDI and subset of condition palette |
| `src/domain/appointment.ts` | `domain/rules.dart`, `storage/clinic_store.dart` | Partial | Arabic normalization/interval conflicts preserved |
| `src/domain/billing.ts` | `domain/rules.dart`, `storage/clinic_store.dart` | Corrected | Rewrote incorrect mixed minor-unit calculations |
| `src/domain/permissions.ts` | `domain/rules.dart`, `storage/clinic_store.dart` | Partial | Role default deny and local overrides; actual remote data filtering missing |
| `src/domain/setupValidator.ts` | `SetupPage`, `auth_service.dart` | Partial | False license token validation removed, no fake PASS |
| `src/domain/*.test.ts` | `test/domain_rules_test.dart` | Partial | Clinical rules unit tests ported; integration tests to add |
| `src/data/mockData.ts` | None | Deliberately excluded | Avoid medical fake data in production default |
| `src/types/clinic.ts` | `domain/rules.dart` + normalized SQLite schema | Partial | Some clinical fields not ported |
