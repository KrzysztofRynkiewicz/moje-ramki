// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// The code a frame shows under "Add friend", as digits and as a QR code.
enum FriendCode {
    /// Current frames show ten digits. The protocol itself takes seven or more,
    /// so a shorter code from other software is not turned away.
    static let length = 10
    static let shortest = 7

    /// Reads the link in the frame's QR code,
    /// `https://app.frameo.net/pair#code=4829153607`. Returns nil for any other
    /// QR code.
    static func read(fromQR text: String) -> String? {
        guard let link = URLComponents(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
              link.scheme?.lowercased() == "https", link.host?.lowercased() == "app.frameo.net",
              link.user == nil, link.port == nil, link.path == "/pair", let fragment = link.percentEncodedFragment
        else { return nil }

        let codes = fragment.split(separator: "&").filter { $0.hasPrefix("code=") }.map { $0.dropFirst("code=".count) }
        guard codes.count == 1, let code = codes.first, (shortest...length).contains(code.count),
              code.allSatisfy({ ("0"..."9").contains($0) })
        else { return nil }
        return String(code)
    }
}
