// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import Security

struct SavedFrame: Codable, Identifiable, Equatable, Sendable {
    /// The frame's public key, which is both its address and its identity.
    let key: Data
    var name: String
    var isSelected = true

    var id: Data { key }
}

/// Everything the app remembers: this phone's private key and the frames that
/// know it. They live in one Keychain item so they can never get out of step.
struct VaultContents: Codable, Equatable, Sendable {
    var privateKey: Data
    var frames: [SavedFrame] = []
}

protocol Vault: Sendable {
    /// Returns nil when nothing has been saved yet. A vault that exists but
    /// cannot be read throws instead, so it is never mistaken for an empty one
    /// and overwritten.
    func load() throws -> VaultContents?
    func save(_ contents: VaultContents) throws
}

/// Keeps the vault in the Keychain, on this device only: it is left out of
/// iCloud Keychain and cannot be restored to another phone.
struct KeychainVault: Vault {
    private static var query: [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: "MojeRamki", kSecAttrAccount: "vault"]
    }

    func load() throws -> VaultContents? {
        var query = Self.query
        query[kSecReturnData] = true
        var item: CFTypeRef?
        switch SecItemCopyMatching(query as CFDictionary, &item) {
        case errSecSuccess:
            guard let data = item as? Data,
                  let contents = try? JSONDecoder().decode(VaultContents.self, from: data)
            else { throw FrameoError.storageFailed }
            return contents
        case errSecItemNotFound:
            return nil
        default:
            throw FrameoError.storageFailed
        }
    }

    func save(_ contents: VaultContents) throws {
        let attributes: [CFString: Any] = [
            kSecValueData: try JSONEncoder().encode(contents),
            kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        var status = SecItemUpdate(Self.query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(Self.query.merging(attributes) { $1 } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw FrameoError.storageFailed }
    }

    #if DEBUG
    func erase() { SecItemDelete(Self.query as CFDictionary) }
    #endif
}
