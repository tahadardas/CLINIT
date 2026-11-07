#!/usr/bin/env python3
"""Audit immutable requirement IDs and execution evidence for Clinic Platform SRS.

Usage: python tools/validate_srs.py
This checker NEVER regenerates or removes a requirement; changes require a reviewed CR.
"""
from pathlib import Path
import json
import re
import sys
import hashlib
from collections import Counter

ROOT = Path(__file__).resolve().parents[1]
MASTER = ROOT / "docs" / "00_MASTER_SRS.md"
CATALOG = ROOT / "schemas" / "requirements_catalog.json"
PROGRESS = ROOT / "schemas" / "requirements_progress.json"
BASELINE = ROOT / "schemas" / "requirements_baseline.json"
DOCS = [ROOT / "docs" / f"{i:02d}_{name}.md" for i, name in enumerate([
    "MASTER_SRS", "ARCHITECTURE_AND_TOPOLOGY", "DATA_MODEL_AND_RULES", "SYNC_PROTOCOL",
    "SECURITY_PERMISSIONS_LICENSING", "BACKUP_DRIVE_RECOVERY", "DENTAL_AND_SPECIALTIES",
    "DESIGN_SYSTEM_AND_SCREENS", "TECH_STACK_AND_COMPLIANCE", "DELIVERY_PLAN",
    "TEST_STRATEGY", "BACKLOG_AND_DECISIONS", "OPERATIONS_AND_SUPPORT",
])]
REQ = re.compile(r"^\|\s*(REQ-[A-Z]+-\d{3})\s*\|\s*(P[012])\s*\|\s*(.*?)\s*\|$", re.MULTILINE)
STATUSES = {"Planned", "InProgress", "Blocked", "Deferred", "Implemented", "Verified", "Superseded"}


def main():
    errors = []
    for f in DOCS + [ROOT / "AGENTS.md", ROOT / "CLAUDE.md", ROOT / "README.md", ROOT / "START_AGENT_PROMPT.md"]:
        if not f.is_file():
            errors.append(f"missing file: {f.relative_to(ROOT)}")
    if errors:
        print("\n".join(errors), file=sys.stderr)
        sys.exit(1)

    parsed = REQ.findall(MASTER.read_text(encoding="utf-8"))
    ids = [r[0] for r in parsed]
    duplicates = [k for k, v in Counter(ids).items() if v > 1]
    if duplicates:
        errors.append(f"duplicate IDs in master: {duplicates}")

    if not CATALOG.exists() or not PROGRESS.exists() or not BASELINE.exists():
        errors.append("missing machine-readable catalog/progress files")
        print("\n".join(errors), file=sys.stderr)
        sys.exit(1)

    catalog = json.loads(CATALOG.read_text(encoding="utf-8"))
    progress = json.loads(PROGRESS.read_text(encoding="utf-8"))
    baseline = json.loads(BASELINE.read_text(encoding="utf-8"))
    baseline_by_id = {x["id"]: x["sha256"] for x in baseline.get("locked_requirements", [])}
    if set(baseline_by_id) != set(ids):
        errors.append("immutable baseline IDs changed; require approved CR and explicit baseline review")
    catalog_rows = catalog.get("requirements", [])
    progress_rows = progress.get("requirements", [])
    catalog_by_id = {x.get("id"): x for x in catalog_rows}
    progress_by_id = {x.get("id"): x for x in progress_rows}
    if len(catalog_by_id) != len(catalog_rows):
        errors.append("duplicate IDs in catalog")
    if len(progress_by_id) != len(progress_rows):
        errors.append("duplicate IDs in progress")
    master_ids = set(ids)

    for source, rows in [("catalog", catalog_by_id), ("progress", progress_by_id)]:
        missing = master_ids - set(rows)
        extra = set(rows) - master_ids
        if missing:
            errors.append(f"{source}: removed/missing IDs: {sorted(missing)}")
        if extra:
            errors.append(f"{source}: unknown IDs: {sorted(extra)}")

    for rid, priority, description in parsed:
        entry = catalog_by_id.get(rid)
        if entry:
            if entry.get("priority") != priority:
                errors.append(f"priority drift: {rid}")
            expected_hash = hashlib.sha256("|".join([rid, priority, description.strip()]).encode("utf-8")).hexdigest()
            if baseline_by_id.get(rid) != expected_hash:
                errors.append(f"immutable baseline hash drift: {rid}")
            if entry.get("description") != description.strip():
                errors.append(f"description drift: {rid}; issue Change Request, don't silently rewrite")
        p = progress_by_id.get(rid)
        if not p:
            continue
        status = p.get("status")
        if status not in STATUSES:
            errors.append(f"unknown status for {rid}: {status}")
        if status in {"Implemented", "Verified"}:
            if not p.get("implementation_files") or not p.get("test_evidence"):
                errors.append(f"{rid} marked {status} without files and test evidence")
        if status == "Superseded" and not p.get("change_request"):
            errors.append(f"{rid} Superseded without change_request")
        if status == "Deferred" and not p.get("reason"):
            errors.append(f"{rid} Deferred without reason")

    print("Clinic SRS validation")
    print(f"Requirements in master: {len(ids)}")
    print(f"Catalog entries: {len(catalog_rows)}")
    print(f"Progress entries: {len(progress_rows)}")
    print("Statuses:", dict(Counter(x.get("status", "?") for x in progress_rows)))
    if errors:
        print("FAIL:")
        for e in errors:
            print(" -", e)
        sys.exit(1)
    print("PASS: requirement identifiers, baseline text and progress are consistent.")


if __name__ == "__main__":
    main()
