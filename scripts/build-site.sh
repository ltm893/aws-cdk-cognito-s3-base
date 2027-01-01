#!/bin/bash
# scripts/build-site.sh
# Ask for a site id, clone aws-cdk-cognito-s3-base into ~/Dev/projects/<id>/,
# and write its config.ts. Offer to deploy that base stack, then each add-on
# after its config.ts is written. Does not clone dliv-web.
# If this clone already has a real id in base/bin/config.ts, continue that site
# here and put add-ons in the sibling folder.
# S3 bucket names are unique across AWS, so a new id must leave
# <id>-public and <id>-private unused. Buckets already owned by this site are kept.
#
# Usage:
#   ./scripts/build-site.sh

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
PARENT="${NEW_SITE_PARENT:-$HOME/Dev/projects}"
GITHUB="https://github.com/ltm893"
BASE_NAME="aws-cdk-cognito-s3-base"
LEGACY_BASE_NAME="cognito-s3-stack-893"
HERE_CONFIG="${REPO_ROOT}/base/bin/config.ts"
HERE_OUTPUTS="${REPO_ROOT}/base_outputs.json"

config_field() {
  grep -E "^[[:space:]]+$2:" "$1" | head -1 | sed 's/.*"\([^"]*\)".*/\1/'
}

id_is_reserved() {
  case "$1" in
    dliv|apps-893|met893|your-id-here) return 0 ;;
    *) return 1 ;;
  esac
}

id_is_valid() {
  [[ "$1" =~ ^[a-z0-9]([a-z0-9-]{0,53}[a-z0-9])?$ ]]
}

HERE_ID=""
HERE_REGION=""
if [ -f "$HERE_CONFIG" ]; then
  HERE_ID="$(config_field "$HERE_CONFIG" id)"
  HERE_REGION="$(config_field "$HERE_CONFIG" awsRegion)"
fi
CURRENT_SITE=0
if [ -n "$HERE_ID" ] && id_is_valid "$HERE_ID" && ! id_is_reserved "$HERE_ID"; then
  CURRENT_SITE=1
fi

echo ""
echo "╔══════════════════════════════════════════════╗"
echo "║               Build your site                ║"
echo "╚══════════════════════════════════════════════╝"
echo ""
echo "  The id is the name of this site."
if [ "$CURRENT_SITE" = 1 ]; then
  echo "  This clone already uses id ${HERE_ID}."
  echo "  Press enter to keep that site, or type another id for a new folder."
  echo "  Add-ons for ${HERE_ID} go next to this repo."
else
  echo "  It becomes the folder ~/Dev/projects/<id>/"
  echo "  and the id in ${BASE_NAME}/base/bin/config.ts."
fi
echo "  The user pool is <id>-app-users."
echo "  The buckets are <id>-public and <id>-private."
echo "  S3 bucket names are unique across all AWS accounts."
echo "  The git directory inside that folder stays ${BASE_NAME}."
echo "  Deploying needs an AWS administrator account with keys installed (aws configure)."
echo ""

bucket_taken() {
  local bucket="$1"
  local err
  if err=$(aws s3api head-bucket --bucket "$bucket" 2>&1); then
    return 0
  fi
  case "$err" in
    *404*|*"Not Found"*|*NoSuchBucket*) return 1 ;;
    *403*|*Forbidden*) return 0 ;;
    *) return 1 ;;
  esac
}

site_folder_exists() {
  local id="$1"
  [ -d "${PARENT}/${id}/${BASE_NAME}/.git" ] || [ -d "${PARENT}/${id}/${LEGACY_BASE_NAME}/.git" ]
}

outputs_name_site_buckets() {
  local outputs="$1"
  local id="$2"
  [ -f "$outputs" ] || return 1
  python3 - "$outputs" "$id" <<'PY'
import json
import sys

path, site_id = sys.argv[1:]
data = json.loads(open(path).read())
storage = data.get("storage") or {}
public_bucket = str(storage.get("public_bucket") or "").strip()
private_bucket = str(storage.get("private_bucket") or "").strip()
ok = public_bucket == f"{site_id}-public" and private_bucket == f"{site_id}-private"
raise SystemExit(0 if ok else 1)
PY
}

