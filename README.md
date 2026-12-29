# MeshDrop

**AirDrop for everyone — cross-platform, peer-to-peer LAN file & text sharing.**
Devices on the same network discover each other automatically; pick a target and
send a note or a batch of files. **Every client is natively implemented** — no
Electron, Flutter, or React Native — for the best performance and platform feel.

[![Download on the App Store](https://img.shields.io/badge/App_Store-MeshDrop-0D96F6?style=flat&logo=apple&logoColor=white)](https://apps.apple.com/cn/app/meshdrop/id6772689903)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)
![Platforms](https://img.shields.io/badge/platforms-macOS%20·%20iOS%20·%20Android%20·%20Windows%20·%20Linux%20·%20Web-blue)

**English** · [简体中文](README.zh-CN.md)

---

## Screenshots

<table>
  <tr>
    <td align="center"><img src="screenshots/macos-discovery-dark.png" width="420"><br><sub>macOS · discovery</sub></td>
    <td align="center"><img src="screenshots/macos-dragdrop-light.png" width="420"><br><sub>macOS · drag &amp; drop to send</sub></td>
  </tr>
  <tr>
    <td align="center"><img src="screenshots/linux-gui-chat-dark.png" width="420"><br><sub>Linux (GTK4) · chat</sub></td>
    <td align="center"><img src="screenshots/macos-pairing-dark.png" width="420"><br><sub>macOS · TOFU pairing</sub></td>
  </tr>
  <tr>
    <td align="center"><img src="screenshots/ios-rich-chat-dark.png" width="205"><br><sub>iOS · rich chat &amp; media</sub></td>
    <td align="center"><img src="screenshots/android-phone-discovery-dark.png" width="200"><br><sub>Android · discovery</sub></td>
  </tr>
</table>

> Wearables too: Apple Watch & Wear OS act as companions to the phone app
> (`screenshots/applewatch-nearby-dark.png`).

## Features

- **Zero setup, zero servers** — mDNS / DNS-SD discovery + direct TCP. No signaling
  server, no cloud relay, no account, no internet required.
- **Send text or files** to any device on the LAN, with a full offer / accept /
  reject / cancel flow.
- **Resumable transfers** — interrupted file transfers resume from where they stopped
  (`FILE_ACCEPT.resume_offset`).
- **Trust on first use (TOFU)** — first connection asks you to confirm the peer's
  fingerprint; trusted devices are remembered, SSH `known_hosts`-style.
- **Native on every platform** — SwiftUI, Jetpack Compose, WinUI 3, GTK4/ratatui,
  React — each client follows its platform's HIG.
- **Browser access** — desktop clients expose a built-in Web Gateway (TLS 1.3,
  self-signed) so a browser on the LAN can join.
- **Wearable companions** — Apple Watch (WatchConnectivity) and Wear OS
  (Wearable Data Layer) bridge to the phone app.
- **Share integration** — iOS Share Extension and Android Share Target.

## Download / Install

| Platform | How to get it |
| --- | --- |
| **iOS / iPadOS / macOS / watchOS** | [**App Store**](https://apps.apple.com/cn/app/meshdrop/id6772689903) |
| **Windows 10 1809+ / Windows 11** | [**Microsoft Store**](https://apps.microsoft.com/detail/9p08d0srnpz2) (1.2.0 live; 1.3.3 in certification) · [GitHub Releases](https://github.com/chenqi92/share/releases) (1.3.3 x64 / ARM64 portable ZIPs, runtimes included) |
| Android / Wear OS | [GitHub Releases](https://github.com/chenqi92/share/releases) · signed 1.3.3 APKs |
| Linux desktop / terminal | [GitHub Releases](https://github.com/chenqi92/share/releases) · 1.3.3 x64 / ARM64, desktop `.deb` / `.tar.gz` and standalone TUI `.tar.gz` |
| Web | [GitHub Releases](https://github.com/chenqi92/share/releases) · 1.3.3 static bundle, connects through a desktop Gateway |
| macOS direct download | [GitHub Releases](https://github.com/chenqi92/share/releases) · signed, notarized 1.3.3 universal ZIP |

## Platforms

| Platform | Stack | Status |
| --- | --- | --- |
| macOS | SwiftUI + Network.framework | Shipped on App Store & notarized 1.3.3 universal ZIP |
| iOS 17+ / iPadOS | SwiftUI + Network.framework | Shipped on the App Store |
| iOS 26 | + Liquid Glass (`.glassEffect()`) | UI wired |
| watchOS | SwiftUI + WatchConnectivity bridge to iPhone | Companion bridge |
| Android | Jetpack Compose + `NsdManager` | 1.3.3 signed APK + unit/screenshot tests |
| Wear OS | Compose for Wear + Wearable Data Layer bridge to Android | 1.3.3 signed APK |
| Windows 10 1809+ / Windows 11 | WinUI 3 (.NET 8) + `Makaretu.Dns` + Bouncy Castle TLS | Shipped on Microsoft Store (1.2.0 live; 1.3.3 x64 / ARM64 MSIX in certification) |
| Linux GUI | Rust + gtk4-rs + libadwaita + `mdns-sd` | 1.3.3 `.deb` / `.tar.gz` + core tests |
| Linux TUI | Rust + ratatui + `mdns-sd` | 1.3.3 `.tar.gz` + unit tests |
| Web | React + Vite, via the Gateway bridge | 1.3.3 bundle; mock only with explicit `?mock=1` |

> **Versioning:** Cross-platform source and GitHub Releases are at `1.3.3`. Apple is live on the
> App Store; Windows `1.2.0` is live on the Microsoft Store with the `1.3.3` update currently in
> Store certification. Apple, Windows, Android, and Linux native clients (`1.1+` / `1.3+`) share
> text and files over TLS 1.3 with mutual device authentication on the same LAN (or configured
> cross-subnet unicast ranges); Windows does not support Apple peer-to-peer Wi-Fi or Bluetooth transfer.
>
> **Bundle identifiers are per-platform, not unified:** Apple = `com.welape.landrop`,
> Android and Wear OS use the same application ID, `com.welape.meshdrop`, for the companion bridge.

## How it works

Every client implements one self-designed, language-agnostic protocol
(see [protocol/](protocol/README.md)):

1. **Discovery** — advertise/browse `_meshdrop._tcp` over mDNS / DNS-SD.
2. **Connect & handshake** — TCP framing + `HELLO` / `HELLO_ACK` with version
   negotiation.
3. **Pair** — on first contact the receiver confirms the sender's fingerprint (TOFU);
   trusted devices skip this afterwards.
4. **Transfer** — `TEXT`, or `FILE_OFFER → ACCEPT → CHUNK → COMPLETE` with SHA-256
   integrity check and resume support.

Desktop clients additionally run a Web Gateway (TLS 1.3 self-signed cert + WebSocket
control channel + multipart upload) so browsers can join from the LAN
(see [protocol/companion-bridges.md](protocol/companion-bridges.md)).

## Security status

- Current Apple, Android, Windows and Linux native clients require **TLS 1.3 with mutual device authentication**.
  Transport certificates are bound to each device's Ed25519 identity; older
  plaintext clients cannot connect.
- Windows includes Bouncy Castle to provide TLS 1.3 on Windows 10 as well as 11.
- Compare fingerprints on first pairing. mDNS discovery alone does not establish trust.
- Apple Watch and Wear OS use their encrypted phone companion channels. The phone sends and receives as the native peer.
- The browser Web Gateway uses separate self-signed HTTPS and pairing codes.

See [protocol/security.md](protocol/security.md) for the certificate and trust model.

## Automated releases

The [`Release` workflow](.github/workflows/release.yml) runs when a `vMAJOR.MINOR.PATCH` tag is pushed, or can be rerun manually for an existing tag.
Before tagging, synchronize `VERSION`, the Windows project and MSIX manifest, and macOS / iOS `MARKETING_VERSION`; increment the Apple build number.
The workflow rejects mismatched versions and tags that are not part of `main`.

```bash
python3 scripts/check-release-version.py v1.1.2
git tag v1.1.2
git push origin v1.1.2
```

The workflow builds every distribution channel and requires all 16 assets before publication:
Windows x64 / ARM64 portable ZIPs and Store MSIX packages; signed Android / Wear OS APKs and AABs;
a signed, notarized macOS universal ZIP; Linux x64 / ARM64 desktop DEBs, desktop archives and terminal archives; and the Web bundle.
Apple device builds cover iOS (including Watch) and macOS, both available on the App Store.
Generated `CHANGELOG.md`, `SHA256SUMS.txt` and `release-manifest.json` accompany the downloads.
Tags ending in `-rc.N`, `-beta.N`, or `-alpha.N` produce prereleases.

Rerunning a published tag supplements missing assets without replacing its existing binaries or moving the tag.
Android signing and macOS signing/notarization must be configured before a new release; missing credentials fail the job.
See [release configuration](docs/RELEASING.md) for signing Secrets, package requirements and the component version policy.
Store submission and review remain separate from GitHub publication.

## Build from source

Each platform subdirectory has its own README with prerequisites and steps:

- [apple/README.md](apple/README.md) — Swift Package `MeshDropKit` + the Apple apps.
  Requires macOS + Xcode + [XcodeGen](https://github.com/yonaskolb/XcodeGen)
  (`xcodegen generate` per target). **The committed `DEVELOPMENT_TEAM` is the original
  author's Apple team — forks must replace it with their own** to sign/run.
- [android/README.md](android/README.md) — Gradle (AGP 8.13.2, Kotlin 2.4.0, JDK 17+; project targets Java 17).
- [wearos/README.md](wearos/README.md) — Wear OS (Gradle).
- [windows/README.md](windows/README.md) — .NET 8 + Windows App SDK (build on Windows).
- [linux/README.md](linux/README.md) — Cargo workspace (Rust + GTK4 + ratatui).
- [web/README.md](web/README.md) — React + Vite (`npm install && npm run build`).

A convenience script runs whatever the current machine can build/test:

```bash
./scripts/verify-local.sh
```

## Project layout

```
share/
├── protocol/   # Protocol spec (language-agnostic) — the source of truth for all clients
├── prompts/    # Development prompt templates and generated/backend/ snapshots
├── apple/      # Swift Package MeshDropKit + macOS / iOS / iPadOS / watchOS
├── android/    # Gradle project (Kotlin + Compose)
├── wearos/     # Wear OS (Kotlin)
├── windows/    # .NET 8 + WinUI 3 solution
├── linux/      # Cargo workspace (Rust + GTK4 + ratatui)
└── web/        # React + Vite
```

See [prompts/README.md](prompts/README.md) for the prompt index and export commands.

## Roadmap (v0.2)

- End-to-end application-layer encryption (X25519 + ChaCha20-Poly1305, on top of TLS)
- Recursive / batch folder transfer
- Clipboard sharing across all clients (the `CLIPBOARD` message type already exists)
- Push notifications to wake the receiver
- Upgrade Linux identity storage to libsecret (Android already uses EncryptedSharedPreferences)

## Contributing

Issues and pull requests are welcome. The [protocol/](protocol/README.md) spec is the
source of truth — keep clients conformant to it. Note that the per-platform native
toolchains differ (Xcode / Gradle / .NET / Cargo / npm); build the platform you touch
before opening a PR, and replace any signing identity (e.g. Apple `DEVELOPMENT_TEAM`)
with your own.

## License

[MIT](LICENSE) © 2026 chenqi92
