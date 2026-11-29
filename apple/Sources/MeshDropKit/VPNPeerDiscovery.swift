import Foundation
import Network
import OSLog
#if canImport(StoreKit)
import StoreKit
#endif

private let vpnLog = Logger(subsystem: "com.welape.meshdrop", category: "VPNPeerDiscovery")

/// 中国大陆区商店合规门控：
/// 当系统地区为 `CN` 或 App Store Storefront 为 `CHN` 时，自动关闭 `utun*`/`tun*` 隧道接口枚举与网段主动探测，
/// 仅保留标准局域网 mDNS 与用户显式输入的跨网段内网 IP 单播直连，避免触发大陆区无资质 VPN 能力审核限制。
public enum RegionCompliance {
    private static let storefrontIsCHN = LockedBox<Bool?>(nil)

    public static var isMainlandChina: Bool {
        if let cached = storefrontIsCHN.withLock({ $0 }) {
            if cached { return true }
        } else {
            refreshStorefrontAsync()
        }
        let regionCode = Locale.current.region?.identifier.uppercased() ?? ""
        return regionCode == "CN" || regionCode == "CHN"
    }

    private static func refreshStorefrontAsync() {
        #if canImport(StoreKit)
        if #available(macOS 14.0, iOS 17.0, tvOS 17.0, watchOS 10.0, visionOS 1.0, *) {
            Task.detached(priority: .utility) {
                let isCHN = (await Storefront.current?.countryCode.uppercased()) == "CHN"
                storefrontIsCHN.withLock { $0 = isCHN }
            }
        }
        #endif
    }
}

public struct VPNBeaconResponse: Codable, Sendable, Equatable {
    public let m: String
    public let v: UInt8
    public let id: String
    public let name: String
    public let os: String
    public let model: String?
    public let fp: String
    public let port: UInt16

    public init(
        m: String = VPNPeerDiscovery.responseMagic,
        v: UInt8 = 1,
        id: String,
        name: String,
        os: String,
        model: String?,
        fp: String,
        port: UInt16
    ) {
        self.m = m
        self.v = v
        self.id = id
        self.name = name
        self.os = os
        self.model = model
        self.fp = fp
        self.port = port
    }
}

public struct LocalNetworkInterfaceInfo: Sendable, Equatable, Hashable {
    public let name: String
    public let ipv4: String
    public let netmask: String
    public let isVPN: Bool
}

public enum VPNInterfaceScanner {
    private static let tunnelPrefixes = [
        "utun", "tun", "tap", "wg", "tailscale", "zt", "zerotier", "ppp", "ipsec", "nebula"
    ]

    public static func enumerateIPv4Interfaces() -> [LocalNetworkInterfaceInfo] {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return [] }
        defer { freeifaddrs(ifaddr) }

