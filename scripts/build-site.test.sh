#!/bin/bash
# scripts/build-site.test.sh
# Answers build-site.sh prompts in a temporary folder. Does not call AWS or GitHub.

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SCRIPT="${ROOT}/scripts/build-site.sh"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

assert_eq() {
  local got="$1"
  local want="$2"
  local label="$3"
  if [ "$got" != "$want" ]; then
    fail "${label}: got '${got}', want '${want}'"
  fi
}

run_site() {
  NEW_SITE_PARENT="$TMP" PATH="$FAKE_BIN:$PATH" "$SCRIPT"
}

FAKE_BIN="${TMP}/bin"
mkdir -p "$FAKE_BIN"
cat > "${FAKE_BIN}/git" <<'EOF'
#!/bin/bash
target="${@: -1}"
mkdir -p "${target}/backend/bin" "${target}/base/bin" "${target}/.git"
cat > "${target}/base/bin/config.example.ts" <<'BASE'
export const config = {
  id: "your-id-here",
  awsRegion: "us-east-1",
  userPoolName: "your-id-here-app-users",
  fromEmail: "noreply@yourdomain.com",
};
BASE
cat > "${target}/backend/bin/config.example.ts" <<'EXAMPLE'
export const config = {
  awsRegion: "us-east-1",
  userPoolId: "us-east-1_XXXXXXXXX",
  privateBucket: "your-id-here-private",
  publicBucket: "your-id-here-public",
  docsBucket: "your-id-here-private",
  extractsBucket: "your-id-here-pdf-extracts",
};
EXAMPLE
exit 0
EOF
chmod +x "${FAKE_BIN}/git"
cat > "${FAKE_BIN}/aws" <<'EOF'
#!/bin/bash
if [ "$1" = "s3api" ] && [ "$2" = "head-bucket" ]; then
  echo "Not Found" >&2
  exit 1
fi
exit 0
EOF
chmod +x "${FAKE_BIN}/aws"

# A taken bucket name asks for another id. A no answer creates no folder.
cat > "${FAKE_BIN}/aws" <<'EOF'
#!/bin/bash
if [ "$1" = "sts" ]; then
  exit 0
fi
if [ "$1" = "s3api" ] && [ "$2" = "head-bucket" ]; then
  case "$*" in
    *taken-site-public*|*taken-site-private*) exit 0 ;;
  esac
  echo "Not Found" >&2
  exit 1
fi
exit 0
EOF
chmod +x "${FAKE_BIN}/aws"
taken_out=$(printf 'taken-site\nfree-site\n\nn\n' | run_site)
printf '%s\n' "$taken_out" | grep -q 'Already taken: taken-site-public taken-site-private' || fail "taken bucket names were accepted"
if [ -e "${TMP}/taken-site" ]; then
  fail "taken id created ${TMP}/taken-site"
fi
if [ -e "${TMP}/free-site" ]; then
  fail "cancel created ${TMP}/free-site"
fi

cat > "${FAKE_BIN}/aws" <<'EOF'
#!/bin/bash
if [ "$1" = "s3api" ] && [ "$2" = "head-bucket" ]; then
  echo "Not Found" >&2
  exit 1
fi
exit 0
EOF
chmod +x "${FAKE_BIN}/aws"

# A no answer creates no folder.
printf 'not valid\nabc-site\n\nn\n' | run_site >/dev/null
if [ -e "${TMP}/abc-site" ]; then
  fail "cancel created ${TMP}/abc-site"
fi

# An existing base with no outputs asks to deploy. No skips it.
BASE="${TMP}/abc-site/aws-cdk-cognito-s3-base"
mkdir -p "${BASE}/base/bin" "${BASE}/base/scripts" "${BASE}/.git"
cat > "${BASE}/base/bin/config.ts" <<'EOF'
export const config = {
  id: "abc-site",
  awsRegion: "us-east-1",
  fromEmail: "noreply@yourdomain.com",
};
EOF
cat > "${BASE}/base/scripts/deploy.sh" <<'EOF'
#!/bin/bash
echo deployed-base > "$(dirname "$0")/deployed-base"
exit 0
EOF
chmod +x "${BASE}/base/scripts/deploy.sh"

