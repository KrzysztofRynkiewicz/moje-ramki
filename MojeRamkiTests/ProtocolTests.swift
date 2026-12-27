// SPDX-License-Identifier: GPL-3.0-only
//
// The vectors come from unframeo (https://github.com/borje/unframeo, Copyright
// (C) 2026 Borje Granberg), which produced them by running the original C
// implementation with fixed random inputs. Matching them byte for byte shows
// that the port speaks the real protocol and not just its own dialect.

import Foundation
import Testing

@testable import MojeRamki

private func counting(from start: UInt8, _ count: Int = 32) -> Bytes { (0..<count).map { start + UInt8($0) } }

struct ReferenceVectorTests {
    private let client = Identity(privateKey: counting(from: 0x01))
    private let server = Identity(privateKey: counting(from: 0xa0))
    private let ephemeral = Identity(privateKey: counting(from: 0x50))
    private let serverEphemeral = Identity(privateKey: counting(from: 0x80))
    private var sessionKey: Bytes {
        NaCl.sharedKey(publicKey: serverEphemeral.publicKey, privateKey: ephemeral.privateKey)
    }

    private func framed(_ packet: Bytes) -> String { (Bytes(bigEndian: UInt16(packet.count)) + packet).hex }

    @Test func keys() {
        #expect(client.publicKey.hex == "07a37cbc142093c8b755dc1b10e86cb426374ad16aa853ed0bdfc0b2b86d1c7c")
        #expect(server.publicKey.hex == "605a725d2a4adfeeb1a29e17edd621c1b7593ee8cdbc44ac6c4ab6e2f805d23c")
        #expect(ephemeral.publicKey.hex == "392d174a38b3b1beafaf1fe824870841c5fa531bc6eafdb6402c124664488c1c")
        #expect(sessionKey.hex == "e6c55502fce47eaddcf296ef4219ed87eba5692dc84bedf702ea8915ba744d30")
    }