stack_exists() {
  local id="$1"
  local region="$2"
  local status
  [ -n "$region" ] || return 1
  status="$(aws cloudformation describe-stacks \
    --stack-name "CognitoS3BaseStack-${id}" --region "$region" \
    --query "Stacks[0].StackStatus" --output text 2>/dev/null || true)"
  [ -n "$status" ] && [ "$status" != "None" ]
}

buckets_owned_by_current_site() {
  local id="$1"
  outputs_name_site_buckets "$HERE_OUTPUTS" "$id" && return 0
  if command -v aws >/dev/null 2>&1 && aws sts get-caller-identity >/dev/null 2>&1; then
    stack_exists "$id" "$HERE_REGION" && return 0
  fi
  return 1
}

while true; do
  if [ "$CURRENT_SITE" = 1 ]; then
    read -r -p "  Id [${HERE_ID}]: " ID || exit 1
    ID="$(echo "$ID" | tr -d '[:space:]')"
    if [ -z "$ID" ]; then
      ID="$HERE_ID"
    fi
  else
    read -r -p "  Id: " ID || exit 1
    ID="$(echo "$ID" | tr -d '[:space:]')"
  fi
  if ! id_is_valid "$ID"; then
    echo "  Use 1–55 characters: lowercase letters, numbers, and hyphens. Do not start or end with a hyphen."
    continue
  fi
  if id_is_reserved "$ID"; then
    echo "  '$ID' is reserved. Pick another id."
    continue
  fi
  if [ "$CURRENT_SITE" = 1 ] && [ "$ID" = "$HERE_ID" ]; then
    break
  fi
  if site_folder_exists "$ID"; then
    break
  fi
  if command -v aws >/dev/null 2>&1 && aws sts get-caller-identity >/dev/null 2>&1; then
    taken=""
    for bucket in "${ID}-public" "${ID}-private"; do
      if bucket_taken "$bucket"; then
        taken="${taken} ${bucket}"
      fi
    done
    if [ -n "$taken" ]; then
      echo "  S3 bucket names are unique across AWS. Already taken:${taken}"
      echo "  Pick another id."
      continue
    fi
  else
    echo "  ${ID}-public and ${ID}-private must be unused. S3 bucket names are unique across AWS."
  fi
  break
done

if [ "$CURRENT_SITE" = 1 ] && [ "$ID" = "$HERE_ID" ]; then
  DEST="$(cd "${REPO_ROOT}/.." && pwd)"
  BASE_REPO="$REPO_ROOT"
  if command -v aws >/dev/null 2>&1 && aws sts get-caller-identity >/dev/null 2>&1; then
    taken=""
    for bucket in "${ID}-public" "${ID}-private"; do
      if bucket_taken "$bucket"; then
        taken="${taken} ${bucket}"
      fi
    done
    if [ -n "$taken" ] && ! buckets_owned_by_current_site "$ID"; then
      echo "  S3 bucket names are unique across AWS. Already taken:${taken}"
      echo "  Those buckets do not belong to this clone."
      exit 1
    fi
  fi
else
  DEST="${PARENT}/${ID}"
  if [ -d "${DEST}/${BASE_NAME}/.git" ]; then
    BASE_REPO="${DEST}/${BASE_NAME}"
  elif [ -d "${DEST}/${LEGACY_BASE_NAME}/.git" ]; then
    BASE_REPO="${DEST}/${LEGACY_BASE_NAME}"
  else
    BASE_REPO="${DEST}/${BASE_NAME}"
  fi
fi
BASE_CONFIG="${BASE_REPO}/base/bin/config.ts"
BASE_OUTPUTS="${BASE_REPO}/base_outputs.json"

clone_repo() {
  local repo="$1"
  local target="${DEST}/${repo}"
  if [ -d "${target}/.git" ]; then
    echo "  ${repo} is already in ${DEST}"
    return
  fi
  echo ""
  echo "  Cloning ${repo}..."
  git clone --branch dev "${GITHUB}/${repo}.git" "$target"
}

