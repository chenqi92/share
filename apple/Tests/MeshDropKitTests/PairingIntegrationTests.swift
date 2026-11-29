import Combine
import Network
import XCTest
@testable import MeshDropKit

@MainActor
final class PairingIntegrationTests: XCTestCase {
    func testPairingDecisionsAndReverseFileTransfer() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        func engine(_ name: String) -> ShareEngine {
            ShareEngine(identity: Identity(id: name, privateKey: .init()),
                        trustStore: TrustStore(storeURL: root.appendingPathComponent(name + ".trust")),
                        resumeStore: ResumeStore(storeURL: root.appendingPathComponent(name + ".resume")),
                        receiveDirectory: root.appendingPathComponent(name))
        }
        let client = engine("client"), server = engine("server")
        let (outbound, serverDevice) = try await listen(server)
        let (reverse, clientDevice) = try await listen(client)
        defer { outbound.cancel(); reverse.cancel(); client.stop(); server.stop() }

        for decision in [PairingDecision.reject, .allowOnce, .trust] {
            let pending = expectation(description: "receiver presents a single request")
            let subscription = server.$pendingPairings.filter { !$0.isEmpty }.first().sink { _ in pending.fulfill() }
            let done = expectation(description: "pairing handshake finishes")
            var remembered = false
            Task {
                remembered = await client.requestPairing(to: serverDevice)
                done.fulfill()
            }
            await fulfillment(of: [pending], timeout: 5)
            let request = try XCTUnwrap(server.pendingPairings.first)
            XCTAssertEqual(request.peer.fingerprint, client.identity.fingerprint)
            XCTAssertTrue(request.canRemember)
            server.respondToPairing(request.id, decision: decision)
            // A second surface can still deliver a stale tap.
            server.respondToPairing(request.id, decision: .trust)
            await fulfillment(of: [done], timeout: 5)
            XCTAssertEqual(remembered, decision == .trust)
            XCTAssertEqual(client.trusted.map(\.fingerprint), remembered ? [server.identity.fingerprint] : [])
            XCTAssertEqual(server.trusted.map(\.fingerprint), remembered ? [client.identity.fingerprint] : [])
            XCTAssertTrue(client.history.isEmpty && server.history.isEmpty)
            subscription.cancel()
        }
        let persisted = await TrustStore(storeURL: root.appendingPathComponent("client.trust")).snapshot()
        XCTAssertEqual(persisted.map(\.fingerprint), [server.identity.fingerprint])

