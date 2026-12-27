// SPDX-License-Identifier: GPL-3.0-only
//
// Moje ramki sends photos from an iPhone to Frameo photo frames over Wi-Fi.
//
// This program is free software: you can redistribute it and/or modify it under
// the terms of the GNU General Public License as published by the Free Software
// Foundation, version 3 of the License. It comes with ABSOLUTELY NO WARRANTY. See the LICENSE file.

import PhotosUI
import SwiftUI
import os

@main
struct MojeRamkiApp: App {
    @State private var model = AppModel(
        vault: Self.vault(),
        pairer: { code, identity in try await Self.pairing().pair(code: code, identity: identity) },
        openSession: { frame, identity in
            let name = await UIDevice.current.name
            return try await FrameSession.open(frameKey: Bytes(frame.key), identity: identity, senderName: name)
        },
        patience: actsLikeSlowCloud ? .seconds(12) : .seconds(90),
        prepare: Self.prepare)

    var body: some Scene {
        WindowGroup {
            MainView(model: model)
                .preferredColorScheme(.light)
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        }
    }

    private static func vault() -> KeychainVault {
        let vault = KeychainVault()
        #if DEBUG
        if ProcessInfo.processInfo.environment["MOJERAMKI_ERASE"] != nil { vault.erase() }
        #endif
        return vault
    }

    /// Lets the UI tests see slow iCloud downloads, the third of which never ends.
    private nonisolated static let actsLikeSlowCloud: Bool = {
        #if DEBUG
        ProcessInfo.processInfo.environment["MOJERAMKI_SLOW_CLOUD"] != nil
        #else
        false
        #endif
    }()
    private nonisolated static let started = OSAllocatedUnfairLock(initialState: 0)

    private nonisolated static func prepare(
        _ item: PhotosPickerItem, progress: @escaping @Sendable (Double) -> Void
    ) async throws -> PreparedPhoto {
        if actsLikeSlowCloud {
            let position = started.withLock { $0 += 1; return $0 }
            if position == 3 { await withUnsafeContinuation { (_: UnsafeContinuation<Void, Never>) in } }
            for step in 1...4 {
                try await Task.sleep(for: .milliseconds(500))
                progress(Double(step) / 5)
            }
        }
        return try await PhotoPreparer.prepare(item, progress: progress)
    }

    /// Debug builds can be pointed at the stand-in server used by the UI tests.
    private nonisolated static func pairing() -> FramePairing {
        #if DEBUG
        if let port = ProcessInfo.processInfo.environment["MOJERAMKI_GRID_PORT"].flatMap(UInt16.init) {
            return FramePairing(servers: [.init(host: "127.0.0.1", port: port)], serverKey: nil)
        }
        #endif
        return FramePairing()
    }
}
