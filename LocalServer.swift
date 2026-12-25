import Foundation
import Network
import CommonCrypto
import WebRTC

/// Runs a small HTTP + WebSocket server on the local Wi-Fi.
/// A browser opens the demo page, its JavaScript sends a WebRTC
/// offer over the WebSocket, and this server answers so the browser
/// receives LoopCam's application-owned video track.
///
/// Signaling flow (initiated by the browser, answered by the app):
///   browser -> {"type":"offer","sdp":...}
///   app     -> {"type":"answer","sdp":...}
///   both    -> {"type":"candidate", ...}
final class LocalServer: NSObject {
    static let shared = LocalServer()

    private var listener: NWListener?
    private var connections: [ObjectIdentifier: (connection: NWConnection, box: ConnectionBox)] = [:]
    private(set) var isRunning = false

    var onStateChange: ((Bool) -> Void)?

    private let demoPage = BrowserDemoPage.html

    struct ConnectionBox {
        var handshakeDone = false
        var buffer = Data()
    }

    func start() {
        guard !isRunning else { return }
        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        guard let listener = try? NWListener(using: params, on: .init(integerLiteral: 8080)) else {
            onStateChange?(false)
            return
        }
        self.listener = listener
        listener.newConnectionHandler = { [weak self] connection in
            self?.handle(connection)
        }
        listener.stateUpdateHandler = { [weak self] state in
            switch state {
            case .ready:
                self?.isRunning = true
                self?.onStateChange?(true)
            case .failed, .cancelled:
                self?.isRunning = false
                self?.onStateChange?(false)
            default:
                break
            }
        }
        listener.start(queue: .global(qos: .utility))
    }

    func stop() {
        listener?.cancel()
        listener = nil
        connections.values.forEach { $0.connection.cancel() }
        connections.removeAll()
        isRunning = false
        onStateChange?(false)
    }

    var localURLString: String {
        "http://\(getWiFiAddress() ?? "0.0.0.0"):8080"
    }

    private func handle(_ connection: NWConnection) {
        connections[ObjectIdentifier(connection)] = (connection, ConnectionBox())
        connection.start(queue: .global(qos: .utility))
        receive(on: connection)
    }

    private func receive(on connection: NWConnection) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, done, error in
            guard let self else { return }
            if let data { self.ingest(data, on: connection) }
            if error != nil {
                WebSocketPeerRegistry.shared.removePeer(for: connection)
                self.connections.removeValue(forKey: ObjectIdentifier(connection))
                return
            }
            if !done {
                self.receive(on: connection)
            }
        }
    }

    private func ingest(_ data: Data, on connection: NWConnection) {
        var box = connections[ObjectIdentifier(connection)]?.box ?? ConnectionBox()
        box.buffer.append(data)

        if !box.handshakeDone {
            guard let headerEnd = box.buffer.range(of: Data("\r\n\r\n".utf8)) else {
                connections[ObjectIdentifier(connection)] = (connection, box)
                return
            }
            let headerData = box.buffer.subdata(in: box.buffer.startIndex..<headerEnd.lowerBound)
            guard let headerText = String(data: headerData, encoding: .utf8) else { return }
            let requestLine = headerText.components(separatedBy: "\r\n").first ?? ""

            if requestLine.contains("/ws") {
                guard let keyLine = headerText.components(separatedBy: "\r\n")
                    .first(where: { $0.lowercased().hasPrefix("sec-websocket-key:") }) else { return }
                let key = keyLine
                    .split(separator: ":", maxSplits: 1)
                    .last?
                    .trimmingCharacters(in: CharacterSet.whitespaces) ?? ""
                let input = Array("\(key)258EAFA5-E914-47DA-95CA-C5AB0DC85B11".utf8)
                var digest = [UInt8](repeating: 0, count: Int(CC_SHA1_DIGEST_LENGTH))
                input.withUnsafeBufferPointer { buffer in
                    _ = CC_SHA1(buffer.baseAddress, CC_LONG(input.count), &digest)
                }
                let accept = Data(digest).base64EncodedString()
                let response = "HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: \(accept)\r\n\r\n"
                connection.send(content: Data(response.utf8), completion: .contentProcessed { _ in })
                box.handshakeDone = true
                box.buffer = Data()
                connections[ObjectIdentifier(connection)] = (connection, box)
                let peer = WebSocketPeerRegistry.shared.createPeer(connection: connection, engine: StreamEngine.shared)
                send(json: ["type": "hello", "peer": peer.id.uuidString], to: connection)
            } else {
                let body = demoPage
                let response = "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n" + body
                connection.send(content: Data(response.utf8), completion: .contentProcessed { [weak self] _ in
                    connection.cancel()
                    self?.connections.removeValue(forKey: ObjectIdentifier(connection))
                })
            }
        } else {
            if let text = Self.decodeWebSocketFrame(from: &box.buffer) {
                connections[ObjectIdentifier(connection)] = (connection, box)
                if var json = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any] {
                    WebSocketPeerRegistry.shared.route(json: json, from: connection)
                }
            } else {
                connections[ObjectIdentifier(connection)] = (connection, box)
            }
        }
    }

    func send(json: [String: Any], to connection: NWConnection) {
        guard let payload = try? JSONSerialization.data(withJSONObject: json, options: []) else { return }
        connection.send(content: Self.encodeWebSocketFrame(payload), completion: .contentProcessed { _ in })
    }

    // MARK: - WebSocket frame codecs (server -> client is unmasked)

    static func encodeWebSocketFrame(_ payload: Data) -> Data {
        var frame = Data([0x81]) // FIN + text
        let length = payload.count
        if length < 126 {
            frame.append(UInt8(length))
        } else if length <= UInt16.max {
            frame.append(126)
            frame.append(UInt8((length >> 8) & 0xFF))
            frame.append(UInt8(length & 0xFF))
        } else {
            frame.append(127)
            for shift in stride(from: 56, through: 0, by: -8) {
                frame.append(UInt8((UInt64(length) >> shift) & 0xFF))
            }
        }
        frame.append(payload)
        return frame
    }

    static func decodeWebSocketFrame(from buffer: inout Data) -> String? {
        guard buffer.count > 2 else { return nil }
        let bytes = [UInt8](buffer)
        guard bytes[0] & 0x0F == 0x1 else { return nil }
        var index = 2
        let payloadLength = Int(bytes[1] & 0x7F)
        let masked = bytes[1] & 0x80 != 0
        var length = payloadLength
        if payloadLength == 126 {
            guard buffer.count >= 4 else { return nil }
            length = Int(bytes[2]) << 8 | Int(bytes[3])
            index = 4
        } else if payloadLength == 127 {
            guard buffer.count >= 10 else { return nil }
            length = 0
            for i in 2..<10 { length = length << 8 | Int(bytes[i]) }
            index = 10
        }
        var maskKey: [UInt8] = []
        if masked {
            guard buffer.count >= index + 4 else { return nil }
            maskKey = Array(bytes[index..<index+4])
            index += 4
        }
        guard buffer.count >= index + length else { return nil }
        var payload = Array(bytes[index..<index+length])
        if masked {
            for i in 0..<payload.count { payload[i] ^= maskKey[i % 4] }
        }
        buffer.removeSubrange(buffer.startIndex..<buffer.startIndex + index + length)
        return String(bytes: payload, encoding: .utf8)
    }

    private func getWiFiAddress() -> String? {
        var address: String?
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }
        var ptr: UnsafeMutablePointer<ifaddrs>? = first
        while let current = ptr {
            defer { ptr = current.pointee.ifa_next }
            let interface = current.pointee
            guard let addr = interface.ifa_addr,
                  addr.pointee.sa_family == sa_family_t(AF_INET) else { continue }
            let name = String(cString: interface.ifa_name)
            guard name == "en0" else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(addr, socklen_t(addr.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                address = String(cString: host)
            }
        }
        return address
    }
}

