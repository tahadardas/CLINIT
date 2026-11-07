# 02 — نموذج البيانات والمخططات المنطقية وقواعد الاتساق

> **ليس DDL نهائياً**؛ هذه قائمة الجداول والقيود الإلزامية. على المنفذ إنتاج schema.sql/Drift migrations وERD قابل للفحص وقيود DB، وربط كل جدول بمتطلب SRS. يُمنع الاعتماد على JSON غير منضبط بدلاً من الجداول الجوهرية.

## 1. قواعد مشتركة

- كل كيان طبي/مالي يملك UUID عشوائي ثابت قابل للمزامنة، و`clinic_id`, `created_at_utc`, `updated_at_utc`, `created_by`, `origin_device_id`, `row_version`, `deleted_at_utc` عند السماح بالإلغاء المنطقي.
- الأوقات تخزن UTC مع `timezone_id` عند العرض/الحجز، لا تؤخذ منطقة نظام التشغيل كحقيقة دائمة.
- المال `amount_minor BIGINT` أو Decimal مضبوط `currency_code, scale`؛ **لا Floating Point**.
- التواريخ الطبية `event_at_utc`, `recorded_at_utc`, `effective_at_utc` وقد تختلف لأسباب مهنية؛ لا تغيير صامت.
- File IDs + checksum + storage pointer، وليس صوراً ضخمة في SQLite بلا سبب.
- `FK` حقيقية، `CHECK`, `UNIQUE`, indexes مناسبة، ومؤشر تعديل `row_version` لقفل متفائل.
- قيم الجنس منفصلة عن العمر/الأسنان اللبنية، والحساسية ثلاثية yes/no/unknown.
- DB مشفرة والمرفقات encrypted at rest؛ لا حذف فعلي لسجلات معتمدة إلا وفق سياسة retention وطلبات قانونية موثقة.

## 2. قوائم الجداول الأساسية

### A — Platform, Users, Access

| Table | Minimum fields / invariants |
|---|---|
| `clinics` | id PK, legal_name, display_name, timezone, default_currency, locale, status |
| `branches` | id, clinic_id FK, name, address, phone, status |
| `clinic_settings` | clinic_id, key, typed_value, version, updated_by, audit_ref |
| `practitioners` | id, clinic_id, display_name, specialty_id, license_number?, is_active |
| `users` | id, clinic_id, login_identifier, name, password_hash, status, person_practitioner_id? |
| `roles` | id, clinic_id nullable for system templates, code, display_name |
| `permissions` | code PK, module_code, resource, action, possible_scope |
| `role_permissions` | role_id, permission_code, scope_constraint_json, effect, version |
| `user_roles` | user_id, role_id, valid_from, valid_to |
| `user_permissions` | user_id, permission_code, effect, scope_constraint_json, version |
| `device_registry` | id, clinic_id, public_key, fingerprint, platform, status, last_seen, join_approved_by, joined_at |
| `device_permissions` | device_id, permission_code, effect, field_scope, version |
| `access_policies` | id, clinic_id, rules, version, signer_id, signature, effective_from |
| `sessions` | id, user_id, device_id, issued_at, expires_at, policy_version, revoked_at |
| `permission_audit` | id, actor, device, action, policy_before_hash, after_hash, reason, at, signature |
| `device_revocations` | device_id, revoked_at, policy_version, approved_by, reason, signature |

### B — Licensing / ownership

| Table | Minimum fields / invariants |
|---|---|
| `clinic_owners` | clinic_id, owner_user_id, active_owner_key_id, recovery_policy, revision |
| `license_certificates` | license_id, clinic_id, signed_payload, signature, issuer_key_id, revision, issued_at |
| `license_features` | license_revision, module_code, entitlement_value |
| `license_devices` | license_id, device_id, activation_cert, status, activated_at, transferred_at |
| `license_audit` | id, license_revision, action, device_id, at, issuer_reference |

### C — Core clinical

