#!/bin/bash
# scripts/assign-role.test.sh
# Answers assign-role.sh against a fake AWS CLI. Does not call AWS.

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
AWS_LOG="${TMP}/aws.log"
GROUP_STATE="${TMP}/groups"
export AWS_LOG GROUP_STATE

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

FAKE_BIN="${TMP}/bin"
mkdir -p "$FAKE_BIN"
cat > "${FAKE_BIN}/aws" <<'EOF'
#!/bin/bash
printf '%s\n' "$*" >> "$AWS_LOG"

username=""
group=""
prev=""
for arg in "$@"; do
  if [ "$prev" = "--username" ]; then
    username="$arg"
  fi
  if [ "$prev" = "--group-name" ]; then
    group="$arg"
  fi
  prev="$arg"
done

state_file() {
  printf '%s' "${GROUP_STATE}/$1"
}

read_groups() {
  local file
  file="$(state_file "$1")"
  if [ -f "$file" ]; then
    cat "$file"
  fi
}

write_groups() {
  mkdir -p "$GROUP_STATE"
  printf '%s\n' "$2" > "$(state_file "$1")"
}

if [[ "$*" == *get-caller-identity* ]]; then
  exit 0
fi
if [[ "$*" == *list-users* ]]; then
  echo '{"Users":[{"Username":"plain@example.com"},{"Username":"boss@example.com"},{"Username":"member@example.com"}]}'
  exit 0
fi
if [[ "$*" == *admin-list-groups-for-user* ]]; then
  groups="$(read_groups "$username" | tr '\n' '\t' | sed 's/[[:space:]]*$//')"
  printf '%s\n' "$groups"
  exit 0
fi
if [[ "$*" == *admin-add-user-to-group* ]]; then
  current="$(read_groups "$username")"
  if ! printf '%s\n' "$current" | grep -qx "$group"; then
    printf '%s\n' "$current" "$group" | sed '/^$/d' > "$(state_file "$username")"
  fi
  exit 0
fi
if [[ "$*" == *admin-remove-user-from-group* ]]; then
  current="$(read_groups "$username")"
  printf '%s\n' "$current" | grep -vx "$group" | sed '/^$/d' > "$(state_file "$username")"
  exit 0
fi
exit 0
EOF
chmod +x "${FAKE_BIN}/aws"

mkdir -p "${TMP}/site/aws-cdk-cognito-s3-base/base/bin" "${TMP}/site/aws-cdk-dropbox" "$GROUP_STATE"
cat > "${TMP}/site/aws-cdk-cognito-s3-base/base/bin/config.ts" <<'EOF'
export const config = {
  id: "abc-site",
  awsRegion: "us-east-1",
};
EOF
cat > "${TMP}/site/aws-cdk-dropbox/dropbox_outputs.json" <<'EOF'
{ "auth": { "user_pool_id": "us-east-1_POOL" } }
EOF

run_assign() {
  SITE_CONFIG_FILE="${TMP}/site/aws-cdk-cognito-s3-base/base/bin/config.ts" \
  SITE_PARENT="${TMP}/site" \
  PATH="${FAKE_BIN}:$PATH" \
  "${ROOT}/scripts/assign-role.sh" "$@"
}

cat > "${TMP}/live-config.ts" <<'EOF'
export const config = { id: "apps-893", awsRegion: "us-east-1" };
EOF
: > "$AWS_LOG"
if SITE_CONFIG_FILE="${TMP}/live-config.ts" PATH="${FAKE_BIN}:$PATH" "${ROOT}/scripts/assign-role.sh" >/dev/null 2>&1; then
  fail "assign-role ran for the live id"
fi
if [ -s "$AWS_LOG" ]; then
  fail "live id called AWS"
fi

: > "$AWS_LOG"
if printf 'person@example.com\nowner\ny\n' | run_assign >/dev/null 2>&1; then
  fail "invalid role was accepted"
fi
if grep -q 'admin-add-user-to-group' "$AWS_LOG"; then
  fail "invalid role changed a group"
fi

printf 'user\n' > "${GROUP_STATE}/person@example.com"
: > "$AWS_LOG"
output="$(printf 'person@example.com\nadmin\ny\n' | run_assign)"
grep -q 'admin-add-user-to-group' "$AWS_LOG" || fail "admin group was not added"
grep -q -- '--group-name admin' "$AWS_LOG" || fail "admin was not the added group"
grep -q 'admin-remove-user-from-group' "$AWS_LOG" || fail "user group was not removed"
grep -q -- '--group-name user' "$AWS_LOG" || fail "user was not the removed group"
grep -q 'us-east-1_POOL' "$AWS_LOG" || fail "pool id was not used"
printf '%s\n' "$output" | grep -q 'is now admin' || fail "admin assignment was not reported"
grep -qx 'admin' "${GROUP_STATE}/person@example.com" || fail "admin membership was not exclusive"

printf 'admin\n' > "${GROUP_STATE}/person@example.com"
: > "$AWS_LOG"
output="$(printf 'person@example.com\nuser\ny\n' | run_assign)"
grep -q -- '--group-name user' "$AWS_LOG" || fail "user group was not added"
grep -q 'admin-remove-user-from-group' "$AWS_LOG" || fail "admin group was not removed"
printf '%s\n' "$output" | grep -q 'is now user' || fail "user assignment was not reported"
grep -qx 'user' "${GROUP_STATE}/person@example.com" || fail "user membership was not exclusive"

rm -f "${GROUP_STATE}/plain@example.com"
printf 'admin\n' > "${GROUP_STATE}/boss@example.com"
printf 'user\n' > "${GROUP_STATE}/member@example.com"
: > "$AWS_LOG"
output="$(printf 'y\n' | run_assign --backfill)"
grep -q 'list-users' "$AWS_LOG" || fail "backfill did not list users"
grep -q -- '--username plain@example.com --group-name user' "$AWS_LOG" || fail "ungrouped user was not added to user"
if grep -q -- '--username boss@example.com --group-name user' "$AWS_LOG"; then
  fail "backfill moved an admin into user"
fi
if grep -q -- '--username member@example.com --group-name user' "$AWS_LOG"; then
  fail "backfill rewrote a user already in user"
fi
printf '%s\n' "$output" | grep -q 'Added 1' || fail "backfill count was wrong"
grep -qx 'user' "${GROUP_STATE}/plain@example.com" || fail "ungrouped user is still ungrouped"
grep -qx 'admin' "${GROUP_STATE}/boss@example.com" || fail "admin lost the admin group"

rm -f "${TMP}/site/aws-cdk-dropbox/dropbox_outputs.json"
cat > "${TMP}/site/aws-cdk-cognito-s3-base/base_outputs.json" <<'EOF'
{ "auth": { "user_pool_id": "us-east-1_BASEPOOL" } }
EOF
printf 'user\n' > "${GROUP_STATE}/base@example.com"
: > "$AWS_LOG"
output="$(printf 'base@example.com\nadmin\ny\n' | run_assign)"
grep -q 'us-east-1_BASEPOOL' "$AWS_LOG" || fail "base_outputs.json pool id was not used"

echo "assign-role checks passed"
