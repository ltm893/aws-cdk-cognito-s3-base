#!/bin/bash
# The README is the product page.
# Template repos in the table are GitHub links whose visible names have no 893 suffix.
# The first link matches the title. Personal hostnames stay in the final Showcase section.

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
FILE="${ROOT}/README.md"
link_re='^\[[`]?([A-Za-z0-9._-]+)[`]?\]\(https://github\.com/ltm893/([A-Za-z0-9._-]+)/?\)$'

errors=0

fail() {
  echo "FAIL: $*" >&2
  errors=$((errors + 1))
}

[ -f "$FILE" ] || fail "README.md is missing"

h1=""
first=$(sed -n '1p' "$FILE")
case "$first" in
  "# "*) h1=${first#"# "} ;;
  *) fail "first line is not a title" ;;
esac
case "$h1" in
  *893*) fail "title still carries the 893 suffix: ${h1}" ;;
esac

header_line=$(grep -n '^| Repo |' "$FILE" | head -1 | cut -d: -f1 || true)
showcase_line=$(grep -n '^## Showcase' "$FILE" | head -1 | cut -d: -f1 || true)

if [ -z "$header_line" ]; then
  fail "repo table is missing"
else
  if sed -n "1,$((header_line - 1))p" "$FILE" | grep -q 'apps-893'; then
    fail "intro still names the apps-893 folder"
  fi
fi

if [ -z "$showcase_line" ]; then
  fail "README has no ## Showcase section"
else
  if [ -n "$header_line" ] && [ "$showcase_line" -le "$header_line" ]; then
    fail "Showcase is above the repo table"
  fi
  if sed -n "$((showcase_line + 1)),\$p" "$FILE" | grep -q '^## '; then
    fail "Showcase is not the last section"
  fi
  while IFS= read -r hit; do
    [ -n "$hit" ] || continue
    line=${hit%%:*}
    if [ "$line" -lt "$showcase_line" ]; then
      fail "personal hostname is above Showcase: ${hit#*:}"
    fi
  done < <(grep -n 'dliv.com' "$FILE" || true)
  sed -n "${showcase_line},\$p" "$FILE" | grep -q 'dev.dliv.com' \
    || fail "Showcase is missing dev.dliv.com"
  sed -n "${showcase_line},\$p" "$FILE" | grep -q 'https://dliv.com' \
    || fail "Showcase is missing https://dliv.com"
fi

if [ -n "$header_line" ]; then
  seen=0
  first_text=""
  while IFS= read -r row; do
    case "$row" in
      "|"*) ;;
      *) break ;;
    esac
    compact=$(printf '%s' "$row" | tr -d ' :|-')
    [ -z "$compact" ] && continue
    seen=$((seen + 1))
    cell=$(printf '%s\n' "$row" | awk -F'|' '{gsub(/^[ \t]+|[ \t]+$/, "", $2); print $2}')
    case "$cell" in
      *dliv-web*) fail "dliv-web is in the repo table" ;;
    esac
    if [[ ! "$cell" =~ $link_re ]]; then
      fail "repo cell is not a GitHub link: ${cell}"
      continue
    fi
    text="${BASH_REMATCH[1]}"
    if [ -z "$first_text" ]; then
      first_text=$text
    fi
    case "$text" in
      *893*) fail "visible repo name still has 893: ${text}" ;;
    esac
  done < <(tail -n +"$((header_line + 1))" "$FILE")

  [ "$seen" -ge 2 ] || fail "repo table needs at least two templates"
  if [ -n "$h1" ] && [ -n "$first_text" ] && [ "$first_text" != "$h1" ]; then
    fail "first repo link ${first_text} does not match the title ${h1}"
  fi
fi

if [ "$errors" -ne 0 ]; then
  exit 1
fi

echo "readme product checks passed"
