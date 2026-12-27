// SPDX-License-Identifier: GPL-3.0-only
//
// One-time pairing. Ported to Swift from internal/sdg of unframeo
// (https://github.com/borje/unframeo, Copyright (C) 2026 Borje Granberg),
// itself a port of opensdg (https://github.com/Sonic-Amiga/opensdg,
// Copyright (C) Pavel Fedin). See THIRD_PARTY_NOTICES.md.

import Foundation
import Network

/// Pairs with the frame showing a given code.
///
/// This is the only step that needs the internet: the code means something only
/// to Frameo's servers, which introduce the phone to the frame. They receive
/// the code without its last three digits. The two devices then prove to each
/// other, inside an encrypted tunnel, that they both know the whole of it.
struct FramePairing: Sendable {
    struct Server: Sendable {
        let host: String
        let port: UInt16

        var endpoint: NWEndpoint { .hostPort(host: .init(host), port: .init(rawValue: port)!) }
    }

    static let frameoServers = [
        "sdgframeolon01.frameo.net", "sdgframeonyc01.frameo.net", "sdgframeonyc02.frameo.net",
        "sdgframeosfo01.frameo.net", "sdgframeosfo02.frameo.net",
        "sdgframeosgp01.frameo.net", "sdgframeosgp02.frameo.net",
    ].map { Server(host: $0, port: 443) }

    /// The one key Frameo's servers present. Pinning it keeps anyone who
    /// controls name resolution from posing as them.
    static let frameoServerKey = Bytes(hex: "579b1d8476a9fcdef9a3acdea4d3ddd91d9f9c228762a1c08a5b45cff933f015")!

    var servers = frameoServers
    var serverKey: Bytes? = frameoServerKey

    /// Returns the frame's permanent public key, which is also its address.
    func pair(code: String, identity: Identity) async throws -> Bytes {
        let grid = try await connect(as: identity)
        defer { grid.close() }
        return try await withTimeout(seconds: 45, throwing: .frameNotResponding) {
            let relay = try await requestRelay(for: code, on: grid)
            let tunnel = try await openRelay(relay, as: identity)
            defer { tunnel.close() }
            return try await Self.exchangeProofs(code: code, identity: identity, tunnel: tunnel)
        }
    }

    // MARK: Server

    /// Tries one server at a time, because simultaneous sessions with the same
    /// key can make a server drop the first.
    func connect(as identity: Identity) async throws -> SecureTunnel {
        for server in servers {
            let tunnel = SecureTunnel(socket: PacketSocket(to: server.endpoint, isLocal: false))
            do {
                try await withTimeout(seconds: 7, throwing: .serviceUnavailable) { [serverKey] in
                    try await tunnel.connect()
                    try await tunnel.handshake(as: identity, expectedKey: serverKey, service: .grid)
                    try await Self.negotiate(on: tunnel)
                }
                return tunnel
            } catch {
                tunnel.close()
                try Task.checkCancellation()
            }
        }
        throw FrameoError.serviceUnavailable
    }

    private static let versionMagic: UInt32 = 0xF09D_8CA8

    private static func negotiate(on tunnel: SecureTunnel) async throws {
        var version = ProtoWriter()
        version.fixed32(1, versionMagic)
        version.varint(2, 1)
        version.varint(3, 0)
        try await tunnel.send([1] + version.bytes)
        let theirs = try await awaitControl(1, on: tunnel)
        guard theirs.number(1) == UInt64(versionMagic), theirs.number(2) == 1, theirs.number(3) == 0 else {
            throw FrameoError.protocolViolation
        }

        // The first answered ping is what marks the connection as usable.
        var ping = ProtoWriter()
        ping.varint(1, 0)
        try await tunnel.send([4] + ping.bytes)
        _ = try await awaitControl(5, on: tunnel)
    }

    /// Reads until the wanted message arrives. The server may volunteer others
    /// at any time, and none of them concern a client that only pairs.
    private static func awaitControl(_ type: UInt8, on tunnel: SecureTunnel) async throws -> ProtoMessage {
        while true {
            let message = try await tunnel.receive()
            if message.first == type { return try ProtoMessage(message.dropFirst()) }
        }
    }

    // MARK: Relay

    private struct Relay {
        let server: Server
        let tunnelID: Bytes
    }