        let offers = client.$pendingFileOffers.sink { XCTAssertTrue($0.isEmpty) }
        let pairings = client.$pendingPairings.sink { XCTAssertTrue($0.isEmpty) }
        for (name, bytes) in [("sample.txt", Data("reverse transfer".utf8)), ("empty.txt", Data())] {
            let source = root.appendingPathComponent(name)
            try bytes.write(to: source)
            let completed = expectation(description: "receiver confirms \(name)")
            let completion = server.$history.filter { items in
                guard let item = items.first, item.status == .completed,
                      case let .file(filename, _, _) = item.kind else { return false }
                return filename == name
            }.first().sink { _ in completed.fulfill() }
            server.sendFile(to: clientDevice, sourceURL: source)
            await fulfillment(of: [completed], timeout: 8)
            guard case .file(_, _, let url?) = client.history.first?.kind else { return XCTFail("No received file") }
            XCTAssertEqual(try Data(contentsOf: url), bytes)
            completion.cancel()
        }
        withExtendedLifetime((offers, pairings)) {}

    }

    func testDirectFileSendEstablishesMutualTrustAndSkipsSecondOfferPrompt() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        func engine(_ name: String) -> ShareEngine {
            ShareEngine(identity: Identity(id: name, privateKey: .init()),
                        trustStore: TrustStore(storeURL: root.appendingPathComponent(name + ".trust")),
                        resumeStore: ResumeStore(storeURL: root.appendingPathComponent(name + ".resume")),
                        receiveDirectory: root.appendingPathComponent(name))
        }
        let sender = engine("sender"), receiver = engine("receiver")
        let previousAutoAccept = UserDefaults.standard.object(forKey: "meshdrop.autoReceiveTrusted")
        defer {
            if let previousAutoAccept {
                UserDefaults.standard.set(previousAutoAccept, forKey: "meshdrop.autoReceiveTrusted")
            } else {
                UserDefaults.standard.removeObject(forKey: "meshdrop.autoReceiveTrusted")
            }
        }
        receiver.autoAcceptFromTrusted = false // Even if autoAcceptFromTrusted is false, approving pairing on this connection skips a duplicate offer prompt.
        let (l1, receiverDevice) = try await listen(receiver)
        let (l2, senderDevice) = try await listen(sender)
        defer { l1.cancel(); l2.cancel(); sender.stop(); receiver.stop() }

        let fileA = root.appendingPathComponent("first.txt")
        let fileB = root.appendingPathComponent("second.txt")
        try Data("hello-a".utf8).write(to: fileA)
        try Data("hello-b".utf8).write(to: fileB)

        let pairingArrived = expectation(description: "single pairing request presented")
        let subPair = receiver.$pendingPairings.filter { !$0.isEmpty }.first().sink { _ in pairingArrived.fulfill() }
        let noOffers = receiver.$pendingFileOffers.sink { XCTAssertTrue($0.isEmpty) }
        let bothDone = expectation(description: "both files received without second prompt")
        let subDone = receiver.$history.filter { items in
            items.filter { $0.status == .completed }.count == 2
        }.first().sink { _ in bothDone.fulfill() }

        sender.sendFiles(to: receiverDevice, sourceURLs: [fileA, fileB])
        await fulfillment(of: [pairingArrived], timeout: 5)
        try await Task.sleep(for: .milliseconds(100))
        // Deduplicated: only 1 pairing request even for 2 concurrent file sends.
        XCTAssertEqual(receiver.pendingPairings.count, 1)
        let req = try XCTUnwrap(receiver.pendingPairings.first)
        receiver.respondToPairing(req.id, decision: .trust)
        await fulfillment(of: [bothDone], timeout: 8)

        // Mutual trust established automatically from direct file send!
        XCTAssertEqual(sender.trusted.map(\.fingerprint), [receiver.identity.fingerprint])
        XCTAssertEqual(receiver.trusted.map(\.fingerprint), [sender.identity.fingerprint])

        // Reverse reply now requires zero pairing prompts on sender.
        let noSenderPairings = sender.$pendingPairings.sink { XCTAssertTrue($0.isEmpty) }
        let replyReceived = expectation(description: "reverse text received without pairing")
        let subReply = sender.$history.filter { items in
            items.contains { if case .text("got it") = $0.kind { return true }; return false }
        }.first().sink { _ in replyReceived.fulfill() }
        receiver.sendText(to: senderDevice, content: "got it")
        await fulfillment(of: [replyReceived], timeout: 5)

        withExtendedLifetime((subPair, noOffers, subDone, noSenderPairings, subReply)) {}
    }

    private func listen(_ engine: ShareEngine) async throws -> (NWListener, Device) {
        let parameters = try TransportSecurity.parameters(identity: engine.identity)
        parameters.requiredInterfaceType = .loopback
        let listener = try NWListener(using: parameters)
        let ready = expectation(description: "loopback listener ready")
        listener.stateUpdateHandler = { if case .ready = $0 { ready.fulfill() } }
        listener.newConnectionHandler = { connection in Task { await engine.acceptIncoming(connection) } }
        listener.start(queue: .global())
        await fulfillment(of: [ready], timeout: 5)
        let port = try XCTUnwrap(listener.port)
        return (listener, Device(id: engine.identity.id, name: engine.identity.id, os: .macos,
                                 fingerprint: engine.identity.fingerprint, port: port.rawValue,
                                 discoveryEndpoint: .hostPort(host: "127.0.0.1", port: port)))
    }
}
