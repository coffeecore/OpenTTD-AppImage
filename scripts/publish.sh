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
# Migrate previously published releases that do not yet have a zsync asset.
image="OpenTTD-$channel-$version-x86_64.AppImage"
existing=false
if gh release view "$tag" --repo "$repo" --json assets,isDraft > "$meta.release" 2> "$meta.error"; then
    existing=true
    if jq -e --arg image "$image" --arg source "openttd-$version-source.tar.xz" --arg sums "SHA256SUMS-$channel-$version.txt" --arg metadata "upstream-$channel-$version.json" '
        (.isDraft == false) and
        ([.assets[].name] as $names | [$image, ($image + ".zsync"), $source, $sums, $metadata] | all(. as $asset | $names | index($asset) != null))
    ' "$meta.release" >/dev/null; then
        rm -f "$meta.release" "$meta.error"
        echo "$tag already published with update metadata"; exit 0
    fi
    echo "Rebuilding $tag to add or repair embedded update metadata"
elif ! grep -qi 'release not found\|HTTP 404' "$meta.error"; then
    cat "$meta.error" >&2; exit 1
fi
rm -f "$meta.release" "$meta.error"
bash "$root/scripts/build-appimage.sh" "$channel" "$meta"
cd "$root/dist"
flags=(--latest=false --prerelease)
[[ "$channel" != stable ]] || flags=(--latest)
# Build and validate everything before replacing any existing release assets.
assets=("$image" "openttd-$version-source.tar.xz" "SHA256SUMS-$channel-$version.txt" "upstream-$channel-$version.json" "$image.zsync")
if [[ "$existing" == true ]]; then
    # Upload zsync last; a failed migration without it will be retried.
    for asset in "${assets[@]}"; do
        gh release upload "$tag" "$asset" --repo "$repo" --clobber
    done
    gh release edit "$tag" --repo "$repo" --draft=false "${flags[@]}"
else
    gh release create "$tag" --repo "$repo" --target "${GITHUB_SHA:?GITHUB_SHA required}" \
      --title "OpenTTD $version ($channel)" "${flags[@]}" \
      --notes "Unofficial x86_64 AppImage of the upstream OpenTTD $version generic Linux binary. Embedded channel-specific update information and zsync sidecar included. Original corresponding OpenTTD source archive and SHA-256 checksums attached. Graphics, sounds and music can be downloaded in-game. See README for dependencies and licensing." \
      "${assets[@]}"
fi
if [[ "$channel" == nightly ]]; then
    # Only delete old nightly releases belonging to this project, never stable/testing.
    gh release list --repo "$repo" --limit 100 --json tagName,isDraft,publishedAt \
      | jq -r '[.[] | select(.isDraft == false and (.tagName | test("^nightly-[0-9]{8}-")))] | sort_by(.publishedAt) | reverse | .[7:] | .[].tagName' \
      | while IFS= read -r old; do
          gh release delete "$old" --repo "$repo" --cleanup-tag --yes
        done
fi
