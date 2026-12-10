#!/usr/bin/env python3
"""Resolve official OpenTTD archives and their published SHA-256 hashes."""
# SPDX-License-Identifier: GPL-2.0-or-later
import argparse
import json
import re
import subprocess
from html import unescape
from urllib.parse import urlparse

PAGES = {
    "stable": "https://www.openttd.org/downloads/openttd-releases/latest",
    "testing": "https://www.openttd.org/downloads/openttd-releases/testing",
    "nightly": "https://www.openttd.org/downloads/openttd-nightlies/latest",
}

def parse_page(channel, html):
    # The upstream website's _layouts/download.html uses one <li> per
    # archive, with a filename link and its corresponding checksum div.
    assets = {}
    versions = set()
    for block in re.findall(r"<li\b[^>]*>.*?</li\s*>", html, re.S | re.I):
        for url in re.findall(r'href\s*=\s*["\'](https://cdn\.openttd\.org/[^"\']+)["\']', block, re.I):
            url = unescape(url)
            path = urlparse(url).path
            match = re.fullmatch(
                r"/(openttd-releases|openttd-nightlies/\d{4})/([A-Za-z0-9][A-Za-z0-9.-]*)/openttd-\2-(linux-generic-amd64|source)\.tar\.xz",
                path,
            )
            if not match:
                continue
            folder, version, kind = match.groups()
            if (channel == "nightly") != folder.startswith("openttd-nightlies/"):
                continue
            if channel == "nightly" and not re.fullmatch(r"\d{8}-master-g[0-9a-f]+", version):
                continue
            if channel == "stable" and not re.fullmatch(r"\d+(?:\.\d+)+", version):
                continue
            if channel == "testing" and not re.fullmatch(r"\d+(?:\.\d+)+-(?:beta|RC)\d+", version, re.I):
                continue
            digest = re.search(r"sha256sum:\s*([0-9a-f]{64})(?![0-9a-f])", unescape(block), re.I)
            if not digest:
                raise RuntimeError(f"No SHA-256 for {url}")
            versions.add(version)
            key = "binary" if kind == "linux-generic-amd64" else "source"
            value = {"url": url, "sha256": digest.group(1).lower()}
            if key in assets and assets[key] != value:
                raise RuntimeError(f"Ambiguous {key} archive")
            assets[key] = value
    if len(versions) != 1 or set(assets) != {"binary", "source"}:
        raise RuntimeError(f"Could not resolve {channel} archives on official page: {versions}, {list(assets)}")
    return {"channel": channel, "version": versions.pop(), **assets}

def discover(channel):
    html = subprocess.check_output([
        "curl", "--fail", "--silent", "--show-error", "--location",
        "--retry", "3", "--connect-timeout", "20", "--max-time", "120",
        "--proto", "=https", "--proto-redir", "=https",
        "--user-agent", "OpenTTD-AppImage/1.0 (+https://github.com/coffeecore/OpenTTD-AppImage)",
        PAGES[channel],
    ], text=True)
    return parse_page(channel, html)

if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("channel", choices=PAGES)
    args = parser.parse_args()
    print(json.dumps(discover(args.channel)))
