# MeshDrop

**人人可用的 AirDrop —— 跨平台、点对点的局域网文件与文本分享。**
同一网段内的设备自动互相发现，点选目标即可发送一段文字或一组文件。**所有端原生实现**
—— 不走 Electron / Flutter / React Native —— 保证最佳性能与平台体验。

[![Download on the App Store](https://img.shields.io/badge/App_Store-MeshDrop-0D96F6?style=flat&logo=apple&logoColor=white)](https://apps.apple.com/cn/app/meshdrop/id6772689903)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)
![Platforms](https://img.shields.io/badge/platforms-macOS%20·%20iOS%20·%20Android%20·%20Windows%20·%20Linux%20·%20Web-blue)

[English](README.md) · **简体中文**

---

## 截图

<table>
  <tr>
    <td align="center"><img src="screenshots/macos-discovery-dark-zh.png" width="420"><br><sub>macOS · 设备发现</sub></td>
    <td align="center"><img src="screenshots/macos-dragdrop-light-zh.png" width="420"><br><sub>macOS · 拖拽发送</sub></td>
  </tr>
  <tr>
    <td align="center"><img src="screenshots/linux-gui-chat-dark-zh.png" width="420"><br><sub>Linux (GTK4) · 对话</sub></td>
    <td align="center"><img src="screenshots/macos-pairing-dark-zh.png" width="420"><br><sub>macOS · TOFU 配对</sub></td>
  </tr>
  <tr>
    <td align="center"><img src="screenshots/ios-rich-chat-dark-zh.png" width="205"><br><sub>iOS · 富文本与媒体</sub></td>
    <td align="center"><img src="screenshots/android-phone-discovery-dark.png" width="200"><br><sub>Android · 设备发现</sub></td>
  </tr>
</table>

> 还有可穿戴端：Apple Watch 与 Wear OS 作为手机 App 的 companion
> （`screenshots/applewatch-nearby-dark-zh.png`）。

## 功能

- **零配置、零服务器** —— mDNS / DNS-SD 发现 + 直连 TCP。无信令服务器、无云转发、
  无需账号、无需联网。
- **发送文字或文件** 给局域网内任意设备，完整的 offer / accept / reject / cancel 流程。
- **断点续传** —— 传输中断后从断点继续（`FILE_ACCEPT.resume_offset`）。
- **首次信任（TOFU）** —— 首次连接需确认对端指纹；已信任设备会被记住，类 SSH
  `known_hosts` 模型。
- **各端原生** —— SwiftUI、Jetpack Compose、WinUI 3、GTK4/ratatui、React，每端遵循
  平台 HIG。
- **浏览器接入** —— 桌面端内置 Web Gateway（TLS 1.3 自签证书），局域网内浏览器可加入。
- **可穿戴 companion** —— Apple Watch（WatchConnectivity）与 Wear OS（Wearable Data
  Layer）桥接到手机 App。
- **系统分享集成** —— iOS Share Extension 与 Android Share Target。

## 下载 / 安装

| 平台 | 获取方式 |
| --- | --- |
| **iOS / iPadOS / macOS / watchOS** | [**App Store**](https://apps.apple.com/cn/app/meshdrop/id6772689903) |
| **Windows 10 1809+ / Windows 11** | [**Microsoft Store**](https://apps.microsoft.com/detail/9p08d0srnpz2)（1.2.0 已上架；1.3.3 正在商店认证） · [GitHub Releases](https://github.com/chenqi92/share/releases)（1.3.3 x64 / ARM64 便携 ZIP，含运行时） |
| Android / Wear OS | [GitHub Releases](https://github.com/chenqi92/share/releases) · 正式密钥签名的 1.3.3 APK |
| Linux 桌面 / 终端 | [GitHub Releases](https://github.com/chenqi92/share/releases) · 1.3.3 x64 / ARM64，桌面 `.deb` / `.tar.gz` 与独立终端 `.tar.gz` |
| Web | [GitHub Releases](https://github.com/chenqi92/share/releases) · 1.3.3 静态站点包，通过桌面 Gateway 连接 |
| macOS 直接下载 | [GitHub Releases](https://github.com/chenqi92/share/releases) · 已签名和公证的 1.3.3 通用 ZIP |

## 平台覆盖

| 平台 | 技术栈 | 状态 |
| --- | --- | --- |
| macOS | SwiftUI + Network.framework | 已上架 App Store 及公证 1.3.3 通用 ZIP |
| iOS 17+ / iPadOS | SwiftUI + Network.framework | 已上架 App Store |
| iOS 26 | + Liquid Glass (`.glassEffect()`) | UI 已接入 |
| watchOS | SwiftUI + WatchConnectivity 桥到 iPhone | companion bridge |
| Android | Jetpack Compose + `NsdManager` | 1.3.3 正式签名 APK + 单元/截图测试 |
| Wear OS | Compose for Wear + Wearable Data Layer 桥到 Android | 1.3.3 正式签名 APK |
| Windows 10 1809+ / Windows 11 | WinUI 3 (.NET 8) + `Makaretu.Dns` + Bouncy Castle TLS | 已上架 Microsoft Store（1.2.0 在线；1.3.3 x64 / ARM64 MSIX 正在商店认证） |
| Linux GUI | Rust + gtk4-rs + libadwaita + `mdns-sd` | 1.3.3 `.deb` / `.tar.gz` + core 测试 |
| Linux TUI | Rust + ratatui + `mdns-sd` | 1.3.3 `.tar.gz` + 单测通过 |
| Web | React + Vite，通过 Gateway 桥接 | 1.3.3 静态包；仅显式 `?mock=1` 才进入 mock |

> **版本现状：** 全平台源码与 GitHub Releases 已统一至 `1.3.3`。Apple 已上架 App Store；
> Windows `1.2.0` 已在 Microsoft Store 正式上线，`1.3.3` 更新已提交 Microsoft Store 认证审核。
> Apple、Windows、Android 与 Linux 原生客户端均通过 TLS 1.3 双向设备认证在同一局域网（或已配置的跨子网单播网段）
> 互传文字与文件；Windows 不支持 Apple 点对点 Wi-Fi 或蓝牙传输。
>
> **Bundle identifier 按平台各自命名，并非全局统一：** Apple = `com.welape.landrop`，
> Android 和 Wear OS 共用 `com.welape.meshdrop` 应用 ID 以连接配对手机。

## 工作原理

各端实现同一份自研、语言无关的协议（见 [protocol/](protocol/README.md)）：

1. **发现** —— 通过 mDNS / DNS-SD 广播/浏览 `_meshdrop._tcp`。
2. **连接与握手** —— TCP framing + `HELLO` / `HELLO_ACK`，带版本协商。
3. **配对** —— 首次接触时接收端确认发送端指纹（TOFU）；之后已信任设备跳过。
4. **传输** —— `TEXT`，或 `FILE_OFFER → ACCEPT → CHUNK → COMPLETE`，带 SHA-256 校验与
   断点续传。

桌面端额外运行 Web Gateway（TLS 1.3 自签证书 + WebSocket 控制通道 + multipart 上传），
让局域网内浏览器加入（见 [protocol/companion-bridges.md](protocol/companion-bridges.md)）。

## 安全现状

- 当前 Apple、Android、Windows 和 Linux 原生客户端统一使用 **TLS 1.3 和双向设备认证**，传输证书绑定设备的
  Ed25519 身份；旧版明文客户端无法连接。
- Windows 随包提供 Bouncy Castle，使 Windows 10 和 Windows 11 均可使用 TLS 1.3。
- 首次配对仍需核对设备指纹；仅靠 mDNS 发现不能建立信任。
- Apple Watch 和 Wear OS 通过系统加密通道连接配对手机，由手机代为收发。
- 浏览器 Web Gateway 使用独立的自签 HTTPS 证书和配对码。

证书与信任模型详见 [protocol/security.md](protocol/security.md)。

## 自动发布

[`Release` workflow](.github/workflows/release.yml) 在推送 `vMAJOR.MINOR.PATCH` 标签后自动运行，也可手动重跑已有标签。
发布前将 `VERSION`、Windows 项目和 MSIX 清单、macOS / iOS 的 `MARKETING_VERSION` 同步，并递增 Apple 构建号；
工作流会拒绝版本不一致或未合入 `main` 的标签。

```bash
python3 scripts/check-release-version.py v1.1.2
git tag v1.1.2
git push origin v1.1.2
```

工作流覆盖完整发布渠道，全部 16 个产物齐备才发布：Windows x64 / ARM64 便携 ZIP 与商店 MSIX；
Android / Wear OS 签名 APK 和 AAB；macOS 签名、公证的通用 ZIP；Linux x64 / ARM64 桌面 DEB、桌面压缩包、终端压缩包；Web 静态站点包。
Apple 设备构建覆盖 iOS（包含 Watch）与 macOS，均已上架 App Store。
下载同时附带自动生成的 `CHANGELOG.md`、`SHA256SUMS.txt` 和记录源码/打包提交的 `release-manifest.json`。
`-rc.N`、`-beta.N` 和 `-alpha.N` 标签发布为预发布版本。

重跑已发布标签时补齐缺少的产物，保留已有二进制和标签。
新版本发布前必须配置 Android 正式签名与 macOS 签名、公证；缺少凭据时相应任务失败。
签名 Secrets、安装要求和各组件版本策略详见[发布配置](docs/RELEASING.md)。商店提交和审核独立进行。

## 从源码构建

每个平台子目录都有独立 README 说明依赖与步骤：

- [apple/README.md](apple/README.md) —— Swift Package `MeshDropKit` + Apple 各端。
  需 macOS + Xcode + [XcodeGen](https://github.com/yonaskolb/XcodeGen)（每个 target 跑
  `xcodegen generate`）。**仓库里的 `DEVELOPMENT_TEAM` 是原作者的 Apple team，fork 后必须
  改成你自己的** 才能签名/运行。
- [android/README.md](android/README.md) —— Gradle（AGP 8.13.2、Kotlin 2.4.0、JDK 17+；项目目标 Java 17）。
- [wearos/README.md](wearos/README.md) —— Wear OS（Gradle）。
- [windows/README.md](windows/README.md) —— .NET 8 + Windows App SDK（在 Windows 上构建）。
- [linux/README.md](linux/README.md) —— Cargo workspace（Rust + GTK4 + ratatui）。
- [web/README.md](web/README.md) —— React + Vite（`npm install && npm run build`）。

一个便捷脚本会按当前机器能力跑构建/测试：

```bash
./scripts/verify-local.sh
```

## 目录布局

```
share/
├── protocol/   # 协议规范（语言无关）—— 所有端实现的真相
├── prompts/    # 开发提示词模板与 generated/backend/ 完整快照
├── apple/      # Swift Package MeshDropKit + macOS / iOS / iPadOS / watchOS
├── android/    # Gradle 项目（Kotlin + Compose）
├── wearos/     # Wear OS（Kotlin）
├── windows/    # .NET 8 + WinUI 3 解决方案
├── linux/      # Cargo workspace（Rust + GTK4 + ratatui）
└── web/        # React + Vite
```

提示词索引与导出命令见 [prompts/README.md](prompts/README.md)。

## 路线图（v0.2）

- 端到端应用层加密（X25519 + ChaCha20-Poly1305，叠加在 TLS 之上的消息加密）
- 文件夹递归 / 批量传输
- 在所有端补齐剪贴板分享（`CLIPBOARD` message type 已存在）
- 推送通知唤醒接收端
- Linux 身份存储升级到 libsecret（Android 已切 EncryptedSharedPreferences）

## 贡献

欢迎 issue 与 PR。[protocol/](protocol/README.md) 规范是真相 —— 保持各端对它合规。注意各端
原生工具链不同（Xcode / Gradle / .NET / Cargo / npm）：改哪个端就先在本机构建那个端再提
PR，并把任何签名身份（如 Apple `DEVELOPMENT_TEAM`）替换为你自己的。

## 许可证

[MIT](LICENSE) © 2026 chenqi92
