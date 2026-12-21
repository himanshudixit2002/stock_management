# Firestore backup and disaster recovery

SmartShelfKart's system of record is Cloud Firestore in project
`stockmanagement-27af8`. This runbook is the India-region backup posture:
native PITR, daily managed backups, and a weekly Coldline export in
`asia-south1` (Mumbai) kept long enough for Indian GST ledger retention.

Nothing here is applied by CI. Preview with:

```bash
bash scripts/setup_firestore_backup.sh --dry-run
```

Apply from a machine that is already logged into `gcloud` with backup rights
(`roles/datastore.owner` or the backup admin roles):

```bash
bash scripts/setup_firestore_backup.sh
```

Billing must be enabled. PITR, backups, restores, and exports are billed
features.

## What to enable

### 1. Point-in-time recovery (7 days)

PITR keeps a continuous version history for seven days so a bad write can be
cloned to a new database at minute granularity.

```bash
gcloud firestore databases update \
  --database='(default)' \
  --project=stockmanagement-27af8 \
  --enable-pitr
```

Confirm:

```bash
gcloud firestore databases describe \
  --database='(default)' \
  --project=stockmanagement-27af8 \
  --format='value(pointInTimeRecoveryEnablement,earliestVersionTime)'
```

PITR does **not** include security rules. Keep `firestore.rules` in git.

### 2. Daily managed backup schedule

```bash
gcloud firestore backups schedules create \
  --database='(default)' \
  --project=stockmanagement-27af8 \
  --recurrence=daily \
  --retention=14w
```

Firestore allows one daily schedule and one weekly schedule per database.
Retention can be up to 14 weeks. Backups stay in the same location as the
source database. They do not include TTL policies or security rules.

List what you have:

```bash
gcloud firestore backups schedules list --database='(default)' --project=stockmanagement-27af8
gcloud firestore backups list --project=stockmanagement-27af8
```

### 3. Weekly GCS Coldline export (`asia-south1`)

Managed backups max out at 14 weeks. Indian GST books are retained for years
(this project uses **8 years / 2920 days** as the operational target). A weekly
export to a Coldline bucket in Mumbai covers that longer window.

The setup script creates `gs://stockmanagement-27af8-firestore-exports-asia-south1`
as Coldline, grants the Firestore service agent write access, and schedules
Sunday 03:00 Asia/Kolkata:

```bash
gcloud firestore export gs://stockmanagement-27af8-firestore-exports-asia-south1/weekly \
  --project=stockmanagement-27af8
```

Exports bill **one document read per exported document**. Those reads do not
show up on the Firestore usage page; filter Cloud Billing on the
`goog-firestoremanaged:exportimport` label.

## Restore

Always restore or clone into a **new** database ID. Do not overwrite
`(default)` until the recovered copy has been checked.

### From PITR (last 7 days)

```bash
gcloud firestore databases clone \
  --source-database='projects/stockmanagement-27af8/databases/(default)' \
  --snapshot-time='2026-12-21T10:20:00.00Z' \
  --destination-database='restore-pitr-20261221'
```

`--snapshot-time` must be a whole minute inside the PITR window.

You can also export a PITR snapshot to GCS, then import:

```bash
gcloud firestore export gs://stockmanagement-27af8-firestore-exports-asia-south1/pitr-restore \
  --project=stockmanagement-27af8 \
  --snapshot-time='2026-12-21T10:20:00.00Z'
```

### From a managed backup

```bash
gcloud firestore backups list --project=stockmanagement-27af8

gcloud firestore databases restore \
  --source-backup='projects/stockmanagement-27af8/locations/LOCATION/backups/BACKUP_ID' \
  --destination-database='restore-backup-YYYYMMDD'
```

The destination is created in the backup's location. Point a staging client at
the new database ID before any production cutover.

### From a weekly Coldline export

```bash
gcloud firestore import gs://stockmanagement-27af8-firestore-exports-asia-south1/weekly/EXPORT_FOLDER \
  --project=stockmanagement-27af8
```

Import writes into the **current** `(default)` database unless you pass a
different `--database`. Prefer importing into a fresh database, then compare
document counts for `companies`, invoices, and stock transactions.

After any restore, redeploy `firestore.rules` and `firestore.indexes.json`.
Neither PITR clones nor managed backups carry rules.

## Cost notes

List prices, USD, Standard edition. Confirm on the
[Firestore pricing](https://cloud.google.com/firestore/pricing) page before
budgeting; India (`asia-south1`) uses the same published backup SKUs as the
default table.

| Item | Approximate rate |
| :--- | :--- |
| Managed backup storage | **~$0.03–0.05 / GiB-month** (`$0.000041096` / GiB-hour ≈ `$0.03` / GiB-month) |
| PITR version history | About the same as database storage (`$0.000205479` / GiB-hour ≈ `$0.15` / GiB-month) |
| Restore or clone | `$0.20` / GiB |
| Coldline storage, `asia-south1` | ~`$0.006` / GiB-month, 90-day minimum, retrieval extra |
| Weekly export | One Firestore document read per document, plus Coldline storage |

A 2 GiB database with PITR, 14 weeks of daily backups, and weekly Coldline
exports is typically a few dollars a month, dominated by PITR history rather
than backup storage. Scale the estimate with live database size from:

```bash
gcloud firestore databases describe --database='(default)' --project=stockmanagement-27af8
```

Disable PITR with `--no-enable-pitr` if the 7-day window is not worth the
storage; keep the daily schedule and weekly export either way.
