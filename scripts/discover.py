#!/usr/bin/env python3
"""Resolve official OpenTTD download URLs and SHA-256 hashes."""
# SPDX-License-Identifier: GPL-2.0-or-later
import argparse
import json
import re
import urllib.request
from urllib.parse import urlparse
import yaml

CDN = "https://cdn.openttd.org"
def read_yaml(url):
    with urllib.request.urlopen(url, timeout=60) as response:
        return yaml.safe_load(response)

def discover(channel):
    entries = read_yaml(CDN + "/latest.yaml")["latest"]
    def matches(entry):
        folder, name = entry["folder"], entry["name"]
        if channel == "nightly":
            return re.fullmatch(r"openttd-nightlies/\d{4}", folder) and name == "master"
        return folder == "openttd-releases" and name == channel
    candidates = [e for e in entries if matches(e)]
    if not candidates and channel == "testing":
        return None
    if len(candidates) != 1:
        raise RuntimeError(f"Expected one {channel} entry, got {candidates}")
    entry = candidates[0]
    version = str(entry["version"])
    if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9.\-]*", version):
        raise ValueError(f"Unexpected version {version}")
    base = f'{CDN}/{entry["folder"]}/{version}'
    manifest = read_yaml(base + "/manifest.yaml")
    def asset(suffix):
        wanted = f"openttd-{version}-{suffix}.tar.xz"
        found = [f for f in manifest.get("files", []) + manifest.get("dev_files", []) if f["id"] == wanted]
        if len(found) != 1:
            raise RuntimeError(f"Missing or ambiguous asset {wanted}")
        digest = str(found[0]["sha256sum"]).lower()
        if not re.fullmatch(r"[0-9a-f]{64}", digest):
            raise ValueError(f"Invalid digest for {wanted}")
        return {"url": base + "/" + wanted, "sha256": digest}
    return {"channel": channel, "version": version,
            "binary": asset("linux-generic-amd64"), "source": asset("source")}

if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("channel", choices=["stable", "testing", "nightly"])
    args = parser.parse_args()
    print(json.dumps(discover(args.channel)))
