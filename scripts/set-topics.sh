#!/bin/bash
# scripts/set-topics.sh
# Replace GitHub topics on each public family repo.
# dliv-web stays without topics.
#
# Usage:
#   ./scripts/set-topics.sh

set -euo pipefail

OWNER="ltm893"

put_topics() {
  local repo="$1"
  local names="$2"
  echo "  ${repo}: ${names}"
  gh api --method PUT "repos/${OWNER}/${repo}/topics" --input - <<EOF
{"names":${names}}
EOF
}

echo "  Setting GitHub topics for ${OWNER}"

put_topics aws-cdk-cognito-s3-base '["aws-cdk","amazon-cognito","amazon-s3","typescript","authentication"]'
put_topics aws-cdk-dropbox '["aws-cdk","amazon-cognito","amazon-s3","typescript","file-manager"]'
put_topics aws-cdk-calendar '["aws-cdk","amazon-cognito","amazon-dynamodb","typescript","calendar"]'
put_topics aws-cdk-pdf-search '["aws-cdk","amazon-textract","amazon-bedrock","amazon-dynamodb","ocr","pdf-search","ai-descriptions"]'
put_topics aws-cdk-video-convert '["aws-cdk","aws-fargate","ffmpeg","amazon-s3","video-conversion"]'
put_topics amplify-web-app '["aws-amplify","amazon-cognito","javascript","static-website"]'
put_topics mileage-expense-tracker '["swift","swiftui","aws-cdk","amazon-cognito","expense-tracker"]'
put_topics ios-music-player '["swift","swiftui","ios","amazon-cognito","music-player"]'

echo "  Done. dliv-web is unchanged."