        var results: [LocalNetworkInterfaceInfo] = []
        var seen = Set<String>()
        var ptr: UnsafeMutablePointer<ifaddrs>? = first
        while let cur = ptr {
            defer { ptr = cur.pointee.ifa_next }
            let flags = Int32(cur.pointee.ifa_flags)
            guard (flags & IFF_UP) == IFF_UP,
                  (flags & IFF_LOOPBACK) == 0,
                  let sa = cur.pointee.ifa_addr,
                  sa.pointee.sa_family == UInt8(AF_INET) else { continue }

            let name = String(cString: cur.pointee.ifa_name)
            guard let ip = ipv4String(from: sa) else { continue }
            if ip.hasPrefix("127.") || ip.hasPrefix("169.254.") { continue }
            // Skip Clash / Surge fake-IP benchmark block 198.18.0.0/15
            if ip.hasPrefix("198.18.") || ip.hasPrefix("198.19.") { continue }

            let mask = cur.pointee.ifa_netmask.flatMap { ipv4String(from: $0) } ?? "255.255.255.255"
            let isTunnelName = tunnelPrefixes.contains { name.lowercased().hasPrefix($0) }
            let isCGNAT = Self.isCGNATAddress(ip)
            let key = "\(name)|\(ip)"
            guard seen.insert(key).inserted else { continue }
            results.append(LocalNetworkInterfaceInfo(
                name: name,
                ipv4: ip,
                netmask: mask,
                isVPN: isTunnelName || isCGNAT
            ))
        }
        return results
    }

    public static func activeVPNAddresses() -> [String] {
        guard !RegionCompliance.isMainlandChina else { return [] }
        return enumerateIPv4Interfaces()
            .filter(\.isVPN)
            .map(\.ipv4)
    }

    public static func activeLANAddresses() -> [String] {
        enumerateIPv4Interfaces()
            .filter { !$0.isVPN }
            .map(\.ipv4)
    }

    /// RFC 6598 CGNAT 100.64.0.0/10 (used by Tailscale, Headscale, WireGuard/ZeroTier meshes).
    public static func isCGNATAddress(_ ip: String) -> Bool {
        guard let octets = parseIPv4Octets(ip) else { return false }
        return octets.0 == 100 && (octets.1 & 0xC0) == 64
    }

    public static func isPrivateSweepableAddress(_ ip: String) -> Bool {
        guard let (a, b, _, _) = parseIPv4Octets(ip) else { return false }
        if a == 10 { return true }
        if a == 172 && (16...31).contains(b) { return true }
        if a == 192 && b == 168 { return true }
        return false
    }

    public static func sameSlash24(_ lhs: String, _ rhs: String) -> Bool {
        guard let a = parseIPv4Octets(lhs), let b = parseIPv4Octets(rhs) else { return false }
        return a.0 == b.0 && a.1 == b.1 && a.2 == b.2
    }

    public static func parseIPv4Octets(_ ip: String) -> (UInt8, UInt8, UInt8, UInt8)? {
        let parts = ip.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4,
              let b0 = UInt8(parts[0]),
              let b1 = UInt8(parts[1]),
              let b2 = UInt8(parts[2]),
              let b3 = UInt8(parts[3]) else { return nil }
        return (b0, b1, b2, b3)
    }

    private static func ipv4String(from sa: UnsafePointer<sockaddr>) -> String? {
        guard sa.pointee.sa_family == UInt8(AF_INET) else { return nil }
        var addr = sa.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee.sin_addr }
        var buf = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
        guard inet_ntop(AF_INET, &addr, &buf, socklen_t(buf.count)) != nil else { return nil }
        return String(cString: buf)
    }
}

/// 跨 VPN / 跨网段 UDP 单播设备发现（端口 9581，`MDSD1?` / `MDSD1!`）。
/// 不触发 TCP/TLS HELLO 配对弹窗；实际建连仍走 TLS 1.3 + Ed25519 身份指纹校验。
public final class VPNPeerDiscovery: @unchecked Sendable {
    public static let defaultTCPPort: UInt16 = 9580
    public static let discoveryUDPPort: UInt16 = 9581
    public static let probePrefix = "MDSD1?"
    public static let responseMagic = "MDSD1!"
    private static let staleAfterSeconds: TimeInterval = 65

    private let identity: Identity
    private let model: String?
    private let udpPort: UInt16
    private let queue = DispatchQueue(label: "com.welape.meshdrop.vpn-discovery", qos: .utility)

    private var socketFD: Int32 = -1
    private var readSource: DispatchSourceRead?
    private var timerSource: DispatchSourceTimer?

    private var displayName: String
    private var visibleOnLan: Bool = true
    private var tcpPort: UInt16 = 0
    private var manualPeers: [String] = []
    private var learnedIPs: Set<String> = []
    private var discovered: [String: (device: Device, lastSeen: Date)] = [:]

    public var onDevicesChanged: (@Sendable ([Device]) -> Void)?
    public var onVPNAddressesChanged: (@Sendable ([String]) -> Void)?

    public init(
        identity: Identity,
        displayName: String,
        model: String?,
        udpPort: UInt16 = VPNPeerDiscovery.discoveryUDPPort
    ) {
        self.identity = identity
        self.displayName = displayName
        self.model = model
        self.udpPort = udpPort
    }

    public func start(initialPeers: [String], visible: Bool, tcpPort: UInt16 = 0) {
        queue.async { [weak self] in
            guard let self else { return }
            self.manualPeers = Self.normalizePeerList(initialPeers)
            self.visibleOnLan = visible
            if tcpPort > 0 { self.tcpPort = tcpPort }
            self.setupSocketIfNeeded()
            self.setupTimerIfNeeded()
            self.probeCycleLocked()
        }
    }

