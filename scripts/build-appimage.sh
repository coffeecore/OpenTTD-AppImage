#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-or-later
set -euo pipefail
export LC_ALL=C
root="$(cd -- "$(dirname -- "$0")/.." && pwd)"
channel="${1:?Usage: build-appimage.sh stable|testing|nightly [metadata.json]}"
case "$channel" in stable|testing|nightly) ;; *) exit 2 ;; esac
[[ "$(uname -m)" == x86_64 ]] || { echo "x86_64 host required" >&2; exit 1; }
work="$(mktemp -d)"
trap 'rm -rf -- "$work"' EXIT
out="$root/dist"
mkdir -p "$out"
if [[ $# -ge 2 ]]; then cp -- "$2" "$work/meta.json"; else python3 "$root/scripts/discover.py" "$channel" > "$work/meta.json"; fi
meta="$work/meta.json"
[[ "$(jq -r '.channel' "$meta")" == "$channel" ]]
version="$(jq -er '.version' "$meta")"
[[ "$version" =~ ^[A-Za-z0-9][A-Za-z0-9.-]*$ ]]
download() {
    local url="$1" digest="$2" dest="$3"
    [[ "$url" == https://* && "$digest" =~ ^[0-9a-f]{64}$ ]]
    local -a opts=(--fail --silent --show-error --location --retry 3 --connect-timeout 20 --max-time 600 --proto '=https' --proto-redir '=https')
    echo "Downloading $url"
    if ! curl "${opts[@]}" -o "$dest" "$url"; then
        if [[ "$url" == https://cdn.openttd.org/* ]]; then
            local mirror="https://ftpmirror2.infania.net/sites/cdn.openttd.org/${url#https://cdn.openttd.org/}"
            echo "Official CDN unavailable; trying mirror $mirror"
            curl "${opts[@]}" -o "$dest" "$mirror"
        else
            return 1
        fi
    fi
    printf '%s  %s\n' "$digest" "$dest" | sha256sum -c -
}
download "$(jq -er '.binary.url' "$meta")" "$(jq -er '.binary.sha256' "$meta")" "$work/binary.tar.xz"
source="$out/openttd-$version-source.tar.xz"
download "$(jq -er '.source.url' "$meta")" "$(jq -er '.source.sha256' "$meta")" "$source"
app="$work/OpenTTD.AppDir"
mkdir -p "$app/usr/opt/openttd"
tar -xJf "$work/binary.tar.xz" --strip-components=1 -C "$app/usr/opt/openttd"
game="$app/usr/opt/openttd"
test -x "$game/openttd"
test -d "$game/baseset"
# Keep the entire upstream layout, including bundled libraries and notices.
icon="$(find "$game" -type f -iname 'openttd.png' | sort | head -n 1)"
if [[ -z "$icon" ]]; then
    svg="$(find "$game" -type f -iname 'openttd.svg' | sort | head -n 1)"
    if [[ -z "$svg" ]]; then
        mkdir "$work/source"
        tar -xJf "$source" --strip-components=1 -C "$work/source"
        svg="$work/source/media/openttd.svg"
    fi
    test -f "$svg"
    rsvg-convert -w 256 -h 256 "$svg" > "$app/openttd-$channel.png"
else
    cp "$icon" "$app/openttd-$channel.png"
fi
cp "$app/openttd-$channel.png" "$app/.DirIcon"
name=OpenTTD
[[ "$channel" == stable ]] || name="OpenTTD (${channel^})"
cat > "$app/openttd-$channel.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=$name
Comment=Transport simulation game
Exec=openttd
Icon=openttd-$channel
Terminal=false
Categories=Game;Simulation;
X-AppImage-Version=$version
EOF
sed "s/@CHANNEL@/$channel/g" "$root/assets/AppRun" > "$app/AppRun"
chmod 755 "$app/AppRun"
# Verify dynamic linkage and version without depending on FUSE or a display.
"$app/AppRun" -h > "$work/help.txt" 2>&1 || { cat "$work/help.txt"; exit 1; }
grep -i openttd "$work/help.txt"
tool="$work/appimagetool"
download "https://github.com/AppImage/appimagetool/releases/download/1.9.1/appimagetool-x86_64.AppImage" "ed4ce84f0d9caff66f50bcca6ff6f35aae54ce8135408b3fa33abfc3cb384eb0" "$tool"
chmod 755 "$tool"
image="$out/OpenTTD-$channel-$version-x86_64.AppImage"
release_scope=latest
[[ "$channel" == stable ]] || release_scope=latest-all
update_info="gh-releases-zsync|coffeecore|OpenTTD-AppImage|$release_scope|OpenTTD-$channel-*-x86_64.AppImage.zsync"
ARCH=x86_64 APPIMAGE_EXTRACT_AND_RUN=1 "$tool" --updateinformation "$update_info" "$app" "$image"
chmod 755 "$image"
# Fail before publication if the runtime metadata or zsync sidecar is missing.
# Read the ELF section directly, as update managers do; no runtime invocation.
readelf --string-dump=.upd_info "$image" > "$work/update-info.txt"
cat "$work/update-info.txt"
actual_update_info="$(sed -n 's/^ *\[ *0\]  *//p' "$work/update-info.txt")"
if [[ "$actual_update_info" != "$update_info" ]]; then
    printf 'Update metadata mismatch: expected %s, got %s\n' "$update_info" "$actual_update_info" >&2
    exit 1
fi
# Explicit output and relative input ensure a portable Filename/URL in the header.
# Some zsyncmake versions write the automatic sidecar in the working directory.
(
    cd "$out"
    zsyncmake -u "$(basename "$image")" -o "$(basename "$image").zsync" "$(basename "$image")"
)
if [[ ! -s "$image.zsync" ]]; then
    echo "Missing zsync sidecar: $image.zsync" >&2
    exit 1
fi
python3 - "$image" <<'PYTHON'
import hashlib
import pathlib
import sys
image = pathlib.Path(sys.argv[1])
with open(str(image) + ".zsync", "rb") as stream:
    header = {}
    for line in stream:
        if not line.strip():
            break
        key, value = line.decode("ascii").strip().split(":", 1)
        header[key] = value.strip()
assert header["Filename"] == image.name, header
assert header["URL"] == image.name, header
assert int(header["Length"]) == image.stat().st_size, header
with image.open("rb") as stream:
    assert header["SHA-1"].lower() == hashlib.file_digest(stream, "sha1").hexdigest()
print("zsync filename, length and SHA-1 verified")
PYTHON
echo "Embedded update information: $actual_update_info"
# Smoke test the actual image with an isolated home.
mkdir "$work/home"
HOME="$work/home" XDG_CONFIG_HOME="$work/home/config" XDG_DATA_HOME="$work/home/data" APPIMAGE_EXTRACT_AND_RUN=1 "$image" -h > "$work/image-help.txt" 2>&1 || { cat "$work/image-help.txt"; exit 1; }
grep -i openttd "$work/image-help.txt"
cp "$meta" "$out/upstream-$channel-$version.json"
(cd "$out"; sha256sum "$(basename "$image")" "$(basename "$image.zsync")" "$(basename "$source")" > "SHA256SUMS-$channel-$version.txt")
echo "Built $image"