fill_base_config() {
  python3 - "$BASE_CONFIG" "$ID" "$FROM_EMAIL" <<'PY'
import sys
from pathlib import Path

path, site_id, email = sys.argv[1:]
file = Path(path)
text = file.read_text()
text = text.replace("your-id-here", site_id)
text = text.replace("noreply@yourdomain.com", email)
file.write_text(text)
PY
}

fill_addon_config() {
  local repo="$1"
  python3 - "$DEST" "$repo" "$ID" "$BASE_CONFIG" "$BASE_OUTPUTS" <<'PY'
import json
import sys
from pathlib import Path

dest, repo, site_id, base_config, base_outputs = sys.argv[1:]
config = Path(dest) / repo / "backend" / "bin" / "config.ts"
text = config.read_text()
text = text.replace("your-id-here", site_id)

pool = ""
public_bucket = f"{site_id}-public"
private_bucket = f"{site_id}-private"
region = ""
outputs = Path(base_outputs)
if outputs.is_file():
    data = json.loads(outputs.read_text())
    pool = str(data.get("auth", {}).get("user_pool_id", "")).strip()
    public_bucket = str(data.get("storage", {}).get("public_bucket", "")).strip() or public_bucket
    private_bucket = str(data.get("storage", {}).get("private_bucket", "")).strip() or private_bucket
    region = str(data.get("aws_region", "")).strip()

base_text = Path(base_config).read_text() if Path(base_config).is_file() else ""
if not region:
    for line in base_text.splitlines():
        stripped = line.strip()
        if stripped.startswith("awsRegion:"):
            region = stripped.split('"')[1]
            break

if region:
    text = text.replace('awsRegion: "us-east-1"', f'awsRegion: "{region}"', 1)
if pool:
    text = text.replace('userPoolId: "us-east-1_XXXXXXXXX"', f'userPoolId: "{pool}"', 1)

if repo in ("aws-cdk-dropbox", "dropbox-893"):
    text = text.replace(f'privateBucket: "{site_id}-private"', f'privateBucket: "{private_bucket}"', 1)
    text = text.replace(f'publicBucket: "{site_id}-public"', f'publicBucket: "{public_bucket}"', 1)
elif repo in ("aws-cdk-pdf-search", "pdf-search-893"):
    import re
    docs_bucket = f"{site_id}-pdf-docs"
    text, count = re.subn(
        r'(docsBucket:\s*")[^"]*(")',
        rf"\1{docs_bucket}\2",
        text,
        count=1,
    )
    if count != 1:
        raise SystemExit("pdf-search config is missing docsBucket")
    extracts_bucket = f"{site_id}-pdf-extracts"
    text, extracts_count = re.subn(
        r'(extractsBucket:\s*")[^"]*(")',
        rf"\1{extracts_bucket}\2",
        text,
        count=1,
    )
elif repo in ("aws-cdk-video-convert", "video-convert-893"):
    text = text.replace(f'privateBucket: "{site_id}-private"', f'privateBucket: "{private_bucket}"', 1)

config.write_text(text)
print("pool-filled" if pool else "pool-missing")
PY
}

aws_keys_ready() {
  if ! command -v aws >/dev/null 2>&1 || ! aws sts get-caller-identity >/dev/null 2>&1; then
    echo "  An AWS administrator account is required, with keys installed."
    echo "  Run aws configure, then deploy again."
    return 1
  fi
  return 0
}