    public func stop() {
        queue.async { [weak self] in
            guard let self else { return }
            self.timerSource?.cancel()
            self.timerSource = nil
            if let source = self.readSource {
                source.cancel()
                self.readSource = nil
            } else if self.socketFD >= 0 {
                close(self.socketFD)
                self.socketFD = -1
            }
            self.discovered.removeAll()
        }
    }

    public func updateState(displayName: String? = nil, visible: Bool? = nil, tcpPort: UInt16? = nil) {
        queue.async { [weak self] in
            guard let self else { return }
            if let displayName { self.displayName = displayName }
            if let visible { self.visibleOnLan = visible }
            if let tcpPort, tcpPort > 0 { self.tcpPort = tcpPort }
        }
    }

    public func setManualPeers(_ peers: [String]) {
        queue.async { [weak self] in
            guard let self else { return }
            self.manualPeers = Self.normalizePeerList(peers)
            self.probeCycleLocked()
        }
    }

    public func noteInboundRemoteHost(_ host: String) {
        let cleaned = Self.cleanHost(host)
        guard !cleaned.isEmpty,
              !cleaned.hasPrefix("127."),
              !cleaned.hasPrefix("169.254."),
              cleaned != "::1" else { return }
        queue.async { [weak self] in
            guard let self else { return }
            let inserted = self.learnedIPs.insert(cleaned).inserted
            if inserted {
                self.sendProbe(toHost: cleaned, port: self.udpPort)
            }
        }
    }

    public func probeNow() {
        queue.async { [weak self] in
            self?.probeCycleLocked()
        }
    }

    /// 规范化用户输入的对端地址（如 `"100.88.1.2"`、`"10.8.0.5:9581"`、`"mac.tail.ts.net"`）。
    public static func normalizePeerEntry(_ raw: String) -> String? {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        for prefix in ["meshdrop://", "https://", "http://", "tcp://", "udp://"] {
            if trimmed.lowercased().hasPrefix(prefix) {
                trimmed.removeFirst(prefix.count)
            }
        }
        if let slash = trimmed.firstIndex(of: "/") {
            trimmed = String(trimmed[..<slash])
        }
        guard !trimmed.isEmpty else { return nil }
        let (host, portOpt) = splitHostPort(trimmed)
        let clean = cleanHost(host)
        guard !clean.isEmpty else { return nil }
        if let port = portOpt, port != discoveryUDPPort {
            return "\(clean):\(port)"
        }
        return clean
    }