/// Keeps WebRTC peer connections created per browser tab.
final class WebSocketPeerRegistry: NSObject, RTCPeerConnectionDelegate {
    static let shared = WebSocketPeerRegistry()
    private var peers: [WebSocketPeer] = []

    func createPeer(connection: NWConnection, engine: StreamEngine) -> WebSocketPeer {
        let peer = WebSocketPeer(id: UUID(), connection: connection, engine: engine, delegate: self)
        peers.append(peer)
        return peer
    }

    func removePeer(for connection: NWConnection) {
        peers.removeAll { $0.connection === connection }
    }

    func route(json: [String: Any], from connection: NWConnection) {
        guard let peer = peers.first(where: { $0.connection === connection }) else { return }
        peer.handleMessage(json: json)
    }

    func peerConnectionShouldNegotiate(_ peerConnection: RTCPeerConnection) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didChange stateChanged: RTCIceConnectionState) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didChange stateChanged: RTCSignalingState) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didAdd stream: RTCMediaStream) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didRemove stream: RTCMediaStream) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didOpen dataChannel: RTCDataChannel) {}

    func peerConnection(_ peerConnection: RTCPeerConnection, didGenerate candidate: RTCIceCandidate) {
        guard let peer = peers.first(where: { $0.pc === peerConnection }) else { return }
        LocalServer.shared.send(json: [
            "type": "candidate",
            "candidate": candidate.sdp,
            "sdpMid": candidate.sdpMid ?? "",
            "sdpMLineIndex": candidate.sdpMLineIndex
        ], to: peer.connection)
    }

    func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCIceGatheringState) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didRemove candidates: [RTCIceCandidate]) {}
}

/// One browser tab connected over the WebSocket.
final class WebSocketPeer {
    let id: UUID
    let connection: NWConnection
    private let engine: StreamEngine
    private let delegate: RTCPeerConnectionDelegate
    var pc: RTCPeerConnection?

    init(id: UUID, connection: NWConnection, engine: StreamEngine, delegate: RTCPeerConnectionDelegate) {
        self.id = id
        self.connection = connection
        self.engine = engine
        self.delegate = delegate
    }

    func handleMessage(json: [String: Any]) {
        switch json["type"] as? String {
        case "offer":
            let config = RTCConfiguration()
            config.sdpSemantics = .unifiedPlan
            guard let pc = engine.makePeerConnection(config: config, delegate: delegate) else { return }
            pc.add(engine.videoTrack, streamIds: ["loopcam"])
            self.pc = pc
            guard let sdp = json["sdp"] as? String else { return }
            let desc = RTCSessionDescription(type: .offer, sdp: sdp)
            pc.setRemoteDescription(desc) { [weak self] _ in
                let constraints = RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)
                pc.answer(for: constraints) { answer, _ in
                    guard let answer else { return }
                    pc.setLocalDescription(answer) { _ in
                        guard let self else { return }
                        LocalServer.shared.send(json: ["type": "answer", "sdp": answer.sdp], to: self.connection)
                    }
                }
            }
        case "candidate":
            guard let cands = json["candidate"] as? String else { return }
            let mid = json["sdpMid"] as? String ?? ""
            let line = json["sdpMLineIndex"] as? Int32 ?? 0
            pc?.add(RTCIceCandidate(sdp: cands, sdpMLineIndex: line, sdpMid: mid)) { _ in }
        default:
            break
        }
    }
}
