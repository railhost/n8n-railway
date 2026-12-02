#!/usr/bin/env bash
# Pins the Dockerfile to n8n's latest stable release.
#
# n8n publishes betas and older release lines (n8n@2.x, n8n@1.x) alongside the
# current one; GitHub's "latest release" is the current stable, so the template
# follows only that. The update workflow runs this once a day.
#
# Prints a markdown summary of the change; prints nothing if nothing changed.
set -euo pipefail

DOCKERFILE="$(dirname "$0")/../Dockerfile"
REPO=n8n-io/n8n

old="$(sed -n 's/^ARG N8N_VERSION=//p' "$DOCKERFILE")"
auth=()
[ -n "${GH_TOKEN:-}" ] && auth=(-H "Authorization: Bearer $GH_TOKEN")
tag="$(curl -fsSL ${auth[@]+"${auth[@]}"} "https://api.github.com/repos/$REPO/releases/latest" \
  | sed -n 's/^  "tag_name": "\(.*\)",$/\1/p')"
new="${tag#n8n@}"

[[ "$new" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "Could not read the latest release of $REPO (got '$tag')" >&2; exit 1; }
[ "$old" = "$new" ] && exit 0
docker manifest inspect "n8nio/n8n:$new" >/dev/null || { echo "The image n8nio/n8n:$new does not exist yet" >&2; exit 1; }

sed -i.bak "s/^ARG N8N_VERSION=.*/ARG N8N_VERSION=$new/" "$DOCKERFILE" && rm -f "$DOCKERFILE.bak"
printf -- '- n8n: `%s` → `%s` ([release notes](https://github.com/%s/releases/tag/%s))\n' "$old" "$new" "$REPO" "$tag"