    private func requestRelay(for code: String, on grid: SecureTunnel) async throws -> Relay {
        var request = ProtoWriter()
        request.varint(1, 0)
        request.string(2, String(code.dropLast(3)))
        try await grid.send([32] + request.bytes)

        let reply = try await Self.awaitControl(33, on: grid)
        guard reply.number(2) == 0, let peer = try reply.message(3) else { throw FrameoError.codeRejected }
        guard let host = try peer.message(4), let name = host.string(1),
              let port = UInt16(exactly: host.number(2)), port > 0, let tunnelID = peer.data(5)
        else { throw FrameoError.protocolViolation }
        return Relay(server: Server(host: name, port: port), tunnelID: tunnelID)
    }

    private func openRelay(_ relay: Relay, as identity: Identity) async throws -> SecureTunnel {
        let socket = PacketSocket(to: relay.server.endpoint, isLocal: false)
        let tunnel = SecureTunnel(socket: socket)
        do {
            try await socket.connect()

            let signature = "Mdg-NaCl/binary"
            var claim = ProtoWriter()
            claim.fixed32(1, 0xF09D_8C95)
            claim.varint(2, 1)
            claim.varint(3, 0)
            claim.data(4, relay.tunnelID)
            claim.string(5, signature)
            try await socket.send([0] + claim.bytes)
            try await Self.awaitClaim(on: socket, signature: signature)

            try await tunnel.handshake(as: identity, expectedKey: nil, service: .relayed)
            return tunnel
        } catch {
            tunnel.close()
            throw error as? FrameoError == .notPaired ? FrameoError.frameNotResponding : error
        }
    }

    private static func awaitClaim(on socket: PacketSocket, signature: String) async throws {
        while true {
            let reply = try await socket.receive()
            switch reply[0] {
            case 1 where reply.count == 1:
                continue // The relay is still waiting for the frame.
            case 2:
                guard try ProtoMessage(reply.dropFirst()).string(1) == signature else {
                    throw FrameoError.protocolViolation
                }
                return
            case 3:
                throw FrameoError.frameNotResponding
            default:
                throw FrameoError.protocolViolation
            }
        }
    }

    // MARK: Proof of the code

    private static func exchangeProofs(code: String, identity: Identity, tunnel: SecureTunnel) async throws -> Bytes {
        let frameKey = await tunnel.remoteKey
        let proof = try PairingProof(
            code: code, clientKey: identity.publicKey, frameKey: frameKey, sessionKey: await tunnel.sessionKey,
            challenge: try await tunnel.receive(), scalar: NaCl.random(NaCl.keySize))
        try await tunnel.send(proof.response)

        let result: Bytes
        do {
            result = try await tunnel.receive()
        } catch FrameoError.connectionLost {
            throw FrameoError.codeRejected
        }
        guard result.count >= 33, result[0] == 5, Bytes(result[1..<33]) == proof.expectedResult else {
            throw FrameoError.codeRejected
        }
        return frameKey
    }
}

/// The answer to a frame's pairing challenge, and what the frame must say back.
///
/// The code, both long-term keys and the frame's nonce derive a keystream that
/// unmasks a point only someone who knows the code can recover.
struct PairingProof {
    let response: Bytes
    let expectedResult: Bytes

    init(code: String, clientKey: Bytes, frameKey: Bytes, sessionKey: Bytes, challenge: Bytes, scalar: Bytes) throws {
        guard challenge.count >= 97, challenge[0] == 3 else { throw FrameoError.protocolViolation }
        let challengePoint = Bytes(challenge[1..<33])
        let nonce = Bytes(challenge[33..<65])
        let masked = Bytes(challenge[65..<97])

        let codeHash = NaCl.sha512(Bytes(code.utf8) + clientKey + frameKey)
        let maskKey = Bytes(NaCl.sha512(codeHash + nonce).prefix(32))
        let mask = NaCl.xorStream(masked, nonce: Bytes(nonce.prefix(NaCl.nonceSize)), key: maskKey)

        let base = NaCl.publicKey(for: sessionKey)
        let point = try NaCl.scalarMult(mask, base)
        let responsePoint = try NaCl.scalarMult(scalar, point)
        let secret = try NaCl.scalarMult(scalar, challengePoint)

        func proof(of point: Bytes) -> Bytes {
            Bytes(NaCl.sha512(NaCl.sha512(point) + secret).prefix(32))
        }
        response = [4] + responsePoint + proof(of: challengePoint)
        expectedResult = proof(of: responsePoint)
    }
}
