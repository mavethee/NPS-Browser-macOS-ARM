# NPS Browser for macOS (Apple Silicon)

Native **Apple Silicon (`arm64`)** v2.0 rewrite of [JK3Y/NPS-Browser-macOS](https://github.com/JK3Y/NPS-Browser-macOS) (archived at `v1.4.6`).

- **Platform:** macOS 14.0+ (Sonoma or later), Apple Silicon (`arm64`)
- **Dependencies:** Zero third-party Swift packages — built solely on Apple system frameworks (`SwiftUI`, `URLSession`, `CryptoKit`, `XMLParser`, `OSLog`, `UserNotifications`)
- **Bundled tools:** Native `arm64` [`lusid1/pkg2zip`](https://github.com/lusid1/pkg2zip) v2.6 (no Rosetta 2)

## Features
- **All 17 official NoPayStation catalogs:**
  - **PS Vita:** Games, DLCs, Themes, Updates, Demos
  - **PS3:** Games, DLCs, Themes, Avatars, Demos
  - **PSP:** Games, DLCs, Themes, Updates, Demos
  - **PSX:** Games
  - **PSM:** Games
- **Regions:** All Regions, `US`, `EU`, `JP`, `ASIA`, `INT`
- **Modern Library Interface:**
  - Console & Library sidebar (`PS Vita`, `PS3`, `PSP`, `PSX`, `PSM`, `Bookmarks`, `Downloads`) with live disk space meter
  - Rich **List view** with cover-art thumbnails and **Cover Grid view** (`LazyVGrid`)
  - Product-card **Inspector** with cover-art hero, direct download/progress action, one-click companion add-ons (Updates, Compatibility Packs, Related DLCs, `zRIF`/`RAP` keys), and copyable metadata
  - Full-page **Downloads** manager and **Bookmarks** view with JSON backup/restore
- **PS Vita & PS3 Updates + Related DLCs:** Fetches official Sony update packages for both PS Vita (native `CryptoKit` HMAC) and PS3, detects related DLCs per Title ID, and queues all DLCs with one click
- **Reliable Download & Extraction Engine:**
  - Enforced concurrency limit, live transfer speed & ETA, persistent pause/resume across restarts, duplicate prevention, low disk space warning, and streaming SHA-256 verification
  - Non-blocking background `pkg2zip` extraction, separate download/extraction folders, readable PS3 `.pkg` filenames, and `PS3/exdata/<ContentID>.rap` placement
- **Search & Multi-select:** Filter by Title, Title ID, Content ID, or Original Name with `||` OR syntax; select and queue multiple titles at once
- **Localization:** English (`en`), Polish (`pl`), Simplified Chinese (`zh-Hans`)

## Installation
Download `NPS-Browser-<version>-arm64.dmg` (or `.zip`) from [Releases](https://github.com/mavethee/NPS-Browser-macOS-ARM/releases), open it, and drag **NPS Browser** into **Applications**.

> Builds are ad-hoc signed (not notarized). On first launch, right-click the app and choose **Open**, or run:
> ```bash
> xattr -dr com.apple.quarantine "/Applications/NPS Browser.app"
> ```

## Building from Source
```bash
# Run unit tests
swift test

# Build & package arm64 .app (set CREATE_DMG=1 to also build the .dmg)
CREATE_DMG=1 ./scripts/package-app.sh

# Optional: rebuild bundled arm64 pkg2zip v2.6 from source
./scripts/build-pkg2zip.sh
```

You can also open [Package.swift](Package.swift) directly in Xcode.

## Storage & Removal
Catalog caches, compatibility packs, bookmarks, and the download queue are stored as JSON in `~/Library/Application Support/JK3Y.NPS-Browser/`.

```bash
rm -rf ~/Library/Application\ Support/JK3Y.NPS-Browser/
defaults delete JK3Y.NPS-Browser
```

## Changelog
See [CHANGELOG.md](CHANGELOG.md).

## Credits
- [JK3Y](https://github.com/JK3Y/NPS-Browser-macOS) — original macOS NPS Browser (`v1.0`–`v1.4.6`)
- [lusid1](https://github.com/lusid1/pkg2zip) & [mmozeiko](https://github.com/mmozeiko/pkg2zip) — `pkg2zip`
- [devnoname120](https://github.com/devnoname120/vitanpupdatelinks) — PS Vita update HMAC specification
- [L1cardo](https://github.com/L1cardo) — Simplified Chinese localization
- [mavethee](https://github.com/mavethee) — Polish localization & Apple Silicon rewrite
- Ann0ying & t3rminus — app icons