    public static func normalizePeerList(_ list: [String]) -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        for item in list {
            guard let norm = normalizePeerEntry(item), seen.insert(norm.lowercased()).inserted else { continue }
            out.append(norm)
        }
        return out
    }

    // MARK: - Socket & DispatchSources

    private func setupSocketIfNeeded() {
        guard socketFD < 0 else { return }
        let fd = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard fd >= 0 else {
            vpnLog.error("VPNPeerDiscovery socket() failed errno=\(errno)")
            return
        }

        var yes: Int32 = 1
        _ = setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))
        _ = setsockopt(fd, SOL_SOCKET, SO_REUSEPORT, &yes, socklen_t(MemoryLayout<Int32>.size))
        _ = setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &yes, socklen_t(MemoryLayout<Int32>.size))

        let flags = fcntl(fd, F_GETFL, 0)
        if flags >= 0 {
            _ = fcntl(fd, F_SETFL, flags | O_NONBLOCK)
        }

        if !bindIPv4(fd: fd, port: udpPort) {
            // 端口被占时回退临时端口，仍可主动探测远端 9581 并接收单播回包。
            _ = bindIPv4(fd: fd, port: 0)
        }

        socketFD = fd
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        source.setEventHandler { [weak self] in
            self?.drainIncomingPackets()
        }
        source.setCancelHandler { [weak self] in
            if let fd = self?.socketFD, fd >= 0 {
                close(fd)
                self?.socketFD = -1
            }
        }
        readSource = source
        source.resume()
    }

    private func bindIPv4(fd: Int32, port: UInt16) -> Bool {
        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = port.bigEndian
        addr.sin_addr = in_addr(s_addr: INADDR_ANY.bigEndian)
        let ok = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) == 0
            }
        }
        return ok
    }

    private func setupTimerIfNeeded() {
        guard timerSource == nil else { return }
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + .seconds(20), repeating: .seconds(20), leeway: .seconds(2))
        timer.setEventHandler { [weak self] in
            self?.probeCycleLocked()
        }
        timerSource = timer
        timer.resume()
    }

    // MARK: - 收包处理

    private func drainIncomingPackets() {
        guard socketFD >= 0 else { return }
        var buf = [UInt8](repeating: 0, count: 2048)
        while true {
            var sender = sockaddr_in()
            var senderLen = socklen_t(MemoryLayout<sockaddr_in>.size)
            let n = buf.withUnsafeMutableBytes { rawBuf -> Int in
                guard let base = rawBuf.baseAddress else { return -1 }
                return withUnsafeMutablePointer(to: &sender) { senderPtr in
                    senderPtr.withMemoryRebound(to: sockaddr.self, capacity: 1) { saPtr in
                        recvfrom(socketFD, base, rawBuf.count, 0, saPtr, &senderLen)
                    }
                }
            }
            if n <= 0 { break }
            let data = Data(buf.prefix(n))
            var inAddr = sender.sin_addr
            var ipBuf = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
            guard inet_ntop(AF_INET, &inAddr, &ipBuf, socklen_t(ipBuf.count)) != nil else { continue }
            let senderIP = String(cString: ipBuf)
            handleDatagram(data, senderAddr: sender, senderIP: senderIP)
        }
    }

    private func handleDatagram(_ data: Data, senderAddr: sockaddr_in, senderIP: String) {
        if let str = String(data: data, encoding: .utf8),
           str.hasPrefix(Self.probePrefix) {
            guard visibleOnLan, tcpPort > 0 else { return }
            let resp = VPNBeaconResponse(
                id: identity.id,
                name: displayName,
                os: DeviceOS.current.rawValue,
                model: model,
                fp: identity.fingerprint,
                port: tcpPort
            )
            guard let payload = try? JSONEncoder().encode(resp) else { return }
            var dst = senderAddr
            payload.withUnsafeBytes { raw in
                guard let base = raw.baseAddress else { return }
                _ = withUnsafePointer(to: &dst) { ptr in
                    ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                        sendto(socketFD, base, raw.count, 0, sa, socklen_t(MemoryLayout<sockaddr_in>.size))
                    }
                }
            }
            return
        }

        guard let resp = try? JSONDecoder().decode(VPNBeaconResponse.self, from: data),
              resp.m == Self.responseMagic,
              resp.v == 1,
              resp.id != identity.id,
              resp.port > 0,
              Self.isValidHex32(resp.fp),
              let nwPort = NWEndpoint.Port(rawValue: resp.port) else {
            return
        }

        let os = DeviceOS(rawValue: resp.os.lowercased()) ?? .linux
        let interfaces = VPNInterfaceScanner.enumerateIPv4Interfaces()
        let lanIPs = interfaces.filter { !$0.isVPN }.map(\.ipv4)
        let isVPN = Self.classifyAsVPN(senderIP: senderIP, lanIPs: lanIPs, manualPeers: manualPeers)

        var device = Device(
            id: resp.id,
            name: resp.name.isEmpty ? senderIP : resp.name,
            os: os,
            model: resp.model,
            fingerprint: resp.fp.lowercased(),
            port: resp.port,
            protocolVersion: resp.v,
            discoveryEndpoint: .hostPort(host: NWEndpoint.Host(senderIP), port: nwPort)
        )
        device.directHost = senderIP
        device.isVPNPeer = isVPN

        discovered[device.conversationID] = (device: device, lastSeen: Date())
        emitDevicesLocked()
    }

    // MARK: - 探测与过期清理

    private func probeCycleLocked() {
        let isCN = RegionCompliance.isMainlandChina
        let interfaces = VPNInterfaceScanner.enumerateIPv4Interfaces()
        let vpnIPs = isCN ? [] : interfaces.filter(\.isVPN).map(\.ipv4)
        onVPNAddressesChanged?(vpnIPs)

        pruneExpiredLocked()
        guard socketFD >= 0 else { return }

        // 1. 用户手动配置的跨网段节点（支持 IPv4 与内网主机名）
        for entry in manualPeers {
            let (host, customPort) = Self.splitHostPort(entry)
            sendProbe(toHost: host, port: customPort ?? udpPort)
        }

        // 2. 入站连接自动学习到的远端地址
        for ip in learnedIPs {
            sendProbe(toHost: ip, port: udpPort)
        }

        // 3. 非中国大陆地区：对活跃私有网段隧道接口做 /24 快速单播扫描
        guard !isCN else { return }
        let ownIPs = Set(interfaces.map(\.ipv4))
        for vpnIf in interfaces.filter({ $0.isVPN && VPNInterfaceScanner.isPrivateSweepableAddress($0.ipv4) }).prefix(3) {
            guard let (a, b, c, _) = VPNInterfaceScanner.parseIPv4Octets(vpnIf.ipv4) else { continue }
            for hostByte in UInt8(1)...UInt8(254) {
                let targetIP = "\(a).\(b).\(c).\(hostByte)"
                if ownIPs.contains(targetIP) { continue }
                sendProbeIPv4Literal(targetIP, port: udpPort)
                if hostByte % 48 == 0 {
                    usleep(1_500)
                }
            }
        }
    }

    private func pruneExpiredLocked() {
        let cutoff = Date().addingTimeInterval(-Self.staleAfterSeconds)
        let before = discovered.count
        discovered = discovered.filter { $0.value.lastSeen >= cutoff }
        if discovered.count != before {
            emitDevicesLocked()
        }
    }

    private func emitDevicesLocked() {
        let list = discovered.values
            .map(\.device)
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        onDevicesChanged?(list)
    }

    private func sendProbe(toHost host: String, port: UInt16) {
        if VPNInterfaceScanner.parseIPv4Octets(host) != nil {
            sendProbeIPv4Literal(host, port: port)
            return
        }
        // DNS / MagicDNS 域名解析
        var hints = addrinfo()
        hints.ai_family = AF_INET
        hints.ai_socktype = SOCK_DGRAM
        var res: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(host, String(port), &hints, &res) == 0, let first = res else { return }
        defer { freeaddrinfo(first) }
        var cur: UnsafeMutablePointer<addrinfo>? = first
        while let info = cur {
            defer { cur = info.pointee.ai_next }
            guard let addr = info.pointee.ai_addr, info.pointee.ai_addrlen >= socklen_t(MemoryLayout<sockaddr_in>.size) else { continue }
            let probeBytes = Array(Self.probePrefix.utf8)
            _ = probeBytes.withUnsafeBytes { raw in
                guard let base = raw.baseAddress else { return -1 }
                return sendto(socketFD, base, raw.count, 0, addr, info.pointee.ai_addrlen)
            }
        }
    }

    private func sendProbeIPv4Literal(_ ip: String, port: UInt16) {
        guard socketFD >= 0 else { return }
        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = port.bigEndian
        guard inet_pton(AF_INET, ip, &addr.sin_addr) == 1 else { return }
        let probeBytes = Array(Self.probePrefix.utf8)
        _ = probeBytes.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return -1 }
            return withUnsafePointer(to: &addr) { ptr in
                ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                    sendto(socketFD, base, raw.count, 0, sa, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
        }
    }

    // MARK: - Helpers

    private static func classifyAsVPN(senderIP: String, lanIPs: [String], manualPeers: [String]) -> Bool {
        if VPNInterfaceScanner.isCGNATAddress(senderIP) { return true }
        if !lanIPs.contains(where: { VPNInterfaceScanner.sameSlash24($0, senderIP) }) {
            return true
        }
        return manualPeers.contains { splitHostPort($0).0 == senderIP }
    }

    private static func splitHostPort(_ raw: String) -> (String, UInt16?) {
        guard let colon = raw.lastIndex(of: ":"),
              !raw[..<colon].contains(":") else {
            return (raw, nil)
        }
        let host = String(raw[..<colon])
        let portStr = String(raw[raw.index(after: colon)...])
        if let p = UInt16(portStr), p > 0 {
            return (host, p)
        }
        return (raw, nil)
    }

    private static func cleanHost(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let pct = s.firstIndex(of: "%") {
            s = String(s[..<pct])
        }
        return s
    }

    private static func isValidHex32(_ s: String) -> Bool {
        guard s.count == 32 else { return false }
        return s.unicodeScalars.allSatisfy {
            ("0"..."9").contains($0) || ("a"..."f").contains($0) || ("A"..."F").contains($0)
        }
    }
}
