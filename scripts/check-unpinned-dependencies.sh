#!/usr/bin/env bash
# Fails if a Dockerfile or Compose file breaks the AICE Docker style guide:
#   - a FROM image has no tag, or uses latest
#   - a FROM image has no @sha256: digest
#   - a FROM image is built from an ARG (contains ${)
#   - a Compose image: has no tag, or no @sha256: digest
#   - a Compose build: or context: is a remote URL without a full commit
set -euo pipefail

status=0
fail() {
  echo "$1" >&2
  status=1
}

while IFS= read -r file; do
  stages=""
  while IFS= read -r line; do
    image=$(awk '{ for (i = 2; i <= NF; i++) if ($i !~ /^--/) { print $i; exit } }' <<<"$line")
    stage=$(awk 'tolower($(NF-1)) == "as" { print $NF }' <<<"$line")
    if [[ "$image" == *'${'* ]]; then
      fail "$file: image built from an ARG: $line"
    elif [[ "$image" != "scratch" && " $stages " != *" $image "* ]]; then
      name=${image%%@*}
      if [[ "${name##*/}" != *:* || "$name" == *:latest ]]; then
        fail "$file: image has no exact tag: $line"
      elif [[ "$image" != *'@sha256:'* ]]; then
        fail "$file: image has no @sha256 digest: $line"
      fi
    fi
    stages="$stages $stage"
  done < <(grep -iE '^FROM[[:space:]]' "$file" || true)
done < <(git ls-files '*Dockerfile' '*Dockerfile.*')

while IFS= read -r file; do
  while IFS= read -r line; do
    image=$(awk '{ print $2 }' <<<"$line")
    name=${image%%@*}
    if [[ "${name##*/}" != *:* || "$name" == *:latest ]]; then
      fail "$file: Compose image has no exact tag: $line"
    elif [[ "$image" != *'@sha256:'* ]]; then
      fail "$file: Compose image has no @sha256 digest: $line"
    fi
  done < <(grep -E '^[[:space:]]*image:' "$file" || true)
  while IFS= read -r line; do
    context=$(awk '{ print $2 }' <<<"$line" | tr -d "\"'")
    if [[ "$context" =~ ^([a-z+]+://|git@|github\.com/) &&
      ! "$context" =~ \#[0-9a-f]{40}(:.*)?$ ]]; then
      fail "$file: remote build is not pinned to a full commit: $line"
    fi
  done < <(grep -E '^[[:space:]]*(build|context):' "$file" || true)
done < <(git ls-files 'compose*.y*ml' '*/*.yaml' '*/*.yml' | grep -v '^\.github/')

exit "$status"
