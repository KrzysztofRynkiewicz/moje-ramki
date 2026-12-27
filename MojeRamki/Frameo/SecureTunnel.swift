// SPDX-License-Identifier: GPL-3.0-only
//
// SecureDeviceGrid's encrypted tunnel. Ported to Swift from internal/sdg of
// unframeo (https://github.com/borje/unframeo, Copyright (C) 2026 Borje
// Granberg), itself a port of opensdg (https://github.com/Sonic-Amiga/opensdg,
// Copyright (C) Pavel Fedin). See THIRD_PARTY_NOTICES.md.

import Foundation

/// The packets of the CurveCP-style handshake: TELL, WELC, HELO, COOK, VOCH,
/// REDY, and then MESG in both directions.
enum TunnelPacket {
    static let magic: Bytes = [0xf0, 0x9f, 0x90, 0x9f]

    static func build(_ command: String, _ payload: Bytes = []) -> Bytes {
        magic + Bytes(command.utf8) + payload
    }

    static func payload(of packet: Bytes, expecting command: String) throws -> Bytes {
        guard packet.count >= 8, Bytes(packet[0..<4]) == magic, Bytes(packet[4..<8]) == Bytes(command.utf8) else {
            throw FrameoError.protocolViolation
        }
        return Bytes(packet[8...])
    }

    static func nonce(_ label: String, counter: UInt64) -> Bytes { Bytes(label.utf8) + Bytes(bigEndian: counter) }
    static func nonce(_ label: String, tail: Bytes) -> Bytes { Bytes(label.utf8) + tail }

    static func hello(ephemeral: Identity, counter: UInt64, remoteKey: Bytes) -> Bytes {
        let key = NaCl.sharedKey(publicKey: remoteKey, privateKey: ephemeral.privateKey)
        let box = NaCl.seal(Bytes(repeating: 0, count: 64), nonce: nonce("CurveCP-client-H", counter: counter), key: key)
        return build("HELO", ephemeral.publicKey + Bytes(bigEndian: counter) + box)
    }

    static func openCookie(_ payload: Bytes, ephemeral: Identity, remoteKey: Bytes) throws -> (remoteEphemeral: Bytes, cookie: Bytes) {
        guard payload.count >= 160 else { throw FrameoError.protocolViolation }
        let key = NaCl.sharedKey(publicKey: remoteKey, privateKey: ephemeral.privateKey)
        let plain = try NaCl.open(
            Bytes(payload[16..<160]), nonce: nonce("CurveCPK", tail: Bytes(payload[0..<16])), key: key)
        return (Bytes(plain[0..<32]), Bytes(plain[32...]))
    }

    static func vouch(
        cookie: Bytes, counter: UInt64, nonceTail: Bytes, identity: Identity, ephemeralPublicKey: Bytes,
        remoteKey: Bytes, sessionKey: Bytes, property: Bytes?
    ) -> Bytes {
        let vouchKey = NaCl.sharedKey(publicKey: remoteKey, privateKey: identity.privateKey)
        let inner = NaCl.seal(ephemeralPublicKey, nonce: nonce("CurveCPV", tail: nonceTail), key: vouchKey)
        let trailer: Bytes = if let property { [1] + property } else { [0] }
        let outer = identity.publicKey + nonceTail + inner + trailer
        let sealed = NaCl.seal(outer, nonce: nonce("CurveCP-client-I", counter: counter), key: sessionKey)
        return build("VOCH", cookie + Bytes(bigEndian: counter) + sealed)
    }

    /// One entry of the VOCH trailer: how the caller says what it is calling.
    static func property(_ name: String, _ value: Bytes) -> Bytes {
        [UInt8(name.utf8.count)] + Bytes(name.utf8) + [0, UInt8(value.count)] + value
    }

    static func message(_ data: Bytes, counter: UInt64, sessionKey: Bytes) -> Bytes {
        let plain = Bytes(bigEndian: UInt16(data.count)) + data
        let sealed = NaCl.seal(plain, nonce: nonce("CurveCP-client-M", counter: counter), key: sessionKey)
        return build("MESG", Bytes(bigEndian: counter) + sealed)
    }