    @Test func hello() {
        let packet = TunnelPacket.hello(ephemeral: ephemeral, counter: 0, remoteKey: server.publicKey)
        #expect(framed(packet) == """
            0080f09f909f48454c4f392d174a38b3b1beafaf1fe824870841c5fa531bc6eafdb6402c124664488c1c0000\
            0000000000003b8c384e099796e1c716e8debb6a7dffd80a999048d5973f6aa2cb900b581950ae08306f0cea1f0a\
            22ffebdcec3ee6c27676f5d579c942ea2207ca945ac5c5e71e533cfae28d05629da0820dd34640b8
            """)
    }

    @Test func vouch() {
        let packet = TunnelPacket.vouch(
            cookie: counting(from: 0, 96), counter: 1, nonceTail: counting(from: 0xe0, 16), identity: client,
            ephemeralPublicKey: ephemeral.publicKey, remoteKey: server.publicKey, sessionKey: sessionKey,
            property: SecureTunnel.Service.grid.property)
        #expect(framed(packet) == """
            016ff09f909f564f4348000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f2021\
            22232425262728292a2b2c2d2e2f303132333435363738393a3b3c3d3e3f404142434445464748494a4b4c4d4e4f\
            505152535455565758595a5b5c5d5e5f0000000000000001ba5c7b1d43165fb3a68ffb67530169769883fe77b863\
            69fe3d149316889ba5cc8b9886aa43a4ecafb6ca4e209ad794e4dbcdbab8b837ab54a4e00287a544909774fad668\
            e70d881afa58a317c12f94d67dcec45c9aa6dd65d84d8f8a1139de5c1141c48cb62c1e89d3178c997c197042581a\
            5878ac340ab1f8c3b267388098aed1abdbde30f5d1e57997786158861d8ccee097209944bc80078a2e4d1507e646\
            0c865143cec56283d5da25eca84bfdfb2ed448115af3e7415cee02423e6224c7d17cb8d1bdd04810e775e3b31485\
            acd40aaf075bf5d2ad0737e173e2f83b18bc071eeab64018eabbc85541ef7aa8030a06c186956510e0370a2a4687\
            9a5ecf
            """)
    }

    @Test func message() {
        let packet = TunnelPacket.message(Bytes("frameo".utf8), counter: 2, sessionKey: sessionKey)
        #expect(framed(packet) == "0028f09f909f4d45534700000000000000022aae70bb95881fa9c2a612d7f5d401fc291d6e7f2fabe4a3")
    }

    @Test func pairingProof() throws {
        let challenge = [3] + Bytes(hex: "358072d6365880d1aeea329adf9121383851ed21a28e3b75e965d0d2cd166254")!
            + counting(from: 0x40) + counting(from: 0x70)
        let proof = try PairingProof(
            code: "12345678", clientKey: counting(from: 0x01), frameKey: counting(from: 0xa0),
            sessionKey: counting(from: 0x10), challenge: challenge, scalar: counting(from: 0xc0))
        #expect(proof.response.hex == """
            04eff3f1b06110e23bc2858f1db21b409aa90866a9260cbc4fd186a4ce62cf1e5b\
            6ebdb5069bb8cc08c63a7a3b75443684834276b803b131045d47637327432965
            """)
        #expect(proof.expectedResult.hex == "c9886c250d44939dec0b21aacc133ab1b78695397b0c5f383fa7e4c055ab23f7")
    }

    @Test func shortChallengeIsRejected() {
        #expect(throws: FrameoError.protocolViolation) {
            try PairingProof(
                code: "12345678", clientKey: counting(from: 1), frameKey: counting(from: 1),
                sessionKey: counting(from: 1), challenge: [3] + counting(from: 0, 95), scalar: counting(from: 1))
        }
    }

    @Test func tamperedMessageIsRejected() throws {
        let nonce = TunnelPacket.nonce("CurveCP-server-M", counter: 7)
        let sealed = NaCl.seal([0, 2, 10, 20, 99], nonce: nonce, key: sessionKey)
        let payload = Bytes(bigEndian: UInt64(7)) + sealed
        #expect(try TunnelPacket.openMessage(payload, sessionKey: sessionKey) == [10, 20])

        var tampered = payload
        tampered[tampered.count - 1] ^= 1
        #expect(throws: FrameoError.protocolViolation) { try TunnelPacket.openMessage(tampered, sessionKey: sessionKey) }
    }
}

struct FrameMessageTests {
    @Test func headerDescribesThePhoto() throws {
        let taken = Date(timeIntervalSince1970: 1_700_000_000)
        let (type, payload) = try #require(FrameMessage.decode(FrameMessage.header(id: 5, size: 300, takenAt: taken)))
        let media = try ProtoMessage(payload)
        #expect(type == FrameMessage.media)
        #expect(media.number(1) == 300)
        #expect(media.string(5) == "jpg")
        #expect(media.number(6) == 10, "5 as a zigzag varint")
        #expect(media.number(9) == 3_400_000_000_000)
        #expect(media.number(12) == 1)
    }

    @Test func onlyTheLastSegmentAsksForAReceipt() throws {
        let middle = try ProtoMessage(#require(FrameMessage.decode(FrameMessage.segment([1, 2], receiptID: nil))).payload)
        let last = try ProtoMessage(#require(FrameMessage.decode(FrameMessage.segment([3], receiptID: 900))).payload)
        #expect(middle.data(1) == [1, 2] && middle.number(16) == 0)
        #expect(last.data(1) == [3] && last.number(16) == 900)
    }

    @Test func fullSegmentFitsWhatAFrameAccepts() {
        let segment = FrameMessage.segment(Bytes(repeating: 1, count: FrameMessage.segmentSize), receiptID: .max)
        #expect(segment.count <= 16_416)
    }

    @Test func unknownMessagesAreIgnored() {
        #expect(FrameMessage.decode([0, 0, 0, 99, 0, 0, 0, 6]) == nil)
        #expect(FrameMessage.decode([0, 0, 0]) == nil)
        #expect(FrameMessage.decode([0, 0, 0, 20, 0, 0, 0, 6])?.type == 6)
    }

    @Test(arguments: [[0x08], [0x0a, 0x05, 0x01], [0x08, 0xff, 0xff], [0x0b], [0x00]] as [Bytes])
    func malformedProtobufIsRejected(_ bytes: Bytes) {
        #expect(throws: FrameoError.protocolViolation) { try ProtoMessage(bytes) }
    }
}