| Table | Minimum fields / invariants |
|---|---|
| `patients` | id, clinic_id, medical_record_number UNIQUE-per-clinic, legal_name, latin_name?, dob?, approx_age?, sex_code, contact_preference, status |
| `patient_contacts` | id, patient_id, kind, phone/email, priority, is_primary |
| `patient_addresses` | id, patient_id, address_lines, city, country |
| `patient_relations` | patient_id, related_person_id, relationship, guardian_flag, consent_scope |
| `patient_allergies` | id, patient_id, substance, reaction, severity?, status(yes/no/unknown), recorded_by, reviewed_at |
| `patient_conditions` | id, patient_id, coded_condition, status, source, onset, note |
| `patient_medications` | id, patient_id, drug_ref/text, dose?, frequency?, start/end, reviewed_at |
| `patient_medical_history` | id, patient_id, risk_note, surgical_history, version, recorded_by |
| `appointments` | id, patient_id, doctor_id, branch_id, start_utc, end_utc, room_id, chair_id?, status, coordinator_commit? |
| `appointment_resources` | appointment_id, resource_id, resource_kind, reserved_range |
| `clinic_resources` | id, branch_id, type(room/chair/equipment), display_name, capacity, active |
| `work_schedules` | id, practitioner_id, weekdays, local_hours, effective_dates, exception_rules |
| `waiting_queue` | id, appointment_id, arrived_at, urgency, status, called_at, entered_at |
| `encounters` | id, patient_id, practitioner_id, appointment_id nullable, start/end, reason, status, signed_by?, signed_at? |
| `clinical_notes` | id, encounter_id, author_id, schema_version, content_structured, text_note, status, signed_version, correction_of_id? |
| `observations` | id, encounter_id, code, measured_value, unit, interpretation?, recorded_at |
| `diagnoses` | id, encounter_id, concept_code/text, certainty, status, on_tooth_id?, source |
| `treatment_plans` | id, patient_id, owner_practitioner_id, status, estimate_currency, approved_at? |
| `treatment_plan_items` | id, plan_id, procedure_catalog_id, teeth_links, status, planned_at, price_snapshot |
| `procedures` | id, encounter_id, plan_item_id?, procedure_code, performer, performed_at?, status, price_snapshot |
| `prescriptions` | id, encounter_id, issue_date, prescriber, status, signed_at, file_ref |
| `prescription_items` | prescription_id, medication, strength, dose, route, frequency, duration, instructions |
| `patient_consents` | id, patient_id, encounter_id?, template_version, scope, signer_role, signed_at, signature_ref, withdrawn_at? |
| `referrals` | id, patient_id, from/to, reason, status, attached_document_id? |
| `medical_record_amendments` | id, entity_type, entity_id, original_version, amended_version, reason, actor, at, signature |

### D — Dental

| Table | Minimum fields / invariants |
|---|---|
| `dental_dentitions` | id, patient_id, stage(primary/permanent/mixed), effective_at, chart_version |
| `dental_teeth` | id, patient_id, fdi_code, dentition_type, episode_id?; UNIQUE(patient_id, fdi_code, dentition_type, episode_id?) |
| `dental_tooth_surfaces` | id, tooth_id, surface_code, current_projection_state (derived cache only) |
| `dental_findings` | id, patient_id, tooth_id, surface_code?, finding_code, severity?, status, observed_at, encounter_id, recorder_id |
| `dental_procedure_teeth` | procedure_id, tooth_id, surface_code nullable; permits many-to-many |
| `dental_tooth_events` | id, tooth_id, event_type, effective_at, source_record_id, supersedes_event_id? |
| `dental_chart_snapshots` | id, patient_id, as_of, projection_version, source_cutoff, cached_payload; never sole source of truth |
| `periodontal_assessments` | id, patient_id, encounter_id, performed_at, clinician_id |
| `periodontal_measurements` | assessment_id, tooth_id, site_code, probing_depth_mm?, recession_mm?, bleeding?, plaque?, mobility? |
| `dental_lab_orders` | id, patient_id, encounter_id, provider_id, lab_name, material, shade?, due_at, status |

### E — Finance / Inventory / Operational

| Table | Minimum fields / invariants |
|---|---|
| `service_catalog` | id, code, name, specialty_id, active, default_duration, type |
| `price_lists` | id, branch_id?, currency, version, effective_date |
| `service_prices` | price_list_id, service_id, amount_minor, tax_rule_id?, valid_from |
| `invoices` | id, patient_id, invoice_no scoped per clinic/period, status, currency, subtotal_minor, discount_minor, tax_minor, total_minor, issued_at |
| `invoice_lines` | id, invoice_id, procedure_id?, service_id, description, qty_decimal, unit_minor, discount_minor, tax_minor, total_minor |
| `payments` | id, patient_id, amount_minor, currency, method, paid_at, coordinator_commit, idempotency_key UNIQUE, status |
| `payment_allocations` | payment_id, invoice_id, applied_minor |
| `refunds_and_adjustments` | id, original_doc_id, reason, amount_minor, approved_by, idempotency_key |
| `cash_sessions` | id, cashier_id, opening_minor, closing_minor?, status |
| `doctor_commissions` | id, practitioner_id, procedure_id, rule_version, amount_minor, status |
| `warehouses` | id, branch_id, display_name, active |
| `inventory_items` | id, name, unit, batch_tracking, expiry_tracking, minimum_qty |
| `inventory_batches` | id, item_id, lot, expires_on, received_qty |
| `stock_movements` | id, item_id, warehouse_id, qty_decimal, movement_type, original_document_id, at, actor |

### F — Documents/Forms/Smart input

