import XCTest
import CryptoKit
@testable import MeshDropKit

final class RichMarkdownAndVPNTests: XCTestCase {
    func testRepairsBrokenVerticalKaTeXPasteFromScreenshot() {
        let broken = """
        Q
        (
        t
        )

        8
        s
        Q(t)>8s 时，自动平滑扩张至 8 MB ~ 16 MB 巨型块以跑满万兆/千兆带宽。
        在 ANE 上实时分离出纯净对白层
        S
        dialog
        (
        t
        )
        S
        dialog

        (t) 与环境音效层
        S
        ambient
        (
        t
        )
        S
        ambient

        (t)，对
        S
        ambient
        S
        ambient
        """

        let normalized = RichMarkdownNormalizer.normalize(broken)
        XCTAssertTrue(normalized.contains("$Q(t)>8s$"), "Got: \(normalized)")
        XCTAssertTrue(normalized.contains("$S_{\\text{dialog}}(t)$"), "Got: \(normalized)")
        XCTAssertTrue(normalized.contains("$S_{\\text{ambient}}(t)$"), "Got: \(normalized)")
        XCTAssertTrue(normalized.contains("$S_{\\text{ambient}}$"), "Got: \(normalized)")
        XCTAssertFalse(normalized.contains("\ndialog\n(\n"), "Vertical fragments should be removed: \(normalized)")
    }

    func testParsesMathMermaidCalloutTableAndAutoCollapse() {
        let md = """
        # 传输架构说明

        > [!IMPORTANT]
        > 支持行内公式 $E = mc^2$ 与 \\(S_{\\text{dialog}}(t)\\)。

        $$
        \\frac{\\sum_{i=1}^{n} x_i}{\\sqrt{n}}
        $$

        ```mermaid
        flowchart LR
          A[发送端] --> B{VPN 隧道?}
          B -->|是| C([UDP 9581 单播])
          B -->|否| D[mDNS 广播]
        ```

        | 平台 | 状态 |
        | --- | --- |
        | macOS | 原生工具栏 |
        | Windows | Fluent Mica |
        """

        let doc = ParsedRichDocument(md)
        XCTAssertTrue(doc.hasMath)
        XCTAssertTrue(doc.hasDiagram)
        XCTAssertTrue(doc.hasCodeOrTable)
        XCTAssertTrue(doc.isStructuredCardPreferred)
        XCTAssertTrue(doc.shouldAutoCollapse)

        let ast = MathLaTeXParser.parse("\\frac{\\sum_{i=1}^{n} x_i}{\\sqrt{n}}")
        if case .fraction = ast {
            // Expected fraction root node
        } else {
            XCTFail("Expected fraction AST node, got \(ast)")
        }
    }

    func testMermaidFlowchartAndSequenceParsing() {
        let flow = MermaidGraphModel("""
        flowchart TD
          Start([开始]) --> Check{在线?}
          Check -->|是| Send[直连发送]
        """)
        guard case .flowchart(let dir, let nodes, let edges) = flow.kind else {
            return XCTFail("Expected flowchart")
        }
        XCTAssertEqual(dir, .topDown)
        XCTAssertEqual(nodes.count, 3)
        XCTAssertEqual(edges.count, 2)
        XCTAssertEqual(edges[1].label, "是")

        let seq = MermaidGraphModel("""
        sequenceDiagram
          participant Mac as macOS
          participant Win as Windows
          Mac->>Win: MDSD1?
          Win-->>Mac: MDSD1!
        """)
        guard case .sequence(let actors, let msgs) = seq.kind else {
            return XCTFail("Expected sequence diagram")
        }
        XCTAssertEqual(actors, ["macOS", "Windows"])
        XCTAssertEqual(msgs.count, 2)
        XCTAssertTrue(msgs[1].dashed)
    }

