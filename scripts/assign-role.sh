#!/bin/bash
# scripts/assign-role.sh
# Set one Cognito user to admin or user, or put ungrouped users into user.
# Membership is exclusive: admin or user, not both.
# The pool id comes from dropbox_outputs.json, then base_outputs.json.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
CONFIG_FILE="${SITE_CONFIG_FILE:-${REPO_ROOT}/base/bin/config.ts}"
SITE_DIR="${SITE_PARENT:-$(cd "${REPO_ROOT}/.." && pwd)}"
BACKFILL=0

config_field() {
  grep -E "^[[:space:]]+$2:" "$1" | head -1 | sed 's/.*"\([^"]*\)".*/\1/'
}

json_pool_id() {
  python3 -c 'import json,sys
path=sys.argv[1]
data=json.load(open(path))
auth=data.get("auth") or {}
print(auth.get("user_pool_id") or data.get("USER_POOL_ID") or "")
' "$1"
}

find_pool_id() {
  local candidate=""
  if [ -f "${SITE_DIR}/aws-cdk-dropbox/dropbox_outputs.json" ]; then
    candidate="${SITE_DIR}/aws-cdk-dropbox/dropbox_outputs.json"
  elif [ -f "${SITE_DIR}/dropbox-893/dropbox_outputs.json" ]; then
    candidate="${SITE_DIR}/dropbox-893/dropbox_outputs.json"
  elif [ -f "${SITE_DIR}/aws-cdk-cognito-s3-base/base_outputs.json" ]; then
    candidate="${SITE_DIR}/aws-cdk-cognito-s3-base/base_outputs.json"
  elif [ -f "${SITE_DIR}/cognito-s3-stack-893/base_outputs.json" ]; then
    candidate="${SITE_DIR}/cognito-s3-stack-893/base_outputs.json"
  elif [ -f "${REPO_ROOT}/base_outputs.json" ]; then
    candidate="${REPO_ROOT}/base_outputs.json"
  fi
  if [ -z "$candidate" ]; then
    echo ""
    return 0
  fi
  json_pool_id "$candidate"
}

list_group_names() {
  aws cognito-idp admin-list-groups-for-user \
    --user-pool-id "$POOL_ID" \
    --username "$1" \
    --region "$AWS_REGION" \
    --query 'Groups[].GroupName' \
    --output text
}

user_in_group() {
  printf '%s' "$1" | grep -qw "$2"
}

set_exclusive_role() {
  local username="$1"
  local role="$2"
  local other="user"
  local current=""
  if [ "$role" = "user" ]; then
    other="admin"
  fi

  echo "  CLI: aws cognito-idp admin-list-groups-for-user --user-pool-id ${POOL_ID} --username ${username} --region ${AWS_REGION}"
  current="$(list_group_names "$username")"

  if ! user_in_group "$current" "$role"; then
    echo "  CLI: aws cognito-idp admin-add-user-to-group --user-pool-id ${POOL_ID} --username ${username} --group-name ${role} --region ${AWS_REGION}"
    aws cognito-idp admin-add-user-to-group \
      --user-pool-id "$POOL_ID" \
      --username "$username" \
      --group-name "$role" \
      --region "$AWS_REGION"
  fi
  if user_in_group "$current" "$other"; then
    echo "  CLI: aws cognito-idp admin-remove-user-from-group --user-pool-id ${POOL_ID} --username ${username} --group-name ${other} --region ${AWS_REGION}"
    aws cognito-idp admin-remove-user-from-group \
      --user-pool-id "$POOL_ID" \
      --username "$username" \
      --group-name "$other" \
      --region "$AWS_REGION"
  fi
}

list_usernames() {
  POOL_ID="$POOL_ID" AWS_REGION="$AWS_REGION" python3 - <<'PY'
import json, os, subprocess

pool = os.environ["POOL_ID"]
region = os.environ["AWS_REGION"]
token = None
while True:
    cmd = [
        "aws", "cognito-idp", "list-users",
        "--user-pool-id", pool,
        "--region", region,
        "--output", "json",
    ]
    if token:
        cmd.extend(["--pagination-token", token])
    raw = subprocess.check_output(cmd)
    data = json.loads(raw)
    for user in data.get("Users") or []:
        name = user.get("Username") or ""
        if name:
            print(name)
    token = data.get("PaginationToken") or data.get("NextToken")
    if not token:
        break
PY
}