printf 'abc-site\nn\n5\n' | run_site >/dev/null
if [ -e "${BASE}/base/scripts/deployed-base" ]; then
  fail "answering n ran the base deploy"
fi

printf 'abc-site\ny\n5\n' | run_site >/dev/null
if [ ! -f "${BASE}/base/scripts/deployed-base" ]; then
  fail "answering y did not run the base deploy"
fi

printf 'abc-site\n4\n5\n' | run_site >/dev/null
if [ -e "${TMP}/abc-site/aws-cdk-video-convert" ]; then
  fail "video convert ran before dropbox"
fi

# Outputs let the next add-on copy the pool id and ask before its own deploy.
cat > "${BASE}/base_outputs.json" <<'EOF'
{
  "aws_region": "us-east-1",
  "auth": { "user_pool_id": "us-east-1_TESTPOOL" },
  "storage": {
    "public_bucket": "abc-site-public",
    "private_bucket": "abc-site-private"
  }
}
EOF
mkdir -p "${TMP}/abc-site/aws-cdk-dropbox/backend/scripts"
cat > "${TMP}/abc-site/aws-cdk-dropbox/backend/scripts/deploy.sh" <<'EOF'
#!/bin/bash
echo deployed-dropbox > "$(dirname "$0")/deployed-dropbox"
exit 0
EOF
chmod +x "${TMP}/abc-site/aws-cdk-dropbox/backend/scripts/deploy.sh"
rm -rf "${TMP}/abc-site/aws-cdk-dropbox/.git"

printf 'abc-site\n1\ny\n5\n' | run_site >/dev/null
CONFIG="${TMP}/abc-site/aws-cdk-dropbox/backend/bin/config.ts"
grep -q 'us-east-1_TESTPOOL' "$CONFIG" || fail "add-on config did not receive the pool id"
if [ ! -f "${TMP}/abc-site/aws-cdk-dropbox/backend/scripts/deployed-dropbox" ]; then
  fail "answering y did not run the dropbox deploy"
fi

rm -f "${TMP}/abc-site/aws-cdk-dropbox/backend/scripts/deployed-dropbox"
printf 'abc-site\n1\nn\nn\n5\n' | run_site >/dev/null
if [ -e "${TMP}/abc-site/aws-cdk-dropbox/backend/scripts/deployed-dropbox" ]; then
  fail "answering n ran the dropbox deploy"
fi

printf 'abc-site\n4\nn\n5\n' | run_site >/dev/null
VIDEO_CONFIG="${TMP}/abc-site/aws-cdk-video-convert/backend/bin/config.ts"
if [ ! -d "${TMP}/abc-site/aws-cdk-video-convert/.git" ]; then
  fail "video convert did not run after dropbox"
fi
grep -q 'us-east-1_TESTPOOL' "$VIDEO_CONFIG" || fail "video convert config did not receive the pool id"

cat > "${FAKE_BIN}/docker" <<'EOF'
#!/bin/bash
exit 1
EOF
chmod +x "${FAKE_BIN}/docker"
mkdir -p "${TMP}/abc-site/aws-cdk-video-convert/backend/scripts"
cat > "${TMP}/abc-site/aws-cdk-video-convert/backend/scripts/deploy.sh" <<'EOF'
#!/bin/bash
echo deployed-video > "$(dirname "$0")/deployed-video"
exit 0
EOF
chmod +x "${TMP}/abc-site/aws-cdk-video-convert/backend/scripts/deploy.sh"
printf 'abc-site\n4\nn\ny\n5\n' | run_site >/dev/null
if [ -e "${TMP}/abc-site/aws-cdk-video-convert/backend/scripts/deployed-video" ]; then
  fail "video convert deploy ran while Docker was down"
fi

cat > "${FAKE_BIN}/aws" <<'EOF'
#!/bin/bash
exit 1
EOF
chmod +x "${FAKE_BIN}/aws"
printf 'abc-site\n1\nn\ny\n5\n' | run_site >/dev/null
if [ -e "${TMP}/abc-site/aws-cdk-dropbox/backend/scripts/deployed-dropbox" ]; then
  fail "deploy ran without AWS keys"
fi

AWS_LOG="${TMP}/aws.log"
: > "$AWS_LOG"
cat > "${FAKE_BIN}/aws" <<EOF
#!/bin/bash
echo "\$*" >> "${AWS_LOG}"
if [ "\$1" = "s3api" ] && [ "\$2" = "head-bucket" ]; then
  exit 1