    func testVPNPeerNormalizationAndLoopbackProbe() async throws {
        XCTAssertEqual(VPNPeerDiscovery.normalizePeerEntry("  100.88.12.4 "), "100.88.12.4")
        XCTAssertEqual(VPNPeerDiscovery.normalizePeerEntry("http://mac.tail.ts.net:9581/path"), "mac.tail.ts.net")
        XCTAssertEqual(VPNPeerDiscovery.normalizePeerEntry("10.8.0.5:19581"), "10.8.0.5:19581")
        XCTAssertEqual(VPNPeerDiscovery.normalizePeerEntry("192.168.50.0/24"), "192.168.50.0/24")
        XCTAssertEqual(VPNPeerDiscovery.normalizePeerEntry("192.168.50.20/24"), "192.168.50.0/24")
        XCTAssertEqual(VPNPeerDiscovery.normalizePeerEntry("192.168.50.20/32"), "192.168.50.20")
        XCTAssertEqual(VPNPeerDiscovery.normalizePeerEntry("192.168.50.0"), "192.168.50.0/24")
        XCTAssertEqual(VPNPeerDiscovery.normalizePeerEntry("192.168.50.*"), "192.168.50.0/24")
        XCTAssertEqual(VPNPeerDiscovery.normalizePeerEntry("192.168.50.1-254"), "192.168.50.0/24")
        XCTAssertEqual(VPNPeerDiscovery.normalizePeerEntry("192.168.100.10-20"), "192.168.100.10-20")
        XCTAssertNil(VPNPeerDiscovery.normalizePeerEntry("8.8.8.0/24"))
        XCTAssertNil(VPNPeerDiscovery.normalizePeerEntry("10.0.0.0/16"))
        XCTAssertEqual(VPNPeerDiscovery.expandPeerEntryIPv4Literals("192.168.50.0/24")?.count, 254)
        XCTAssertEqual(VPNPeerDiscovery.expandPeerEntryIPv4Literals("192.168.100.10-20")?.count, 11)
        XCTAssertTrue(VPNPeerDiscovery.entryMatchesHost("192.168.50.0/24", host: "192.168.50.20"))
        XCTAssertFalse(VPNPeerDiscovery.entryMatchesHost("192.168.50.0/24", host: "192.168.100.5"))
        XCTAssertTrue(VPNInterfaceScanner.isCGNATAddress("100.101.102.103"))
        XCTAssertFalse(VPNInterfaceScanner.isCGNATAddress("192.168.1.10"))

        let idA = Identity(
            id: UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased(),
            privateKey: Curve25519.Signing.PrivateKey()
        )
        let idB = Identity(
            id: UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased(),
            privateKey: Curve25519.Signing.PrivateKey()
        )
        let portA: UInt16 = 29581
        let portB: UInt16 = 29582

        let responder = VPNPeerDiscovery(identity: idA, displayName: "Office-Mac", model: "Mac15,7", udpPort: portA)
        let querier = VPNPeerDiscovery(identity: idB, displayName: "Home-iPhone", model: "iPhone17,1", udpPort: portB)
        defer {
            responder.stop()
            querier.stop()
        }

        let foundExp = expectation(description: "Discovered VPN peer over unicast UDP")
        foundExp.assertForOverFulfill = false
        querier.onDevicesChanged = { (list: [Device]) in
            if let hit = list.first(where: { $0.id == idA.id }) {
                XCTAssertEqual(hit.name, "Office-Mac")
                XCTAssertEqual(hit.port, 9580)
                XCTAssertEqual(hit.fingerprint, idA.fingerprint.lowercased())
                foundExp.fulfill()
            }
        }

        let reverseFoundExp = expectation(description: "Responder reverse-discovered querier symmetrically")
        reverseFoundExp.assertForOverFulfill = false
        responder.onDevicesChanged = { (list: [Device]) in
            if let hit = list.first(where: { $0.id == idB.id }) {
                XCTAssertEqual(hit.name, "Home-iPhone")
                XCTAssertEqual(hit.port, 9582)
                XCTAssertEqual(hit.fingerprint, idB.fingerprint.lowercased())
                reverseFoundExp.fulfill()
            }
        }

        responder.start(initialPeers: [], visible: true, tcpPort: 9580)
        try await Task.sleep(for: .milliseconds(120))
        querier.start(initialPeers: ["127.0.0.1:\(portA)"], visible: true, tcpPort: 9582)

        await fulfillment(of: [foundExp, reverseFoundExp], timeout: 3.0)
    }

    @MainActor
    func testGatewayVPNPeerCommands() {
        let engine = ShareEngine.shared
        let prev = engine.vpnPeers
        defer {
            for p in engine.vpnPeers where !prev.contains(p) {
                engine.removeVPNPeer(p)
            }
        }

        let gw = GatewayCommands(engine: engine)
        let addReq = #"{"id":"1","type":"add_vpn_peer","payload":{"peer":"100.90.1.22"}}"#.data(using: .utf8)!
        let addResp = gw.dispatch(addReq)
        let addObj = (try? JSONSerialization.jsonObject(with: addResp) as? [String: Any]) ?? [:]
        XCTAssertEqual(addObj["ok"] as? Bool, true)
        XCTAssertTrue(engine.vpnPeers.contains("100.90.1.22"))

        let rmReq = #"{"id":"2","type":"remove_vpn_peer","payload":{"peer":"100.90.1.22"}}"#.data(using: .utf8)!
        let rmResp = gw.dispatch(rmReq)
        let rmObj = (try? JSONSerialization.jsonObject(with: rmResp) as? [String: Any]) ?? [:]
        XCTAssertEqual(rmObj["ok"] as? Bool, true)
        XCTAssertFalse(engine.vpnPeers.contains("100.90.1.22"))
    }
}
