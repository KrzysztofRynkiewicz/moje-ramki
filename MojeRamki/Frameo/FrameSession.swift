// SPDX-License-Identifier: GPL-3.0-only
//
// Frameo's photo transfer messages. Ported to Swift from internal/frameo of
// unframeo (https://github.com/borje/unframeo, Copyright (C) 2026 Borje
// Granberg). See THIRD_PARTY_NOTICES.md.

import Foundation

/// The messages exchanged with a frame: a two-word header and a protobuf.
enum FrameMessage {
    static let getInfo: UInt32 = 1
    static let clientInfo: UInt32 = 3
    static let media: UInt32 = 4
    static let mediaData: UInt32 = 5
    static let receipt: UInt32 = 6

    /// How much of a photo goes in one message. It leaves room for the
    /// message's own encoding within the 16,416 bytes a frame accepts.
    static let segmentSize = 16_000

    private static let prefix: UInt32 = 18
    /// Seen in replies from newer (beta) frame software; the layout is the same.
    private static let newerPrefix: UInt32 = 20

    static func encode(_ type: UInt32, _ payload: Bytes) -> Bytes {
        Bytes(bigEndian: prefix) + Bytes(bigEndian: type) + payload
    }

    static func decode(_ message: Bytes) -> (type: UInt32, payload: Bytes)? {
        guard message.count >= 8 else { return nil }
        let found = message.bigEndian(at: 0, as: UInt32.self)
        guard found == prefix || found == newerPrefix else { return nil }
        return (message.bigEndian(at: 4, as: UInt32.self), Bytes(message[8...]))
    }

    static func introduction(name: String) -> Bytes {
        var info = ProtoWriter()
        info.string(1, name)
        return encode(clientInfo, info.bytes)
    }

    static func header(id: Int64, size: Int, takenAt: Date) -> Bytes {
        var media = ProtoWriter()
        media.varint(1, UInt64(size))
        media.float(3, 0.5)
        media.float(4, 0.5)
        media.string(5, "jpg")
        media.zigzag(6, id)
        media.zigzag(9, Int64(takenAt.timeIntervalSince1970 * 1000))
        media.zigzag(10, id)
        // FIT_INSIDE: show the whole photo. The alternative crops to the
        // middle, which cuts people's heads off in portrait photos.
        media.varint(12, 1)
        return encode(FrameMessage.media, media.bytes)
    }

    static func segment(_ data: some Collection<UInt8>, receiptID: Int64?) -> Bytes {
        var segment = ProtoWriter()
        segment.data(1, data)
        if let receiptID { segment.varint(16, UInt64(receiptID)) }
        return encode(mediaData, segment.bytes)
    }
}

protocol PhotoSession: Sendable {
    /// Returns once the frame has confirmed that it stored the photo.
    func send(jpeg: Data, takenAt: Date, progress: @escaping @Sendable (Double) -> Void) async throws
    func close() async
}

/// A direct connection to one frame over the local network. No server is
/// involved, and the frame has to prove it holds the key it was paired with.
actor FrameSession: PhotoSession {
    private static let localService = "framedump_local"

    private let tunnel: SecureTunnel
    private let senderName: String
    private var reader: Task<Void, Never>?
    private var nextID = Int64(Date().timeIntervalSince1970 * 1000)

    private var receipts: [Int64: Int] = [:]
    private var waiting: (id: Int64, continuation: CheckedContinuation<Int, Error>)?
    private var failure: Error?

    private init(tunnel: SecureTunnel, senderName: String) {
        self.tunnel = tunnel
        self.senderName = senderName
    }

    static func open(frameKey: Bytes, identity: Identity, senderName: String) async throws -> FrameSession {
        let endpoint = try await FrameFinder.find(frameKey)
        let tunnel = SecureTunnel(socket: PacketSocket(to: endpoint, isLocal: true))
        do {
            try await withTimeout(seconds: 15, throwing: .frameNotFound) {
                try await tunnel.connect()
                try await tunnel.handshake(as: identity, expectedKey: frameKey, service: .local(localService))
            }
        } catch {
            tunnel.close()
            throw error
        }
        let session = FrameSession(tunnel: tunnel, senderName: senderName)
        await session.startReading()
        return session
    }

    func send(jpeg: Data, takenAt: Date, progress: @escaping @Sendable (Double) -> Void) async throws {
        try await withTaskCancellationHandler {
            // The frame files incoming bytes under the photo's id, so every
            // attempt gets a fresh one. Reusing it could join two halves of
            // different attempts.
            let id = newID()
            let receiptID = newID()
            try await transmit(FrameMessage.header(id: id, size: jpeg.count, takenAt: takenAt))

            var offset = 0
            var reported = 0.0
            while offset < jpeg.count {
                let end = min(offset + FrameMessage.segmentSize, jpeg.count)
                let isLast = end == jpeg.count
                try await transmit(FrameMessage.segment(jpeg[offset..<end], receiptID: isLast ? receiptID : nil))
                offset = end
                let fraction = Double(offset) / Double(jpeg.count)
                if isLast || fraction - reported >= 0.05 {
                    reported = fraction
                    progress(fraction)
                }
            }

            let code = try await receipt(receiptID)
            if code != 0 { throw FrameoError.refused(code: code) }
        } onCancel: {
            tunnel.close()
        }
    }

    func close() {
        reader?.cancel()
        tunnel.close()
    }

    private func newID() -> Int64 {
        nextID += 1
        return nextID
    }

    private func transmit(_ message: Bytes) async throws {
        if let failure { throw failure }
        let watchdog = failLater(after: 30)
        defer { watchdog.cancel() }
        try await tunnel.send(message)
    }

    /// Waits for the frame to confirm a photo. It answers only after writing
    /// the file to its storage, which can take a while.
    private func receipt(_ id: Int64) async throws -> Int {
        if let code = receipts.removeValue(forKey: id) { return code }
        if let failure { throw failure }
        let watchdog = failLater(after: 90)
        defer { watchdog.cancel() }
        return try await withCheckedThrowingContinuation { waiting = (id, $0) }
    }

    private func failLater(after seconds: Double) -> Task<Void, Never> {
        Task {
            try? await Task.sleep(for: .seconds(seconds))
            if !Task.isCancelled { fail(FrameoError.connectionLost) }
        }
    }

    private func fail(_ error: Error) {
        if failure == nil { failure = error }
        tunnel.close()
        waiting?.continuation.resume(throwing: error)
        waiting = nil
    }

    private func startReading() {
        reader = Task {
            do {
                while true { try await handle(try await tunnel.receive()) }
            } catch {
                fail(error)
            }
        }
    }

    private func handle(_ message: Bytes) async throws {
        guard let (type, payload) = FrameMessage.decode(message) else { return }
        switch type {
        case FrameMessage.getInfo:
            // The frame asks who is calling. Answering from a separate task
            // keeps receipts flowing while an upload fills the connection.
            Task { try? await tunnel.send(FrameMessage.introduction(name: senderName)) }
        case FrameMessage.receipt:
            let receipt = try ProtoMessage(payload)
            let id = Int64(bitPattern: receipt.number(1))
            let code = Int(truncatingIfNeeded: try receipt.message(2)?.number(1) ?? 0)
            if let waiting, waiting.id == id {
                self.waiting = nil
                waiting.continuation.resume(returning: code)
            } else {
                receipts[id] = code
            }
        default:
            break
        }
    }
}
