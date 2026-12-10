# OpenTTD AppImage

Unofficial x86_64 AppImages built from the **original OpenTTD generic Linux binaries**, without recompiling or modifying the game.

## Download

See [Releases](https://github.com/coffeecore/OpenTTD-AppImage/releases).

| Channel | Upstream | Update frequency |
| --- | --- | --- |
| Stable | Latest stable | Twice daily (00:00 and 12:00 Paris time) |
| Testing | Latest beta or release candidate | Twice daily (00:00 and 12:00 Paris time) |
| Nightly | Latest master build | Twice daily (00:00 and 12:00 Paris time); seven most recent retained |

Download the AppImage matching your channel, make it executable, and run it. Install graphics (OpenGFX or OpenGFX2), sounds and music through OpenTTD's in-game downloader. No proprietary Transport Tycoon assets are included.

Stable uses the normal OpenTTD user directories. Testing and nightly use separate homes under `$XDG_DATA_HOME/openttd-appimage/` (default: `~/.local/share/openttd-appimage/`) to avoid overwriting stable saves or settings. Back up saves before moving them between channels.

## Gear Lever

Import the desired AppImage into Gear Lever. The AppImage embeds its GitHub update information and channel-specific zsync pattern, so manual configuration is normally unnecessary. Older downloads without embedded metadata can be replaced by the updated AppImage from Releases. For manual fallback, choose GitHub, repository `coffeecore/OpenTTD-AppImage`, then use the corresponding pattern:

| Channel | Release file name | Allow pre-releases |
| --- | --- | --- |
| Stable | `OpenTTD-stable-*-x86_64.AppImage` | No |
| Testing | `OpenTTD-testing-*-x86_64.AppImage` | Yes |
| Nightly | `OpenTTD-nightly-*-x86_64.AppImage` | Yes |

Stable embeds the GitHub `latest` scope; testing and nightly embed `latest-all` with separate filename patterns. Gear Lever checks recent releases when pre-releases are enabled. Other update clients may handle pre-release scopes differently. If a very old testing release falls outside its search window, download that channel manually from Releases.

## Build locally (Ubuntu 24.04)

Install the dependencies listed in [the workflow](.github/workflows/build.yml), then run:

    bash scripts/build-appimage.sh stable
    bash scripts/build-appimage.sh testing
    bash scripts/build-appimage.sh nightly

Results are written to `dist/`. The script discovers binaries and source archives through the official OpenTTD download pages and verifies SHA-256 before unpacking (a mirror is tried if the CDN download fails). It preserves the upstream archive layout and tests the AppImage using extract-and-run mode. A graphical play test is not part of CI. The generic binary may still require system libraries; this is not a guarantee of compatibility with every Linux distribution.

If FUSE is unavailable, use `APPIMAGE_EXTRACT_AND_RUN=1 ./OpenTTD-*.AppImage` (replace the wildcard with the actual filename if multiple images are installed).

## Automation

The workflow checks all three upstream channels at midnight and noon (Europe/Paris, including daylight saving time), on changes to packaging files, and via manual dispatch from the Actions tab. It skips already published versions with complete AppImage and zsync assets. Existing releases missing the zsync sidecar are rebuilt and their assets replaced. Stable and testing versions are retained; only old nightly releases created by this project are pruned. GitHub may disable schedules after prolonged repository inactivity. Re-enable them from Actions if needed.

## License and upstream

This is an independent packaging project, not affiliated with OpenTTD. Packaging scripts are GPL-2.0-or-later. OpenTTD is distributed under GPL-2.0; upstream notices and the complete upstream source archive are preserved or attached to the matching release. No changes are made to OpenTTD itself. See [OpenTTD](https://github.com/OpenTTD/OpenTTD) and its license for details. Upstream generic binary builds may include separately licensed libraries; their notices are retained.

Report packaging issues here and game issues upstream.