fi
exit 0
EOF
chmod +x "${FAKE_BIN}/aws"
printf 'abc-site\n3\ny\n5\n' | run_site >/dev/null 2>&1
PDF_CONFIG="${TMP}/abc-site/aws-cdk-pdf-search/backend/bin/config.ts"
grep -q 'docsBucket: "abc-site-pdf-docs"' "$PDF_CONFIG" || fail "pdf config did not use the archive bucket"
grep -q 'extractsBucket: "abc-site-pdf-extracts"' "$PDF_CONFIG" || fail "pdf config did not use the extracts bucket"
if grep -q 'docsBucket: "abc-site-private"' "$PDF_CONFIG"; then
  fail "pdf config used the Dropbox private bucket"
fi
grep -q 'create-bucket --bucket abc-site-pdf-docs' "$AWS_LOG" || fail "archive bucket was not created"
grep -q 'put-public-access-block --bucket abc-site-pdf-docs' "$AWS_LOG" || fail "archive bucket was left public"
if grep -q 'create-bucket --bucket abc-site-private' "$AWS_LOG"; then
  fail "Dropbox private bucket was created as the archive bucket"
fi

printf 'fresh-site\n\ny\nn\n5\n' | run_site >/dev/null
FRESH="${TMP}/fresh-site/aws-cdk-cognito-s3-base"
[ -d "${FRESH}/.git" ] || fail "new site did not clone aws-cdk-cognito-s3-base"
grep -q 'id: "fresh-site"' "${FRESH}/base/bin/config.ts" || fail "new site config did not set the id"
if [ -d "${TMP}/fresh-site/cognito-s3-stack-893" ]; then
  fail "new site cloned the old base directory"
fi

OLD="${TMP}/old-site/cognito-s3-stack-893"
mkdir -p "${OLD}/base/bin" "${OLD}/.git"
cat > "${OLD}/base/bin/config.ts" <<'EOF'
export const config = {
  id: "old-site",
  awsRegion: "us-east-1",
  fromEmail: "noreply@yourdomain.com",
};
EOF
printf 'old-site\nn\n5\n' | run_site >/dev/null
if [ -d "${TMP}/old-site/aws-cdk-cognito-s3-base" ]; then
  fail "legacy base was cloned again under the new name"
fi

KEPT="${TMP}/kept-site"
mkdir -p "${KEPT}/aws-cdk-cognito-s3-base/base/bin" "${KEPT}/aws-cdk-cognito-s3-base/.git"
mkdir -p "${KEPT}/dropbox-893/backend/bin" "${KEPT}/dropbox-893/.git"
cat > "${KEPT}/aws-cdk-cognito-s3-base/base/bin/config.ts" <<'EOF'
export const config = {
  id: "kept-site",
  awsRegion: "us-east-1",
  fromEmail: "noreply@yourdomain.com",
};
EOF
cat > "${KEPT}/aws-cdk-cognito-s3-base/base_outputs.json" <<'EOF'
{
  "aws_region": "us-east-1",
  "auth": { "user_pool_id": "us-east-1_KEPT" },
  "storage": {
    "public_bucket": "kept-site-public",
    "private_bucket": "kept-site-private"
  }
}
EOF
cat > "${KEPT}/dropbox-893/backend/bin/config.example.ts" <<'EOF'
export const config = {
  awsRegion: "us-east-1",
  userPoolId: "us-east-1_XXXXXXXXX",
  privateBucket: "your-id-here-private",
  publicBucket: "your-id-here-public",
};
EOF
printf 'kept-site\n1\nn\n5\n' | run_site >/dev/null
if [ -d "${KEPT}/aws-cdk-dropbox" ]; then
  fail "legacy dropbox was cloned again under the new name"
fi
grep -q 'us-east-1_KEPT' "${KEPT}/dropbox-893/backend/bin/config.ts" || fail "legacy dropbox config did not receive the pool id"

