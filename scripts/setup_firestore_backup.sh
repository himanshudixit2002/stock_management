#!/bin/bash
#
# Enable Firestore PITR, a daily managed backup schedule, and a weekly
# Coldline export in asia-south1 (Mumbai) for SmartShelfKart.
#
# This script talks to Google Cloud. It does not deploy the assistant and it
# does not touch any non-GCP host. Pass --dry-run to print every command
# without creating or changing anything.
#
# Usage:
#   bash scripts/setup_firestore_backup.sh --dry-run
#   bash scripts/setup_firestore_backup.sh
#   bash scripts/setup_firestore_backup.sh --skip-scheduler
#
# Environment (all optional):
#   PROJECT_ID          default stockmanagement-27af8
#   DATABASE_ID         default (default)
#   REGION              default asia-south1
#   BACKUP_BUCKET       default ${PROJECT_ID}-firestore-exports-asia-south1
#   BACKUP_RETENTION    default 14w   (managed backup retention, max 14w)
#   EXPORT_RETENTION_DAYS  default 2920  (8 years, GST ledger retention)
#   SCHEDULER_SA        default firestore-backup@${PROJECT_ID}.iam.gserviceaccount.com
#
set -euo pipefail

PROJECT_ID="${PROJECT_ID:-stockmanagement-27af8}"
DATABASE_ID="${DATABASE_ID:-(default)}"
REGION="${REGION:-asia-south1}"
BACKUP_BUCKET="${BACKUP_BUCKET:-${PROJECT_ID}-firestore-exports-asia-south1}"
BACKUP_RETENTION="${BACKUP_RETENTION:-14w}"
EXPORT_RETENTION_DAYS="${EXPORT_RETENTION_DAYS:-2920}"
SCHEDULER_JOB="${SCHEDULER_JOB:-firestore-weekly-export}"
SCHEDULER_SA_NAME="${SCHEDULER_SA_NAME:-firestore-backup}"
SCHEDULER_SA="${SCHEDULER_SA:-${SCHEDULER_SA_NAME}@${PROJECT_ID}.iam.gserviceaccount.com}"

DRY_RUN=0
SKIP_SCHEDULER=0

usage() {
  awk 'NR==1 { next } /^#/ { sub(/^# ?/, ""); print; next } { exit }' "$0"
}

while [ $# -gt 0 ]; do
  case "$1" in
    --dry-run) DRY_RUN=1 ;;
    --skip-scheduler) SKIP_SCHEDULER=1 ;;
    -h|--help) usage; exit 0 ;;
    *)
      echo "Unknown argument: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
  shift
done

say()  { printf '\n\033[1m%s\033[0m\n' "$*"; }
info() { printf '   %s\n' "$*"; }

run() {
  if [ "$DRY_RUN" -eq 1 ]; then
    printf '   [dry-run]'
    printf ' %q' "$@"
    printf '\n'
    return 0
  fi
  "$@"
}

need_gcloud() {
  if [ "$DRY_RUN" -eq 1 ]; then
    return 0
  fi
  if ! command -v gcloud >/dev/null 2>&1; then
    echo "gcloud is required unless --dry-run is set." >&2
    exit 1
  fi
}

database_flag() {
  printf '%s' "$DATABASE_ID"
}

pitr_enabled() {
  local state
  state=$(gcloud firestore databases describe \
    --database="$(database_flag)" \
    --project="$PROJECT_ID" \
    --format='value(pointInTimeRecoveryEnablement)' 2>/dev/null || true)
  [ "$state" = "POINT_IN_TIME_RECOVERY_ENABLED" ]
}

daily_schedule_exists() {
  local recurrences
  recurrences=$(gcloud firestore backups schedules list \
    --database="$(database_flag)" \
    --project="$PROJECT_ID" \
    --format='value(recurrence)' 2>/dev/null || true)
  printf '%s\n' "$recurrences" | grep -qi 'daily'
}

bucket_exists() {
  gcloud storage buckets describe "gs://${BACKUP_BUCKET}" \
    --project="$PROJECT_ID" >/dev/null 2>&1
}

scheduler_job_exists() {
  gcloud scheduler jobs describe "$SCHEDULER_JOB" \
    --location="$REGION" \
    --project="$PROJECT_ID" >/dev/null 2>&1
}

sa_exists() {
  gcloud iam service-accounts describe "$SCHEDULER_SA" \
    --project="$PROJECT_ID" >/dev/null 2>&1
}

need_gcloud

say "SmartShelfKart Firestore backup / DR"
info "project     : $PROJECT_ID"
info "database    : $DATABASE_ID"
info "region      : $REGION"
info "export bucket: gs://${BACKUP_BUCKET} (Coldline)"
if [ "$DRY_RUN" -eq 1 ]; then
  info "mode        : dry-run (no changes)"
fi

say "1. APIs"
run gcloud services enable \
  firestore.googleapis.com \
  storage.googleapis.com \
  cloudscheduler.googleapis.com \
  --project="$PROJECT_ID"

say "2. Point-in-time recovery (7-day window)"
if [ "$DRY_RUN" -eq 0 ] && pitr_enabled; then
  info "PITR is already enabled."
else
  run gcloud firestore databases update \
    --database="$(database_flag)" \
    --project="$PROJECT_ID" \
    --enable-pitr
fi

say "3. Daily managed backup schedule"
if [ "$DRY_RUN" -eq 0 ] && daily_schedule_exists; then
  info "A daily backup schedule already exists."
else
  run gcloud firestore backups schedules create \
    --database="$(database_flag)" \
    --project="$PROJECT_ID" \
    --recurrence=daily \
    --retention="$BACKUP_RETENTION"
fi