usage() {
  echo "  Usage: ./scripts/assign-role.sh [--backfill]"
}

while [ $# -gt 0 ]; do
  case "$1" in
    --backfill) BACKFILL=1 ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "  Unknown argument: $1"
      usage
      exit 1
      ;;
  esac
  shift
done

echo ""
echo "╔══════════════════════════════════════════════╗"
echo "║           Assign a Cognito role              ║"
echo "╚══════════════════════════════════════════════╝"
echo ""

if [ ! -f "$CONFIG_FILE" ]; then
  echo "  base/bin/config.ts not found: $CONFIG_FILE"
  exit 1
fi
ID="$(config_field "$CONFIG_FILE" id)"
AWS_REGION="$(config_field "$CONFIG_FILE" awsRegion)"
if [ -z "$ID" ] || [ -z "$AWS_REGION" ]; then
  echo "  Could not read id and awsRegion from $CONFIG_FILE"
  exit 1
fi
case "$ID" in
  dliv|apps-893|met893|your-id-here|dropbox893|calendar893)
    echo "  '$ID' is a live site id. This script will not change roles there."
    exit 1
    ;;
esac

POOL_ID="$(find_pool_id)"
if [ -z "$POOL_ID" ]; then
  echo "  No user pool id found."
  echo "  Deploy the base stack so base_outputs.json exists, or deploy Dropbox."
  exit 1
fi

if ! aws sts get-caller-identity --region "$AWS_REGION" >/dev/null 2>&1; then
  echo "  An AWS administrator account is required, with keys installed."
  echo "  Run aws configure, then run this again."
  exit 1
fi

echo "  Site: ${ID}"
echo "  Pool: ${POOL_ID}"
echo "  Region: ${AWS_REGION}"
echo ""

if [ "$BACKFILL" -eq 1 ]; then
  read -r -p "  Put every ungrouped user in ${POOL_ID} into user? (y/n): " CONFIRM || exit 1
  if [[ "$CONFIRM" != "y" && "$CONFIRM" != "Y" ]]; then
    echo "  Cancelled."
    exit 1
  fi
  echo "  CLI: aws cognito-idp list-users --user-pool-id ${POOL_ID} --region ${AWS_REGION}"
  ADDED=0
  SKIPPED=0
  while IFS= read -r USERNAME; do
    [ -n "$USERNAME" ] || continue
    CURRENT="$(list_group_names "$USERNAME")"
    if user_in_group "$CURRENT" "admin" || user_in_group "$CURRENT" "user"; then
      SKIPPED=$((SKIPPED + 1))
      continue
    fi
    echo "  CLI: aws cognito-idp admin-add-user-to-group --user-pool-id ${POOL_ID} --username ${USERNAME} --group-name user --region ${AWS_REGION}"
    aws cognito-idp admin-add-user-to-group \
      --user-pool-id "$POOL_ID" \
      --username "$USERNAME" \
      --group-name user \
      --region "$AWS_REGION"
    echo "  Added ${USERNAME} to the user group."
    ADDED=$((ADDED + 1))
  done < <(list_usernames)
  echo ""
  echo "  Backfill finished. Added ${ADDED}. Already in admin or user: ${SKIPPED}."
  echo "  Assign at least one admin with ./scripts/assign-role.sh"
  echo ""
  exit 0
fi

read -r -p "  Email: " USER_EMAIL || exit 1
if ! printf '%s' "$USER_EMAIL" | grep -q '@'; then
  echo "  Email must contain @."
  exit 1
fi
read -r -p "  Role (admin/user): " ROLE || exit 1
ROLE="$(printf '%s' "$ROLE" | tr '[:upper:]' '[:lower:]')"
if [ "$ROLE" != "admin" ] && [ "$ROLE" != "user" ]; then
  echo "  Role must be admin or user."
  exit 1
fi
read -r -p "  Set ${USER_EMAIL} to ${ROLE} in ${POOL_ID}? (y/n): " CONFIRM || exit 1
if [[ "$CONFIRM" != "y" && "$CONFIRM" != "Y" ]]; then
  echo "  Cancelled."
  exit 1
fi

echo ""
set_exclusive_role "$USER_EMAIL" "$ROLE"
echo ""
echo "  ${USER_EMAIL} is now ${ROLE}. The next sign-in or token refresh puts that group in the ID token."
echo ""