CAL="${TMP}/kept-calendar"
mkdir -p "${CAL}/aws-cdk-cognito-s3-base/base/bin" "${CAL}/aws-cdk-cognito-s3-base/.git"
mkdir -p "${CAL}/calendar-893/backend/bin" "${CAL}/calendar-893/.git"
cat > "${CAL}/aws-cdk-cognito-s3-base/base/bin/config.ts" <<'EOF'
export const config = {
  id: "kept-calendar",
  awsRegion: "us-east-1",
  fromEmail: "noreply@yourdomain.com",
};
EOF
cat > "${CAL}/aws-cdk-cognito-s3-base/base_outputs.json" <<'EOF'
{
  "aws_region": "us-east-1",
  "auth": { "user_pool_id": "us-east-1_CAL" },
  "storage": { "public_bucket": "kept-calendar-public", "private_bucket": "kept-calendar-private" }
}
EOF
cat > "${CAL}/calendar-893/backend/bin/config.example.ts" <<'EOF'
export const config = {
  awsRegion: "us-east-1",
  userPoolId: "us-east-1_XXXXXXXXX",
};
EOF
printf 'kept-calendar\n2\nn\n5\n' | run_site >/dev/null
if [ -d "${CAL}/aws-cdk-calendar" ]; then
  fail "legacy calendar was cloned again under the new name"
fi
grep -q 'us-east-1_CAL' "${CAL}/calendar-893/backend/bin/config.ts" || fail "legacy calendar config did not receive the pool id"

VID="${TMP}/kept-video"
mkdir -p "${VID}/aws-cdk-cognito-s3-base/base/bin" "${VID}/aws-cdk-cognito-s3-base/.git"
mkdir -p "${VID}/dropbox-893/.git" "${VID}/video-convert-893/backend/bin" "${VID}/video-convert-893/.git"
cat > "${VID}/aws-cdk-cognito-s3-base/base/bin/config.ts" <<'EOF'
export const config = {
  id: "kept-video",
  awsRegion: "us-east-1",
  fromEmail: "noreply@yourdomain.com",
};
EOF
cat > "${VID}/aws-cdk-cognito-s3-base/base_outputs.json" <<'EOF'
{
  "aws_region": "us-east-1",
  "auth": { "user_pool_id": "us-east-1_VID" },
  "storage": { "public_bucket": "kept-video-public", "private_bucket": "kept-video-files" }
}
EOF
cat > "${VID}/video-convert-893/backend/bin/config.example.ts" <<'EOF'
export const config = {
  awsRegion: "us-east-1",
  userPoolId: "us-east-1_XXXXXXXXX",
  privateBucket: "kept-video-private",
};
EOF
printf 'kept-video\n4\nn\n5\n' | run_site >/dev/null
if [ -d "${VID}/aws-cdk-video-convert" ]; then
  fail "legacy video convert was cloned again under the new name"
fi
grep -q 'us-east-1_VID' "${VID}/video-convert-893/backend/bin/config.ts" || fail "legacy video convert config did not receive the pool id"
grep -q 'kept-video-files' "${VID}/video-convert-893/backend/bin/config.ts" || fail "legacy video convert config did not receive the private bucket"

# A clone that already has a real id continues here. Add-ons land beside it.
HERE_PARENT="${TMP}/here-parent"
HERE="${HERE_PARENT}/aws-cdk-cognito-s3-base"
mkdir -p "${HERE}/scripts" "${HERE}/base/bin" "${HERE}/.git"
cp "$SCRIPT" "${HERE}/scripts/build-site.sh"
chmod +x "${HERE}/scripts/build-site.sh"
cat > "${HERE}/base/bin/config.ts" <<'EOF'
export const config = {
  id: "here-site",
  awsRegion: "us-east-1",
  userPoolName: "here-site-app-users",
  fromEmail: "noreply@yourdomain.com",
};
EOF
cat > "${HERE}/base_outputs.json" <<'EOF'
{
  "aws_region": "us-east-1",
  "auth": { "user_pool_id": "us-east-1_HERE" },
  "storage": {
    "public_bucket": "here-site-public",
    "private_bucket": "here-site-private"
  }
}
EOF
cat > "${FAKE_BIN}/aws" <<'EOF'
#!/bin/bash
if [ "$1" = "sts" ]; then
  exit 0
fi
if [ "$1" = "s3api" ] && [ "$2" = "head-bucket" ]; then
  case "$*" in
    *here-site-public*|*here-site-private*|*foreign-site-public*|*foreign-site-private*) exit 0 ;;
  esac
  echo "Not Found" >&2
  exit 1
