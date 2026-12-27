// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import Network
import os
import UIKit

/// Finds a paired frame on the local network.
///
/// Frames advertise themselves over Bonjour. Browsing for a declared service
/// type goes through the system's own Bonjour service, so it needs the user's
/// consent to use the local network but not Apple's multicast entitlement.
enum FrameFinder {
    static let serviceType = "_frameo._tcp"

    /// A frame's name on the network is its public key in hex, cut to the 63
    /// characters a DNS label can hold.
    static func isFrame(_ key: Bytes, advertisedAs name: String) -> Bool {
        let full = key.hex
        let name = name.lowercased()
        return name == full || name == full.prefix(63)
    }

    private struct State {
        var endpoint: NWEndpoint?
        var isDenied = false
    }

    static func find(_ key: Bytes) async throws -> NWEndpoint {
        let state = OSAllocatedUnfairLock(initialState: State())
        let browser = NWBrowser(for: .bonjour(type: serviceType, domain: nil), using: NWParameters())
        browser.browseResultsChangedHandler = { results, _ in
            let match = results.first { result in
                guard case .service(let name, _, _, _) = result.endpoint else { return false }
                return isFrame(key, advertisedAs: name)
            }
            state.withLock { $0.endpoint = match?.endpoint }
        }
        browser.stateUpdateHandler = { update in
            var denied = false
            if case .waiting(.dns(let code)) = update { denied = code == DNSServiceErrorType(kDNSServiceErr_PolicyDenied) }
            state.withLock { [denied] in $0.isDenied = denied }
        }
        browser.start(queue: .global(qos: .userInitiated))
        defer { browser.cancel() }

        // The first search brings up the system's question about the local
        // network. While it is on screen the app is inactive, and the time the
        // user takes to answer must not count against the frame.
        let clock = ContinuousClock()
        var deadline = clock.now + .seconds(10)
        var deniedDeadline = clock.now + .seconds(3)
        while true {
            let current = state.withLock { $0 }
            if let endpoint = current.endpoint { return endpoint }

            let now = clock.now
            let isActive = await MainActor.run { UIApplication.shared.applicationState == .active }
            if !isActive { deadline = now + .seconds(10) }
            if !isActive || !current.isDenied { deniedDeadline = now + .seconds(3) }
            if now >= deniedDeadline { throw FrameoError.localNetworkDenied }
            if now >= deadline { throw FrameoError.frameNotFound }
            try await Task.sleep(for: .milliseconds(100))
        }
    }
}