    static func openMessage(_ payload: Bytes, sessionKey: Bytes) throws -> Bytes {
        let plain = try openCounted(payload, label: "CurveCP-server-M", sessionKey: sessionKey)
        guard plain.count >= 2 else { throw FrameoError.protocolViolation }
        let length = Int(plain.bigEndian(at: 0, as: UInt16.self))
        guard length <= plain.count - 2 else { throw FrameoError.protocolViolation }
        return Bytes(plain[2..<(2 + length)])
    }

    static func openCounted(_ payload: Bytes, label: String, sessionKey: Bytes) throws -> Bytes {
        guard payload.count >= 8 + NaCl.overhead else { throw FrameoError.protocolViolation }
        let counter = payload.bigEndian(at: 0, as: UInt64.self)
        return try NaCl.open(Bytes(payload[8...]), nonce: nonce(label, counter: counter), key: sessionKey)
    }
}

actor SecureTunnel {
    enum Service {
        /// A Frameo server. An unlicensed client presents an all-zero certificate.
        case grid
        /// A frame reached through the relay, which has already announced us.
        case relayed
        /// A frame on the local network, which has to be told what we want.
        case local(String)

        var property: Bytes? {
            switch self {
            case .grid: TunnelPacket.property("certificate", Bytes(repeating: 0, count: 128))
            case .relayed: nil
            case .local(let name): TunnelPacket.property("protocol", Bytes(name.utf8))
            }
        }
    }

    private let socket: PacketSocket
    private var counter: UInt64 = 0
    private(set) var remoteKey = Bytes()
    private(set) var sessionKey = Bytes()

    init(socket: PacketSocket) {
        self.socket = socket
    }

    nonisolated func connect() async throws { try await socket.connect() }

    /// `expectedKey` is the long-term key the other side must prove it holds.
    /// Only pairing leaves it out, because learning that key is its purpose.
    func handshake(as identity: Identity, expectedKey: Bytes?, service: Service) async throws {
        try await socket.send(TunnelPacket.build("TELL"))
        remoteKey = Bytes(try TunnelPacket.payload(of: try await socket.receive(), expecting: "WELC").prefix(NaCl.keySize))
        guard remoteKey.count == NaCl.keySize, expectedKey == nil || expectedKey == remoteKey else {
            throw FrameoError.protocolViolation
        }

        let ephemeral = Identity()
        try await socket.send(TunnelPacket.hello(ephemeral: ephemeral, counter: nextCounter(), remoteKey: remoteKey))

        let cook = try TunnelPacket.payload(of: try await socket.receive(), expecting: "COOK")
        let (remoteEphemeral, cookie) = try TunnelPacket.openCookie(cook, ephemeral: ephemeral, remoteKey: remoteKey)
        sessionKey = NaCl.sharedKey(publicKey: remoteEphemeral, privateKey: ephemeral.privateKey)

        try await socket.send(TunnelPacket.vouch(
            cookie: cookie, counter: nextCounter(), nonceTail: NaCl.random(16), identity: identity,
            ephemeralPublicKey: ephemeral.publicKey, remoteKey: remoteKey, sessionKey: sessionKey,
            property: service.property))

        let ready: Bytes
        do {
            ready = try await socket.receive()
        } catch FrameoError.connectionLost {
            // Hanging up on the vouch is how a frame turns away a caller it
            // does not know.
            throw FrameoError.notPaired
        }
        _ = try TunnelPacket.openCounted(
            try TunnelPacket.payload(of: ready, expecting: "REDY"), label: "CurveCP-server-R", sessionKey: sessionKey)
    }

    func send(_ data: Bytes) async throws {
        try await socket.send(TunnelPacket.message(data, counter: nextCounter(), sessionKey: sessionKey))
    }

    func receive() async throws -> Bytes {
        let packet = try await socket.receive()
        return try TunnelPacket.openMessage(try TunnelPacket.payload(of: packet, expecting: "MESG"), sessionKey: sessionKey)
    }

    nonisolated func close() { socket.close() }

    /// One counter covers every packet encrypted on this connection.
    private func nextCounter() -> UInt64 {
        defer { counter += 1 }
        return counter
    }
}
