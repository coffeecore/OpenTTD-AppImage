#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-or-later
set -euo pipefail
channel="${1:?channel required}"
case "$channel" in stable|testing|nightly) ;; *) exit 2 ;; esac
root="$(cd -- "$(dirname -- "$0")/.." && pwd)"
meta="$(mktemp)"
trap 'rm -f -- "$meta"' EXIT
python3 "$root/scripts/discover.py" "$channel" > "$meta"
if [[ "$(cat "$meta")" == null ]]; then echo "No active testing release"; exit 0; fi
version="$(jq -er '.version' "$meta")"
tag="$channel-$version"
repo="${GH_REPO:?GH_REPO required}"
# Fail on API errors other than an actual 404.
if gh release view "$tag" --repo "$repo" --json assets > "$meta.release" 2> "$meta.error"; then
    if jq -e --arg name "OpenTTD-$channel-$version-x86_64.AppImage" '.assets | any(.name == $name)' "$meta.release" >/dev/null; then
        rm -f "$meta.release" "$meta.error"
        echo "$tag already published"; exit 0
    fi
    echo "Incomplete release $tag; inspect manually before retrying" >&2
    exit 1
elif ! grep -qi 'release not found\|HTTP 404' "$meta.error"; then
    cat "$meta.error" >&2; exit 1
fi
rm -f "$meta.release" "$meta.error"
bash "$root/scripts/build-appimage.sh" "$channel" "$meta"
cd "$root/dist"
flags=(--latest=false --prerelease)
[[ "$channel" != stable ]] || flags=(--latest)
# gh creates and uploads to a draft before publishing.
gh release create "$tag" --repo "$repo" --target "${GITHUB_SHA:?GITHUB_SHA required}" \
  --title "OpenTTD $version ($channel)" "${flags[@]}" \
  --notes "Unofficial x86_64 AppImage of the upstream OpenTTD $version generic Linux binary. Original corresponding OpenTTD source archive and SHA-256 checksums attached. Graphics, sounds and music can be downloaded in-game. See README for dependencies and licensing." \
  "OpenTTD-$channel-$version-x86_64.AppImage" "openttd-$version-source.tar.xz" \
  "SHA256SUMS-$channel-$version.txt" "upstream-$channel-$version.json"
if [[ "$channel" == nightly ]]; then
    # Only delete old nightly releases belonging to this project, never stable/testing.
    gh release list --repo "$repo" --limit 100 --json tagName,isDraft,publishedAt \
      | jq -r '[.[] | select(.isDraft == false and (.tagName | test("^nightly-[0-9]{8}-")))] | sort_by(.publishedAt) | reverse | .[7:] | .[].tagName' \
      | while IFS= read -r old; do
          gh release delete "$old" --repo "$repo" --cleanup-tag --yes
        done
fi