| Table | Minimum fields / invariants |
|---|---|
| `attachments` | id, clinic_id, owner_type/id, mime, original_filename, encrypted_storage_ref, sha256, size_bytes, created_by, at |
| `attachment_versions` | attachment_id, version, checksum, original_flag, encryption_meta |
| `document_templates` | id, clinic_id, type, locale, version, content_ref, active |
| `field_definitions` | field_id, module_id, field_type, code, label, validation_spec, sensitivity_class, version |
| `field_options` | field_id, option_code, display_ar, display_en, order_index, active, coded_catalog_ref? |
| `form_definitions` | id, module_id, revision, layout_schema, rules, published_at |
| `form_submissions` | id, form_id, revision, encounter_id, values, status, signed_at, author_id |
| `user_input_preferences` | user_id, field_id, option_code, pinned, priority, last_used_at, count (no PHI in ranking) |
| `text_snippets` | id, owner_scope, owner_id, trigger, content_template, sensitivity, version |
| `search_fts` | indexes patient search text; no unnecessary PHI on restricted peers |

### G — LAN sync / Operations / Backup

| Table | Minimum fields / invariants |
|---|---|
| `outbox_operations` | op_id PK, clinic_id, actor_id, device_id, aggregate_id, payload, schema_version, policy_version, signature, state, created_at |
| `inbox_operations` | op_id PK (dedupe), received_at, validated_at, applied_at, rejection_reason? |
| `sync_peer_state` | device_id, last_ack_sequence, epoch, policy_version, schema_version, last_seen |
| `sync_commits` | epoch, sequence UNIQUE, op_id UNIQUE, committed_by, commit_hash, created_at |
| `sync_conflicts` | id, record_id, local_op_id, remote_op_id, conflict_type, resolution_status, resolved_by, at |
| `sync_leases` | clinic_id, coordinator_device_id, epoch, expires_at, quorum_evidence |
| `media_transfer_chunks` | transfer_id, attachment_id, chunk_no, chunk_sha256, status |
| `audit_events` | id, clinic_id, actor, device, action, entity_ref, at, correlation_id, signed_chain_ref |
| `backup_runs` | id, clinic_id, trigger, source_checkpoint, file_ref, format_version, status, verified_at, size_bytes |
| `backup_destinations` | id, clinic_id, provider(local/drive), display_name, encrypted_token_ref?, retention_policy |
| `restore_runs` | id, clinic_id, archive_hash, started/completed_at, validation_results, actor, status |
| `schema_migrations` | version, checksum, applied_at, result |

## 3. قواعد تخزين حساسة

1. **لا** ترسل كامل `patient_medical_history` أو `clinical_notes` إلى Peer الاستقبال دون صلاحية حقيقية، حتى لو كانت واجهته تخفيها.
2. الإلغاء المسموح لسجل معتمد عبر status/reversal/amendment، وليس DELETE العادي.
3. كل Payment مربوط idempotency key وقيد coordinator commit، وكل تعديل أسعار يعتمد snapshot لا قيمة الكتالوج الحالية.
4. المخطط السني عرض مشتق من أحداث مدققة، يدعم استرجاع حالة تاريخية بدون تغيير الحدث الأصلي.
5. Recovery archive يجب أن يحفظ `schema_version` و`sync_checkpoint` وصلة المرفقات وقواعد الاستعادة.
6. أرقام الملفات الطبية والفواتير تنشأ وفق منسق أو Reservation range موثقة لمنع تصادم بين الأجهزة.
7. تقييد جداول الرسوم والمرفقات بالعيادة والمستخدم والجهاز، مع ترشيح الصلاحيات في طبقة الإرسال.
8. جداول `JSON` المسموحة للحقول القابلة للتمدد فقط؛ علاقات أسنان/إجراءات/مبالغ/حقوق مهمة تكون جداول منظمة.
9. **لا** تخزين refresh tokens أو recovery seed كنص صريح داخل SQLite، حتى وإن كانت مشفرة؛ تستخدم secret store وآلية enveloping.
10. كل عنصر نسخ/استعادة/استيراد ينفذ حجماً أقصى وchecksums لمنع Zip bomb أو file traversal.

## 4. فهارس أساسية مقترحة

`patients(clinic_id, medical_record_number)` UNIQUE؛ `patients(clinic_id, normalized_search_name)`؛ `patient_contacts(patient_id, is_primary)`؛ `appointments(practitioner_id, start_utc, end_utc, status)`؛ `encounters(patient_id, start_utc DESC)`؛ `dental_findings(tooth_id, observed_at DESC)`؛ `invoice_lines(invoice_id)`؛ `payments(idempotency_key)` UNIQUE؛ `outbox_operations(state, created_at)`؛ `inbox_operations(op_id)` UNIQUE؛ `sync_commits(epoch,sequence)` UNIQUE؛ `audit_events(entity_ref, at DESC)`.

## 5. سير الترحيل

- إصدار Drift schema snapshot قابل للاسترجاع واختبارات migration-from-every-supported-version.
- قبل تعديل قاعدة: Snapshot مشفر + فحص مساحة كافية + قفل ترحيل + migration transactional حيث يدعم النظام، ثم foreign key/integrity check.
- إن فشل الترحيل: لا تشغّل التطبيق على قاعدة نصف مُرحّلة، قدم recovery آمن دون محو.
- لا تُسقط أعمدة أو جداول تحتوي بيانات مستخدم حقيقية دون آلية backfill والتحقق ونافذة توافق peer.