fi
if [ "$1" = "cloudformation" ] && [ "$2" = "describe-stacks" ]; then
  echo "Stack with id CognitoS3BaseStack-here-site does not exist" >&2
  exit 1
fi
exit 0
EOF
chmod +x "${FAKE_BIN}/aws"
run_here() {
  NEW_SITE_PARENT="$TMP" PATH="$FAKE_BIN:$PATH" "${HERE}/scripts/build-site.sh"
}
here_out=$(printf '\n5\n' | run_here)
printf '%s\n' "$here_out" | grep -q 'This clone already uses id here-site' || fail "current clone id was not offered"
printf '%s\n' "$here_out" | grep -q "Base repo already exists: ${HERE}" || fail "current clone was not reused"
if [ -e "${TMP}/here-site" ]; then
  fail "current clone created ${TMP}/here-site"
fi

printf '\n1\nn\n5\n' | run_here >/dev/null
if [ ! -d "${HERE_PARENT}/aws-cdk-dropbox/.git" ]; then
  fail "add-on was not cloned beside the current repo"
fi
grep -q 'us-east-1_HERE' "${HERE_PARENT}/aws-cdk-dropbox/backend/bin/config.ts" || fail "current-clone dropbox config did not receive the pool id"
if [ -e "${TMP}/here-site/aws-cdk-dropbox" ]; then
  fail "add-on was cloned under ~/Dev/projects/here-site"
fi

# Taken buckets that this clone does not own are refused.
FOREIGN_PARENT="${TMP}/foreign-parent"
FOREIGN="${FOREIGN_PARENT}/aws-cdk-cognito-s3-base"
mkdir -p "${FOREIGN}/scripts" "${FOREIGN}/base/bin" "${FOREIGN}/.git"
cp "$SCRIPT" "${FOREIGN}/scripts/build-site.sh"
chmod +x "${FOREIGN}/scripts/build-site.sh"
cat > "${FOREIGN}/base/bin/config.ts" <<'EOF'
export const config = {
  id: "foreign-site",
  awsRegion: "us-east-1",
  userPoolName: "foreign-site-app-users",
  fromEmail: "noreply@yourdomain.com",
};
EOF
if printf '\n5\n' | NEW_SITE_PARENT="$TMP" PATH="$FAKE_BIN:$PATH" "${FOREIGN}/scripts/build-site.sh" >/dev/null; then
  fail "taken buckets that this clone does not own were accepted"
fi

# A current clone can keep buckets when its stack already exists.
STACK_PARENT="${TMP}/stack-parent"
STACK="${STACK_PARENT}/aws-cdk-cognito-s3-base"
mkdir -p "${STACK}/scripts" "${STACK}/base/bin" "${STACK}/.git"
cp "$SCRIPT" "${STACK}/scripts/build-site.sh"
chmod +x "${STACK}/scripts/build-site.sh"
cat > "${STACK}/base/bin/config.ts" <<'EOF'
export const config = {
  id: "stack-site",
  awsRegion: "us-east-1",
  userPoolName: "stack-site-app-users",
  fromEmail: "noreply@yourdomain.com",
};
EOF
cat > "${FAKE_BIN}/aws" <<'EOF'
#!/bin/bash
if [ "$1" = "sts" ]; then
  exit 0
fi
if [ "$1" = "s3api" ] && [ "$2" = "head-bucket" ]; then
  case "$*" in
    *stack-site-public*|*stack-site-private*) exit 0 ;;
  esac
  echo "Not Found" >&2
  exit 1
fi
if [ "$1" = "cloudformation" ] && [ "$2" = "describe-stacks" ]; then
  case "$*" in
    *CognitoS3BaseStack-stack-site*) echo "CREATE_COMPLETE"; exit 0 ;;
  esac
  exit 1
fi
exit 0
EOF
chmod +x "${FAKE_BIN}/aws"
stack_out=$(printf '\nn\n5\n' | NEW_SITE_PARENT="$TMP" PATH="$FAKE_BIN:$PATH" "${STACK}/scripts/build-site.sh")
printf '%s\n' "$stack_out" | grep -q "Base repo already exists: ${STACK}" || fail "existing stack did not keep the current clone"

echo "build-site.sh prompt checks passed"
