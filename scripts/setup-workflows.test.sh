#!/bin/bash
# Writes workflows into a temporary family folder. Does not touch the real repos.

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SCRIPT="${ROOT}/scripts/setup-workflows.sh"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

for repo in aws-cdk-cognito-s3-base aws-cdk-dropbox aws-cdk-calendar mileage-expense-tracker ios-music-player amplify-web-app; do
  mkdir -p "${TMP}/${repo}"
done
mkdir -p "${TMP}/amplify-web-app/.github/workflows"
printf 'name: keep\n' > "${TMP}/amplify-web-app/.github/workflows/test.yml"

WORKFLOW_PARENT="$TMP" "$SCRIPT" >"${TMP}/out.txt"

for repo in aws-cdk-cognito-s3-base aws-cdk-dropbox aws-cdk-calendar mileage-expense-tracker ios-music-player; do
  [ -f "${TMP}/${repo}/.github/workflows/test.yml" ] || fail "${repo} workflow was not written"
done
grep -q 'npm test' "${TMP}/aws-cdk-dropbox/.github/workflows/test.yml" || fail "dropbox workflow does not run npm test"
grep -q 'scripts/build-site.test.sh' "${TMP}/aws-cdk-cognito-s3-base/.github/workflows/test.yml" || fail "cognito workflow does not run its shell tests"
grep -q 'scripts/reset-email.test.sh' "${TMP}/aws-cdk-cognito-s3-base/.github/workflows/test.yml" || fail "cognito workflow does not check the reset email"
grep -q 'scripts/readme-product.test.sh' "${TMP}/aws-cdk-cognito-s3-base/.github/workflows/test.yml" || fail "cognito workflow does not check the product readme"
grep -q 'run_tests.sh' "${TMP}/ios-music-player/.github/workflows/test.yml" || fail "music workflow does not run run_tests.sh"
grep -q 'MileageTracker893Tests' "${TMP}/mileage-expense-tracker/.github/workflows/test.yml" || fail "mileage workflow does not name its unit tests"
[ -f "${TMP}/mileage-expense-tracker/ios/MileageTracker893/MileageTracker893.xcodeproj/xcshareddata/xcschemes/MileageTracker893.xcscheme" ] || fail "mileage scheme was not written"
grep -q 'name: keep' "${TMP}/amplify-web-app/.github/workflows/test.yml" || fail "existing web-app workflow was replaced"

WORKFLOW_PARENT="$TMP" "$SCRIPT" >"${TMP}/again.txt"
grep -q 'Workflow already present: aws-cdk-dropbox' "${TMP}/again.txt" || fail "second run rewrote dropbox"

mkdir -p "${TMP}/legacy-parent/cognito-s3-stack-893" "${TMP}/legacy-parent/dropbox-893" "${TMP}/legacy-parent/calendar-893" "${TMP}/legacy-parent/mileage-expense-tracker-893" "${TMP}/legacy-parent/music-player-893"
WORKFLOW_PARENT="${TMP}/legacy-parent" "$SCRIPT" >"${TMP}/legacy-out.txt"
[ -f "${TMP}/legacy-parent/cognito-s3-stack-893/.github/workflows/test.yml" ] || fail "legacy base folder did not receive a workflow"
[ -f "${TMP}/legacy-parent/dropbox-893/.github/workflows/test.yml" ] || fail "legacy dropbox folder did not receive a workflow"
[ -f "${TMP}/legacy-parent/calendar-893/.github/workflows/test.yml" ] || fail "legacy calendar folder did not receive a workflow"
[ -f "${TMP}/legacy-parent/mileage-expense-tracker-893/.github/workflows/test.yml" ] || fail "legacy mileage folder did not receive a workflow"
[ -f "${TMP}/legacy-parent/music-player-893/.github/workflows/test.yml" ] || fail "legacy music player folder did not receive a workflow"

echo "setup-workflows.sh checks passed"
