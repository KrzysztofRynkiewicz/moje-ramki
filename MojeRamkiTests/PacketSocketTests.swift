// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import Network
import Testing

@testable import MojeRamki

/// A connection that goes nowhere must end in an error and never in a hang.
@Suite(.timeLimit(.minutes(1)))
struct PacketSocketTests {
    private func startServer(_ onConnection: @escaping @Sendable (NWConnection) -> Void) async throws -> NWEndpoint {
        let listener = try NWListener(using: .tcp, on: .any)
        listener.newConnectionHandler = { connection in
            connection.start(queue: .global())
            onConnection(connection)
        }
        listener.start(queue: .global())
        while listener.port?.rawValue ?? 0 == 0 { try await Task.sleep(for: .milliseconds(5)) }
        return .hostPort(host: "127.0.0.1", port: listener.port!)
    }

    @Test(arguments: [true, false])
    func unansweredConnectionTimesOut(isLocal: Bool) async {
        // 192.0.2.0/24 is reserved for documentation, so nothing answers.
        let socket = PacketSocket(to: .hostPort(host: "192.0.2.1", port: 9), isLocal: isLocal)
        await #expect(throws: FrameoError.self) {
            try await withTimeout(seconds: 1, throwing: .frameNotFound) { try await socket.connect() }
        }
    }

    @Test func silentPeerTimesOut() async throws {
        let socket = PacketSocket(to: try await startServer { _ in }, isLocal: true)
        try await socket.connect()
        await #expect(throws: FrameoError.frameNotFound) {
            try await withTimeout(seconds: 0.5, throwing: .frameNotFound) { try await socket.receive() }
        }
    }

    @Test func hangingUpEndsTheWait() async throws {
        let endpoint = try await startServer { connection in
            connection.send(content: Data([0, 5, 1, 2]), isComplete: true, completion: .contentProcessed { _ in connection.cancel() })
        }
        let socket = PacketSocket(to: endpoint, isLocal: true)
        try await socket.connect()
        await #expect(throws: FrameoError.connectionLost) { try await socket.receive() }
    }

    @Test func cancelledTaskDoesNotConnect() async {
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            try await PacketSocket(to: .hostPort(host: "192.0.2.1", port: 9), isLocal: true).connect()
        }
        await #expect(throws: (any Error).self) { try await task.value }
    }
}
