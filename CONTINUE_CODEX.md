# Developer handoff prompt
Read README.md, docs/PORT_AUDIT.md, docs/SRS_BASELINE.md and AGENTS.md completely. Do not delete existing files or claim SRS compliance. First run `flutter create --platforms=windows,android .` (if needed), `flutter pub get`, `flutter analyze`, `flutter test`. Fix every build issue with actual evidence. Do not fake tests. The project already includes functional encrypted local SQLite and core Flutter pages; extend rather than replacing.

Priority 1: Prove sqlite3mc SQLCipher works on Android and Windows and that file contents aren't SQLite plaintext; test wrong key, corrupted file, lost key, migration. Improve SQL access to background isolate and fix any issues.
Priority 2: Build actual mutual-authentication LAN discovery/pairing with mDNS and secure TLS, sync operation envelopes, version/epoch policies, actor authorization and PHI field filtering BEFORE connecting patient devices. Simulate offline, packet replays, duplicate payments, conflicts and revoked devices.
Priority 3: Build Ed25519 offline licensing issuer in separate developer tool, verifier with pinned public key and hardware-backed identity integration. No private signing key in mobile binaries.
Priority 4: Full backup/restore (atomic + verified), streaming for large X-rays and Google OAuth for Windows/Android, resumable encrypted Drive upload, recovery drills.
Priority 5: Port remaining reference React UI flows and clinical models, compare every screen with original, track requirement coverage and tests. Keep Medical Premium RTL styling and never use Node.js.