ensure_pdf_docs_bucket() {
  local dir="$1"
  local config="${dir}/bin/config.ts"
  local bucket region
  bucket="$(grep -E '^[[:space:]]+docsBucket:' "$config" | head -1 | sed 's/.*"\([^"]*\)".*/\1/')"
  region="$(grep -E '^[[:space:]]+awsRegion:' "$config" | head -1 | sed 's/.*"\([^"]*\)".*/\1/')"
  if [ -z "$bucket" ] || [ -z "$region" ]; then
    echo "  Could not read docsBucket and awsRegion from ${config}"
    return 1
  fi
  if [ "$bucket" = "${ID}-private" ] || [ "$bucket" = "${ID}-public" ]; then
    echo "  Archive boxes use ${ID}-pdf-docs."
    echo "  docsBucket is ${bucket}, and Dropbox lists that bucket."
    return 1
  fi
  if aws s3api head-bucket --bucket "$bucket" --region "$region" >/dev/null 2>&1; then
    echo "  Archive bucket exists: ${bucket}"
    return 0
  fi
  echo "  Creating archive bucket: ${bucket}"
  if [ "$region" = "us-east-1" ]; then
    aws s3api create-bucket --bucket "$bucket" --region "$region"
  else
    aws s3api create-bucket --bucket "$bucket" --region "$region" \
      --create-bucket-configuration "LocationConstraint=${region}"
  fi
  aws s3api put-public-access-block --bucket "$bucket" --region "$region" \
    --public-access-block-configuration BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true
  aws s3api put-bucket-encryption --bucket "$bucket" --region "$region" \
    --server-side-encryption-configuration '{"Rules":[{"ApplyServerSideEncryptionByDefault":{"SSEAlgorithm":"AES256"},"BucketKeyEnabled":true}]}'
}

offer_deploy() {
  local label="$1"
  local dir="$2"
  echo ""
  read -r -p "  Deploy ${label} now? (y/n): " DEPLOY || exit 1
  if [[ "$DEPLOY" != "y" && "$DEPLOY" != "Y" ]]; then
    echo "  Skipped deploy of ${label}."
    return 1
  fi
  if ! aws_keys_ready; then
    return 1
  fi
  if [[ "$dir" == */aws-cdk-video-convert/backend || "$dir" == */video-convert-893/backend ]]; then
    if ! command -v docker >/dev/null 2>&1 || ! docker info >/dev/null 2>&1; then
      echo "  Docker is not running. aws-cdk-video-convert builds the Fargate image locally."
      echo "  Start Docker Desktop, or run: colima start"
      echo "  Then choose 4 again."
      return 1
    fi
  fi
  if [[ "$dir" == */aws-cdk-pdf-search/backend || "$dir" == */pdf-search-893/backend ]]; then
    ensure_pdf_docs_bucket "$dir" || return 1
  fi
  echo "  Running ${dir}/scripts/deploy.sh"
  echo "  That script asks again before it creates AWS resources."
  if (cd "$dir" && ./scripts/deploy.sh); then
    echo "  Deploy finished: ${label}"
    return 0
  fi
  echo "  Deploy stopped: ${label}"
  return 1
}

write_addon() {
  local repo="$1"
  local legacy="${2:-}"
  if [ -n "$legacy" ] && [ ! -d "${DEST}/${repo}/.git" ] && [ -d "${DEST}/${legacy}/.git" ]; then
    repo="$legacy"
  fi
  local config="${DEST}/${repo}/backend/bin/config.ts"
  local example="${DEST}/${repo}/backend/bin/config.example.ts"
  clone_repo "$repo"
  if [ -f "$config" ]; then
    read -r -p "  ${repo} config.ts already exists. Replace it? (y/n): " REPLACE || exit 1
    if [[ "$REPLACE" != "y" && "$REPLACE" != "Y" ]]; then
      echo "  Left ${config} in place."
    else
      cp "$example" "$config"
      echo "  Wrote ${config}"
    fi
  else
    cp "$example" "$config"
    echo "  Wrote ${config}"
  fi
  local pool_state
  pool_state="$(fill_addon_config "$repo")"
  if [ "$pool_state" = "pool-missing" ]; then
    echo "  userPoolId is still a placeholder. The base stack has not written base_outputs.json."
    offer_deploy "the Cognito base stack" "${BASE_REPO}/base" || true
    if [ -f "$BASE_OUTPUTS" ]; then
      pool_state="$(fill_addon_config "$repo")"
    fi
  fi
  if [ "$pool_state" != "pool-filled" ]; then
    echo "  Skipped deploy of ${repo} until the base stack has a pool id."
    return
  fi
  echo "  userPoolId was copied from base_outputs.json."
  if [ "$repo" = "aws-cdk-calendar" ] || [ "$repo" = "calendar-893" ]; then
    echo "  The table defaults to ${ID}-calendar and createTable defaults to true."
    echo "  After this deploy succeeds, set createTable to false."
  fi
  if [ "$repo" = "aws-cdk-pdf-search" ] || [ "$repo" = "pdf-search-893" ]; then
    echo "  Archive boxes go to ${ID}-pdf-docs."
    echo "  Page extracts go to ${ID}-pdf-extracts."
    echo "  Dropbox lists ${ID}-private."
  fi
  offer_deploy "${repo}" "${DEST}/${repo}/backend" || true
}

if [ ! -d "${BASE_REPO}/.git" ]; then
  echo ""
  echo "  From email Cognito will use for invites."
  echo "  SES must accept this address or invite mail will not send."
  read -r -p "  From email [noreply@yourdomain.com]: " FROM_EMAIL || exit 1
  FROM_EMAIL="${FROM_EMAIL:-noreply@yourdomain.com}"

  echo ""
  echo "  Folder:     $DEST"
  echo "  Base repo:  ${BASE_REPO}"
  echo "  Config id:  $ID"
  echo "  Pool name:  ${ID}-app-users"
  echo "  From email: $FROM_EMAIL"
  echo ""
  read -r -p "  Create this base repo and config.ts? (y/n): " CONFIRM || exit 1
  if [[ "$CONFIRM" != "y" && "$CONFIRM" != "Y" ]]; then
    echo "  Cancelled."
    exit 0
  fi
  mkdir -p "$DEST"
  clone_repo "$BASE_NAME"
  cp "${BASE_REPO}/base/bin/config.example.ts" "$BASE_CONFIG"
  fill_base_config
  echo ""
  echo "  Wrote ${BASE_CONFIG}"
  offer_deploy "the Cognito base stack" "${BASE_REPO}/base" || true
else
  echo ""
  echo "  Base repo already exists: ${BASE_REPO}"
  if [ ! -f "$BASE_CONFIG" ]; then
    echo "  Base config.ts is missing. Copy the example and set id to ${ID} before choosing an add-on."
    exit 1
  fi
  echo "  Config: ${BASE_CONFIG}"
  if [ -f "$BASE_OUTPUTS" ]; then
    echo "  base_outputs.json is already written."
  else
    offer_deploy "the Cognito base stack" "${BASE_REPO}/base" || true
  fi
fi

echo ""
echo "  Add-ons. Each choice clones that repo into ${DEST} and writes its config.ts."
while true; do
  echo ""
  echo "  1) aws-cdk-dropbox"
  echo "  2) aws-cdk-calendar"
  echo "  3) aws-cdk-pdf-search"
  echo "  4) aws-cdk-video-convert  (needs aws-cdk-dropbox)"
  echo "  5) done"
  read -r -p "  Choose an add-on: " CHOICE || exit 1
  case "$CHOICE" in
    1) write_addon "aws-cdk-dropbox" "dropbox-893" ;;
    2) write_addon "aws-cdk-calendar" "calendar-893" ;;
    3) write_addon "aws-cdk-pdf-search" "pdf-search-893" ;;
    4)
      if [ ! -d "${DEST}/aws-cdk-dropbox/.git" ] && [ ! -d "${DEST}/dropbox-893/.git" ]; then
        echo "  aws-cdk-video-convert needs aws-cdk-dropbox."
        echo "  Finished MP4s open from the Dropbox file list. Choose 1 first."
      else
        write_addon "aws-cdk-video-convert" "video-convert-893"
      fi
      ;;
    5)
      echo ""
      echo "  Site folder: ${DEST}"
      echo "  After the backends are deployed, run ./scripts/setup-amplify.sh in ${BASE_REPO}."
      echo "  Done."
      exit 0
      ;;
    *)
      echo "  Choose 1, 2, 3, 4, or 5."
      ;;
  esac
done
