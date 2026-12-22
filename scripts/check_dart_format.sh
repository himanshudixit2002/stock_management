#!/usr/bin/env bash
# Fail if Dart files changed in this PR/push are not formatter-clean.
#
# Generated output (lib/firebase_options*, lib/services/generated/) is skipped:
# its exact contents are owned by the generator and checked by the API
# contract drift gate, which would reject a formatter-rewritten copy.
#
# A full-tree `dart format --set-exit-if-changed` is deliberately not used:
# most of lib/ and test/ predate the formatter gate, and rewriting them in one
# commit would hide every real review. New and edited files still have to land
# formatted, so drift cannot grow.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

collect_changed() {
  if [[ "${GITHUB_EVENT_NAME:-}" == "pull_request" && -n "${GITHUB_BASE_REF:-}" ]]; then
    git fetch --no-tags --depth=1 origin "${GITHUB_BASE_REF}" >/dev/null 2>&1 || true
    git diff --name-only --diff-filter=ACMR "origin/${GITHUB_BASE_REF}...HEAD" -- '*.dart'
  elif [[ -n "${FORMAT_BASE:-}" ]]; then
    git diff --name-only --diff-filter=ACMR "${FORMAT_BASE}" -- '*.dart'
  elif git rev-parse --verify HEAD~1 >/dev/null 2>&1; then
    git diff --name-only --diff-filter=ACMR HEAD~1 HEAD -- '*.dart'
  else
    git ls-files '*.dart'
  fi
}

files=()
while IFS= read -r line; do
  [[ -n "$line" ]] && files+=("$line")
done < <(collect_changed | awk 'NF && $0 !~ /^lib\/firebase_options/ && $0 !~ /^lib\/services\/generated\// { print }')

if [[ ${#files[@]} -eq 0 ]]; then
  echo "No Dart files changed; format gate skipped."
  exit 0
fi

existing=()
for f in "${files[@]}"; do
  [[ -f "$f" ]] && existing+=("$f")
done

if [[ ${#existing[@]} -eq 0 ]]; then
  echo "Changed Dart paths are gone from the tree; format gate skipped."
  exit 0
fi

echo "Checking dart format on ${#existing[@]} changed file(s):"
printf '  %s\n' "${existing[@]}"
dart format --output=none --set-exit-if-changed "${existing[@]}"