say "4. Coldline export bucket in ${REGION}"
if [ "$DRY_RUN" -eq 0 ] && bucket_exists; then
  info "Bucket gs://${BACKUP_BUCKET} already exists."
else
  run gcloud storage buckets create "gs://${BACKUP_BUCKET}" \
    --project="$PROJECT_ID" \
    --location="$REGION" \
    --default-storage-class=COLDLINE \
    --uniform-bucket-level-access \
    --public-access-prevention
fi

LIFECYCLE_FILE=""
cleanup() {
  if [ -n "$LIFECYCLE_FILE" ] && [ -f "$LIFECYCLE_FILE" ]; then
    rm -f "$LIFECYCLE_FILE"
  fi
}
trap cleanup EXIT

if [ "$DRY_RUN" -eq 1 ]; then
  info "[dry-run] write lifecycle JSON: delete objects older than ${EXPORT_RETENTION_DAYS} days"
  run gcloud storage buckets update "gs://${BACKUP_BUCKET}" \
    --project="$PROJECT_ID" \
    --lifecycle-file="/tmp/firestore-export-lifecycle.json"
else
  LIFECYCLE_FILE=$(mktemp)
  cat > "$LIFECYCLE_FILE" <<EOF
{
  "rule": [
    {
      "action": {"type": "Delete"},
      "condition": {"age": ${EXPORT_RETENTION_DAYS}}
    }
  ]
}
EOF
  run gcloud storage buckets update "gs://${BACKUP_BUCKET}" \
    --project="$PROJECT_ID" \
    --lifecycle-file="$LIFECYCLE_FILE"
fi

say "5. IAM for export"
PROJECT_NUMBER=""
if [ "$DRY_RUN" -eq 0 ]; then
  PROJECT_NUMBER=$(gcloud projects describe "$PROJECT_ID" --format='value(projectNumber)')
else
  PROJECT_NUMBER="PROJECT_NUMBER"
fi
FIRESTORE_AGENT="service-${PROJECT_NUMBER}@gcp-sa-firestore.iam.gserviceaccount.com"

run gcloud storage buckets add-iam-policy-binding "gs://${BACKUP_BUCKET}" \
  --member="serviceAccount:${FIRESTORE_AGENT}" \
  --role="roles/storage.objectCreator" \
  --project="$PROJECT_ID"

run gcloud storage buckets add-iam-policy-binding "gs://${BACKUP_BUCKET}" \
  --member="serviceAccount:${FIRESTORE_AGENT}" \
  --role="roles/storage.legacyBucketReader" \
  --project="$PROJECT_ID"

if [ "$SKIP_SCHEDULER" -eq 0 ]; then
  say "6. Weekly export scheduler"
  if [ "$DRY_RUN" -eq 0 ] && sa_exists; then
    info "Service account ${SCHEDULER_SA} already exists."
  else
    run gcloud iam service-accounts create "$SCHEDULER_SA_NAME" \
      --project="$PROJECT_ID" \
      --display-name="Firestore weekly export"
  fi

  run gcloud projects add-iam-policy-binding "$PROJECT_ID" \
    --member="serviceAccount:${SCHEDULER_SA}" \
    --role="roles/datastore.importExportAdmin" \
    --condition=None

  # The Firestore service agent writes to GCS; the scheduler SA only triggers :exportDocuments.

  # Parentheses in the default database id must be percent-encoded in the REST URL.
  ENCODED_DATABASE_ID=${DATABASE_ID//(/%28}
  ENCODED_DATABASE_ID=${ENCODED_DATABASE_ID//)/%29}
  EXPORT_URI="https://firestore.googleapis.com/v1/projects/${PROJECT_ID}/databases/${ENCODED_DATABASE_ID}:exportDocuments"
  # Cloud Scheduler needs a stable weekly prefix; the export API appends its
  # own timestamped folder under outputUriPrefix when the prefix is a bucket.
  MESSAGE_BODY=$(printf '{"outputUriPrefix":"gs://%s/weekly"}' "$BACKUP_BUCKET")

  if [ "$DRY_RUN" -eq 0 ] && scheduler_job_exists; then
    info "Scheduler job ${SCHEDULER_JOB} already exists; updating target."
    run gcloud scheduler jobs update http "$SCHEDULER_JOB" \
      --location="$REGION" \
      --project="$PROJECT_ID" \
      --schedule="0 3 * * 0" \
      --time-zone="Asia/Kolkata" \
      --uri="$EXPORT_URI" \
      --http-method=POST \
      --oauth-service-account-email="$SCHEDULER_SA" \
      --oauth-token-scope="https://www.googleapis.com/auth/cloud-platform" \
      --update-headers="Content-Type=application/json" \
      --message-body="$MESSAGE_BODY"
  else
    run gcloud scheduler jobs create http "$SCHEDULER_JOB" \
      --location="$REGION" \
      --project="$PROJECT_ID" \
      --schedule="0 3 * * 0" \
      --time-zone="Asia/Kolkata" \
      --uri="$EXPORT_URI" \
      --http-method=POST \
      --oauth-service-account-email="$SCHEDULER_SA" \
      --oauth-token-scope="https://www.googleapis.com/auth/cloud-platform" \
      --headers="Content-Type=application/json" \
      --message-body="$MESSAGE_BODY"
  fi
else
  say "6. Weekly export scheduler"
  info "Skipped (--skip-scheduler)."
fi

say "7. Optional one-shot export (not run automatically)"
info "gcloud firestore export gs://${BACKUP_BUCKET}/adhoc --project=${PROJECT_ID}"

say "Done"
info "Restore steps: docs/BACKUP_AND_DR.md"
if [ "$DRY_RUN" -eq 1 ]; then
  info "Re-run without --dry-run to apply. This script does not restore data."
fi
