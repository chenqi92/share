import Foundation
import Combine
import OSLog

private let log = Logger(subsystem: "com.welape.meshdrop", category: "GatewayCommands")

/// 把 protocol/companion-bridges.md §1 命令路由到 ShareEngine。
///
/// - dispatch: 接收 JSON 命令字节，路由到 engine，返回 JSON 回执字节。
/// - 事件订阅：listen 一个 connection (closure)，会收到 state_snapshot 首帧 + 后续
///   device_snapshot / pairing_pending / offer_pending / history_snapshot 事件 JSON。
@MainActor
public final class GatewayCommands {
    private let engine: ShareEngine

    public init(engine: ShareEngine) {
        self.engine = engine
    }

    // MARK: - 命令分发

    /// 解析 JSON 命令并执行，返回回执 JSON 字节。
    /// 调用方可以来自任意 actor（内部已 hop 到 MainActor）。
    public func dispatch(_ requestJSON: Data) -> Data {
        guard
            let obj = try? JSONSerialization.jsonObject(with: requestJSON) as? [String: Any]
        else {
            return Self.makeReply(id: "", ok: false, error: "invalid_json")
        }
        let cmdID = (obj["id"] as? String) ?? ""
        let type = (obj["type"] as? String) ?? ""
        let payload = (obj["payload"] as? [String: Any]) ?? [:]

        switch type {
        case "list_devices":
            return Self.makeReply(id: cmdID, ok: true, result: [
                "devices": engine.devices.map(deviceWire),
            ])

        case "get_state":
            return Self.makeReply(id: cmdID, ok: true, result: stateSnapshotPayload())

        case "send_text":
            let peerId = (payload["peerId"] as? String) ?? ""
            let text = (payload["text"] as? String) ?? ""
            guard let dev = engine.devices.first(where: { $0.id == peerId }) else {
                return Self.makeReply(id: cmdID, ok: false, error: "peer_not_found")
            }
            engine.sendText(to: dev, content: text)
            return Self.makeReply(id: cmdID, ok: true)

        case "send_clipboard":
            let peerId = (payload["peerId"] as? String) ?? ""
            let content = (payload["content"] as? String) ?? ""
            guard let dev = engine.devices.first(where: { $0.id == peerId }) else {
                return Self.makeReply(id: cmdID, ok: false, error: "peer_not_found")
            }
            guard !content.isEmpty else {
                return Self.makeReply(id: cmdID, ok: false, error: "empty_content")
            }
            let rawKind = (payload["kind"] as? String) ?? ""
            let kind = rawKind.isEmpty ? Self.clipKind(content) : rawKind
            engine.pushClipboard(to: dev, content: content, kind: kind)
            return Self.makeReply(id: cmdID, ok: true)

        case "send_file_ref":
            let peerId = (payload["peerId"] as? String) ?? ""
            let fileRef = (payload["fileRef"] as? String) ?? ""
            guard let dev = engine.devices.first(where: { $0.id == peerId }) else {
                return Self.makeReply(id: cmdID, ok: false, error: "peer_not_found")
            }
            let url = URL(fileURLWithPath: fileRef).standardizedFileURL.resolvingSymlinksInPath()
            let directory = url.deletingLastPathComponent()
            guard let root = try? WebGateway.uploadsDirectory().standardizedFileURL.resolvingSymlinksInPath(),
                  directory.deletingLastPathComponent().path == root.path,
                  UUID(uuidString: directory.lastPathComponent) != nil,
                  (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else {
                return Self.makeReply(id: cmdID, ok: false, error: "file_ref_invalid")
            }
            engine.sendFile(to: dev, sourceURL: url)
            return Self.makeReply(id: cmdID, ok: true)

        case "accept_offer":
            let offerId = (payload["offerId"] as? String) ?? ""
            guard let uuid = UUID(uuidString: offerId) else {
                return Self.makeReply(id: cmdID, ok: false, error: "bad_offer_id")
            }
            engine.respondToFileOffer(uuid, accept: true)
            return Self.makeReply(id: cmdID, ok: true)

        case "reject_offer":
            let offerId = (payload["offerId"] as? String) ?? ""
            guard let uuid = UUID(uuidString: offerId) else {
                return Self.makeReply(id: cmdID, ok: false, error: "bad_offer_id")
            }
            engine.respondToFileOffer(uuid, accept: false)
            return Self.makeReply(id: cmdID, ok: true)

        case "accept_pairing":
            let pairId = (payload["pairingId"] as? String) ?? ""
            let trust = (payload["trust"] as? Bool) ?? false
            guard let uuid = UUID(uuidString: pairId) else {
                return Self.makeReply(id: cmdID, ok: false, error: "bad_pairing_id")
            }
            engine.respondToPairing(uuid, decision: trust ? .trust : .allowOnce)
            return Self.makeReply(id: cmdID, ok: true)

        case "reject_pairing":
            let pairId = (payload["pairingId"] as? String) ?? ""
            guard let uuid = UUID(uuidString: pairId) else {
                return Self.makeReply(id: cmdID, ok: false, error: "bad_pairing_id")
            }
            engine.respondToPairing(uuid, decision: .reject)
            return Self.makeReply(id: cmdID, ok: true)

        case "clear_history":
            engine.clearHistory()
            return Self.makeReply(id: cmdID, ok: true)

        case "cancel_transfer":
            let itemId = (payload["itemId"] as? String) ?? ""
            guard let uuid = UUID(uuidString: itemId) else {
                return Self.makeReply(id: cmdID, ok: false, error: "bad_item_id")
            }
            engine.cancelTransfer(uuid)
            return Self.makeReply(id: cmdID, ok: true)

        case "retry_transfer":
            let itemId = (payload["itemId"] as? String) ?? ""
            guard let uuid = UUID(uuidString: itemId) else {
                return Self.makeReply(id: cmdID, ok: false, error: "bad_item_id")
            }
            let ok = engine.retryTransfer(uuid)
            // 源文件失效时 retryTransfer 返回 false；客户端可据此提示用户重选文件
            return Self.makeReply(id: cmdID, ok: ok, error: ok ? nil : "source_unavailable")

        case "delete_history_item":
            let itemId = (payload["itemId"] as? String) ?? ""
            guard let uuid = UUID(uuidString: itemId) else {
                return Self.makeReply(id: cmdID, ok: false, error: "bad_item_id")
            }
            engine.removeHistoryItem(uuid)
            return Self.makeReply(id: cmdID, ok: true)

        case "add_vpn_peer":
            let raw = (payload["peer"] as? String) ?? (payload["host"] as? String) ?? ""
            guard engine.addVPNPeer(raw) else {
                return Self.makeReply(id: cmdID, ok: false, error: "invalid_vpn_peer")
            }
            return Self.makeReply(id: cmdID, ok: true, result: [
                "vpnPeers": engine.vpnPeers,
                "vpnAddresses": engine.vpnAddresses,
            ])

        case "remove_vpn_peer":
            let raw = (payload["peer"] as? String) ?? (payload["host"] as? String) ?? ""
            engine.removeVPNPeer(raw)
            return Self.makeReply(id: cmdID, ok: true, result: [
                "vpnPeers": engine.vpnPeers,
                "vpnAddresses": engine.vpnAddresses,
            ])

        case "probe_vpn_peers":
            engine.probeVPNPeersNow()
            return Self.makeReply(id: cmdID, ok: true, result: [
                "vpnPeers": engine.vpnPeers,
                "vpnAddresses": engine.vpnAddresses,
            ])

        default:
            return Self.makeReply(id: cmdID, ok: false, error: "unsupported_command")
        }
    }

    // MARK: - 下载查找

    /// 在 history 中找匹配的已完成文件，返回 (filename, fileURL)。
    /// 用于 `GET /api/v1/download/<historyId>`（支持 Web 端直接内联预览或下载会话文件）。
    public func fileForHistory(id: UUID) -> (name: String, url: URL)? {
        guard let item = engine.history.first(where: { $0.id == id }),
              case .completed = item.status,
              case .file(let name, _, let url) = item.kind,
              let readable = LocalFileContent.readableURL(url) else {
            return nil
        }
        return (name, readable)
    }

    // MARK: - 事件订阅

    /// 给一个 WS 连接订阅 engine 状态变化。
    /// 返回的 cancellables 集合一旦释放就停止推送。
    ///
    /// 推送的事件 JSON 与 protocol/companion-bridges.md §2 + web client `engine.ts` 对齐：
    /// - `state_snapshot` 首帧（self / devices / history / pendingPairings / pendingOffers）
    /// - `device_added` / `device_updated` / `device_removed`（devices 增量）
    /// - `history_added`（history 新增）
    /// - `pairing_pending` / `offer_pending`（每个新增的 pairing / offer）
    /// - `transfer_progress` / `transfer_done`（进行中传输进度 / 完成）
    /// - `clipboard_received`（剪贴板入站）
    public func subscribe(send: @escaping (Data) -> Void) -> Set<AnyCancellable> {
        var bag = Set<AnyCancellable>()

        // 首帧：完整状态快照
        send(Self.encodeEvent(type: "state_snapshot", payload: stateSnapshotPayload()))

        // 后续 device 变化：按 spec §2 发 device_added/updated/removed 增量事件。
        // 用 scan 比对前后两帧，并以订阅时的快照作种子，避免首帧把已在 state_snapshot 里的设备重发。
        let seedDevices = engine.devices
        engine.$devices
            .dropFirst()
            .scan((seedDevices, seedDevices)) { state, new in (state.1, new) }
            .sink { [weak self] previous, current in
                guard let self else { return }
                for old in previous where !current.contains(where: { $0.id == old.id }) {
                    send(Self.encodeEvent(type: "device_removed", payload: ["id": old.id]))
                }
                for d in current {
                    if let prev = previous.first(where: { $0.id == d.id }) {
                        if prev != d { send(Self.encodeEvent(type: "device_updated", payload: self.deviceWire(d))) }
                    } else {
                        send(Self.encodeEvent(type: "device_added", payload: self.deviceWire(d)))
                    }
                }
            }
            .store(in: &bag)

        // 排队、等待确认与连接失败也必须推送；这些状态可能尚未产生速率指标。
        // 以订阅时快照作种子，避免首帧把已在 state_snapshot 里的历史项重发（web 端不去重）。
        let seedHistory = engine.history
        engine.$history
            .dropFirst()
            .scan((seedHistory, seedHistory)) { state, new in (state.1, new) }
            .sink { previous, current in
                for h in current {
                    let old = previous.first { $0.id == h.id }
                    if let old, case .transferring = old.status, case .transferring = h.status {
                        continue
                    }
                    if old != h {
                        send(Self.encodeEvent(type: old == nil ? "history_added" : "history_updated",
                                              payload: Self.historyWire(h)))
                    }
                }
            }
            .store(in: &bag)

        engine.$pendingPairings
            .dropFirst()
            .scan(([] as [PairingRequest], [] as [PairingRequest])) { state, new in
                (state.1, new)
            }
            .sink { [weak self] previous, current in
                guard let self else { return }
                let newOnes = current.filter { p in !previous.contains(where: { $0.id == p.id }) }
                for p in newOnes {
                    send(Self.encodeEvent(type: "pairing_pending", payload: self.pairingWire(p)))
                }
            }
            .store(in: &bag)

        engine.$pendingFileOffers
            .dropFirst()
            .scan(([] as [PendingFileOffer], [] as [PendingFileOffer])) { state, new in
                (state.1, new)
            }
            .sink { [weak self] previous, current in
                guard let self else { return }
                let newOnes = current.filter { o in !previous.contains(where: { $0.id == o.id }) }
                for o in newOnes {
                    send(Self.encodeEvent(type: "offer_pending", payload: self.offerWire(o)))
                }
            }
            .store(in: &bag)

        // 剪贴板入站：inbox 为 newest-first。用 scan 比对前后两帧，只推新增条目；
        // 倒序发让客户端 inbox 顺序正确（旧→新）。
        engine.$clipboardInbox
            .dropFirst()
            .scan(([] as [ClipboardEntry], [] as [ClipboardEntry])) { state, new in
                (state.1, new)
            }
            .sink { [weak self] previous, current in
                guard let self else { return }
                let newOnes = current.filter { e in !previous.contains(where: { $0.id == e.id }) }
                for e in newOnes.reversed() {
                    send(Self.encodeEvent(type: "clipboard_received", payload: self.clipboardWire(e)))
                }
            }
            .store(in: &bag)

        // 进行中传输的速率推送：每个 metrics 字典变化，挑出当前 transferring 的
        // history 条目，包成 WireTransferProgress 推给 web。
        engine.$transferMetrics
            .dropFirst()
            .removeDuplicates()
            .sink { [weak self] metrics in
                guard let self else { return }
                for (hid, m) in metrics {
                    guard let item = self.engine.history.first(where: { $0.id == hid }),
                          case let .transferring(done, total) = item.status,
                          case let .file(name, _, _) = item.kind
                    else { continue }
                    var payload: [String: Any] = [
                        "id": hid.uuidString,
                        "peerName": item.peer.name,
                        "fileName": name,
                        "bytesSent": Int(done),
                        "totalBytes": Int(total),
                        "speedBps": Int(m.bytesPerSec.rounded()),
                    ]
                    if let etaSec = m.etaSeconds {
                        payload["etaSeconds"] = etaSec
                    }
                    send(Self.encodeEvent(type: "transfer_progress", payload: payload))
                }
            }
            .store(in: &bag)

        // 传输完成：metrics 字典里某 id 消失即视为完成，从 history 终态判 ok/error
        // （companion-bridges.md §2 transfer_done）。
        engine.$transferMetrics
            .dropFirst()
            .scan(([:] as [UUID: TransferMetrics], [:] as [UUID: TransferMetrics])) { state, new in
                (state.1, new)
            }
            .sink { [weak self] previous, current in
                guard let self else { return }
                for hid in previous.keys where current[hid] == nil {
                    var ok = false
                    var error: Any = NSNull()
                    switch self.engine.history.first(where: { $0.id == hid })?.status {
                    case .completed: ok = true
                    case .failed(let e): ok = false; error = e
                    case .canceled: ok = false; error = "canceled"
                    default: break
                    }
                    let payload: [String: Any] = ["id": hid.uuidString, "ok": ok, "error": error]
                    send(Self.encodeEvent(type: "transfer_done", payload: payload))
                }
            }
            .store(in: &bag)

        return bag
    }

    // MARK: - schema 编码（与 web/src/lib/engine.ts `Wire*` 对齐）

    /// 本机主 LAN IPv4：遍历 getifaddrs 取首个 up、非回环、非 link-local 的 IPv4 地址。
    /// POSIX，跨 Apple 平台可用；取不到返回空串（由 web 端回退展示）。
    nonisolated static func localLanIp() -> String {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0 else { return "" }
        defer { freeifaddrs(ifaddr) }
        var ptr = ifaddr
        while let p = ptr {
            let ifa = p.pointee
            ptr = ifa.ifa_next
            let flags = Int32(ifa.ifa_flags)
            guard (flags & IFF_UP) == IFF_UP, (flags & IFF_LOOPBACK) == 0 else { continue }
            guard let sa = ifa.ifa_addr, sa.pointee.sa_family == UInt8(AF_INET) else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(sa, socklen_t(sa.pointee.sa_len), &host, socklen_t(host.count),
                              nil, 0, NI_NUMERICHOST) == 0 else { continue }
            let ip = String(cString: host)
            if !ip.isEmpty, !ip.hasPrefix("169.254.") { return ip }
        }
        return ""
    }

    private func stateSnapshotPayload() -> [String: Any] {
        // web 端（浏览器沙箱）拿不到本机 LAN IP，完全依赖 host 补发，见 engine.ts adaptMe 注释。
        let ip = Self.localLanIp()
        return [
            "me": [
                "id": engine.identity.id,
                "displayName": engine.displayName,
                "kind": Self.kindString(for: DeviceOS.current),
                "fingerprint": engine.identity.fingerprint,
                "ip": ip,
                "hostIp": ip,
                "vpnIps": engine.vpnAddresses,
            ] as [String: Any],
            "devices": engine.devices.map(deviceWire),
            "history": engine.history.map(Self.historyWire),
            "pendingPairings": engine.pendingPairings.map(pairingWire),
            "pendingOffers": engine.pendingFileOffers.map(offerWire),
            "vpnAddresses": engine.vpnAddresses,
            "vpnPeers": engine.vpnPeers,
        ]
    }

    private func deviceWire(_ d: Device) -> [String: Any] {
        // busy 由"该 peer 存在进行中传输"推导（companion-bridges.md §3.1）。
        let busy = engine.history.contains { item in
            if item.peer.id == d.id, case .transferring = item.status { return true }
            return false
        }
        var obj: [String: Any] = [
            "id": d.id,
            "displayName": d.name,
            "kind": Self.kindString(for: d.os),
            "ip": d.directHost ?? "",
            "isVpn": d.isVPNPeer,
            "rttMs": 0,
            "fingerprint": d.fingerprint,
            "online": true,
            "trusted": engine.trusted.contains(where: { $0.fingerprint == d.fingerprint }),
            "busy": busy,
        ]
        if let m = d.model { obj["model"] = m }
        return obj
    }

    nonisolated static func historyWire(_ h: HistoryItem) -> [String: Any] {
        var obj: [String: Any] = [
            "id": h.id.uuidString,
            "direction": h.direction == .outgoing ? "sent" : "received",
            "peerId": h.peer.id,
            "peerName": h.peer.name,
            "ok": {
                if case .completed = h.status { return true } else { return false }
            }(),
            "completedAt": Int(h.createdAt.timeIntervalSince1970),
        ]
        switch h.status {
        case .pending: obj["status"] = "queued"
        case .waitingApproval: obj["status"] = "waiting"
        case .transferring(let done, _):
            obj["status"] = h.direction == .outgoing ? "sending" : "receiving"
            obj["bytesTransferred"] = Int(done)
        case .completed: obj["status"] = "done"
        case .failed(let reason):
            obj["status"] = "failed"
            obj["error"] = reason
        case .canceled: obj["status"] = "canceled"
        }
        switch h.kind {
        case .text(let t):
            obj["kind"] = "text"
            obj["text"] = t
        case .file(let name, let size, _):
            obj["kind"] = "file"
            obj["files"] = [["name": name, "sizeBytes": Int(size)]]
            if case .completed = h.status { obj["bytesTransferred"] = Int(size) }
        }
        return obj
    }

    private func clipboardWire(_ e: ClipboardEntry) -> [String: Any] {
        return [
            "id": e.id.uuidString,
            "peerName": e.peerName,
            "kind": e.kind,
            "content": e.content,
            "ts": Int(e.receivedAt.timeIntervalSince1970),
        ]
    }

    /// 按内容粗判剪贴板 kind（与 Apple / Android / Web / Windows / Linux 端同口径）。
    nonisolated static func clipKind(_ content: String) -> String {
        let t = content.trimmingCharacters(in: .whitespacesAndNewlines)
        if (t.hasPrefix("http://") || t.hasPrefix("https://")),
           !t.contains(where: { $0.isWhitespace }) {
            return "link"
        }
        if t.contains("\n"), t.contains(where: { "{};=<>/".contains($0) }) {
            return "code"
        }
        return "text"
    }

    private func pairingWire(_ p: PairingRequest) -> [String: Any] {
        return [
            "id": p.id.uuidString,
            "peerName": p.peer.name,
            "code": "",
            "fingerprint": p.peer.humanFingerprint,
            "createdAt": Int(p.receivedAt.timeIntervalSince1970),
        ]
    }

    private func offerWire(_ o: PendingFileOffer) -> [String: Any] {
        return [
            "id": o.id.uuidString,
            "peerId": o.peer.id,
            "peerName": o.peer.name,
            "kind": "file",
            "files": [["name": o.fileName, "sizeBytes": Int(o.fileSize), "mime": "application/octet-stream"]],
            "noteText": NSNull(),
            "createdAt": Int(o.receivedAt.timeIntervalSince1970),
        ]
    }

    private static func kindString(for os: DeviceOS) -> String {
        switch os {
        case .macos: return "mac"
        case .ios: return "ios"
        case .windows: return "win"
        case .android: return "android"
        case .linux: return "linux"
        }
    }

    // MARK: - reply / event 包装

    public nonisolated static func makeReply(id: String, ok: Bool, error: String? = nil, result: Any? = nil) -> Data {
        var obj: [String: Any] = [
            "v": 1,
            "id": id,
            "ok": ok,
        ]
        if let error { obj["error"] = error } else { obj["error"] = NSNull() }
        if let result { obj["result"] = result } else { obj["result"] = NSNull() }
        return (try? JSONSerialization.data(withJSONObject: obj, options: [.fragmentsAllowed])) ?? Data()
    }

    public nonisolated static func encodeEvent(type: String, payload: Any) -> Data {
        let obj: [String: Any] = [
            "v": 1,
            "id": "evt-\(UUID().uuidString.lowercased().prefix(12))",
            "type": type,
            "ts": Int(Date().timeIntervalSince1970),
            "payload": payload,
        ]
        return (try? JSONSerialization.data(withJSONObject: obj, options: [.fragmentsAllowed])) ?? Data()
    }
}
