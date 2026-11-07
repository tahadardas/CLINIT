# نموذج رسمي لتعديل خط الأساس (Change Request)

لا تستخدم هذا الملف لتجاوز المتطلبات؛ انسخه إلى `docs/changes/CR-YYYY-NNN.md` واملأه مع موافقة مالك المنتج.

| Field | Required content |
|---|---|
| CR ID | CR-YYYY-NNN |
| Date / requested by | تاريخ وطلب |
| Old requirement IDs | قائمة REQ-... الأصلية |
| Proposed new requirement | نص واضح ذو معيار قبول |
| Reason | الضرورة والبديل |
| Compatibility impact | Windows/Android, sync protocol, schema, backups |
| Clinical impact | records, consent, audit, PHI |
| Commercial impact | license, modules, pricing |
| Security impact | access, keys, encryption, threat model |
| Migration plan | upgrade/rollback/recovery |
| Test updates | ACC/SYNC/BKP/SEC IDs |
| Approval | owner approval with date |

**قاعدة:** لا حذف نهائي لأي REQ ID؛ إذا أصبح غير مناسب يوسم `Superseded`, ويربط بـCR والبديل المعتمد.
