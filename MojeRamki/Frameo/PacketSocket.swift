// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import Network
import os

/// A TCP connection carrying packets, each prefixed by its 16-bit length.
/// Cancelling a task that is waiting on the socket closes it.
final class PacketSocket: Sendable {
    private let connection: NWConnection
    private let isLocal: Bool

    /// A local socket never uses mobile data, and it waits out the moments when
    /// Wi-Fi is still waking up. An internet socket reports those as failures,
    /// so an offline phone gets an answer straight away.
    init(to endpoint: NWEndpoint, isLocal: Bool) {
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        tcp.enableKeepalive = true
        tcp.keepaliveIdle = 10
        tcp.keepaliveInterval = 5
        tcp.keepaliveCount = 3
        let parameters = NWParameters(tls: nil, tcp: tcp)
        if isLocal { parameters.prohibitedInterfaceTypes = [.cellular] }
        connection = NWConnection(to: endpoint, using: parameters)
        self.isLocal = isLocal
    }

    func connect() async throws {
        let isLocal = isLocal
        try await cancellable { (continuation: CheckedContinuation<Void, Error>) in
            let pending = OSAllocatedUnfairLock<CheckedContinuation<Void, Error>?>(initialState: continuation)
            let finish: @Sendable (Result<Void, Error>) -> Void = { result in
                pending.withLock { waiting in
                    defer { waiting = nil }
                    return waiting
                }?.resume(with: result)
            }
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready: finish(.success(()))
                case .waiting where isLocal: break
                case .waiting, .failed, .cancelled: finish(.failure(FrameoError.connectionLost))
                default: break
                }
            }
            connection.start(queue: .global(qos: .userInitiated))
        }
    }

    /// Runs on the caller's actor and queues the packet before suspending, so
    /// packets leave in the order an actor sends them.
    func send(_ body: Bytes, isolation: isolated (any Actor)? = #isolation) async throws {
        guard let length = UInt16(exactly: body.count) else { throw FrameoError.protocolViolation }
        let packet = Data(Bytes(bigEndian: length) + body)
        try await cancellable { continuation in
            connection.send(content: packet, completion: .contentProcessed { error in
                continuation.resume(with: error == nil ? .success(()) : .failure(FrameoError.connectionLost))
            })
        }
    }

    func receive() async throws -> Bytes {
        let length = try await read(2).bigEndian(at: 0, as: UInt16.self)
        guard length > 0 else { throw FrameoError.protocolViolation }
        return try await read(Int(length))
    }

    func close() { connection.cancel() }

    private func read(_ count: Int) async throws -> Bytes {
        try await cancellable { continuation in
            connection.receive(minimumIncompleteLength: count, maximumLength: count) { data, _, _, _ in
                if let data, data.count == count {
                    continuation.resume(returning: Bytes(data))
                } else {
                    continuation.resume(throwing: FrameoError.connectionLost)
                }
            }
        }
    }

    private func cancellable<T: Sendable>(
        isolation: isolated (any Actor)? = #isolation,
        _ body: (CheckedContinuation<T, Error>) -> Void
    ) async throws -> T {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation(body)
        } onCancel: {
            connection.cancel()
        }
    }
}

/// Runs `operation`, cancelling it and throwing `error` once time is up.
func withTimeout<T: Sendable>(
    seconds: Double, throwing error: FrameoError, _ operation: @escaping @Sendable () async throws -> T
) async throws -> T {
    try await withThrowingTaskGroup(of: T.self) { group in
        group.addTask(operation: operation)
        group.addTask {
            try await Task.sleep(for: .seconds(seconds))
            throw error
        }
        defer { group.cancelAll() }
        guard let first = try await group.next() else { throw error }
        return first
    }
}
