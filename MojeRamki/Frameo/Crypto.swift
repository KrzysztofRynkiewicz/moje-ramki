// SPDX-License-Identifier: GPL-3.0-only

import CryptoKit
import Foundation

typealias Bytes = [UInt8]

/// Curve25519, XSalsa20 and Poly1305 in the combinations SecureDeviceGrid uses.
enum NaCl {
    static let keySize = 32
    static let nonceSize = 24
    static let overhead = 16

    static func random(_ count: Int) -> Bytes {
        var bytes = Bytes(repeating: 0, count: count)
        arc4random_buf(&bytes, count)
        return bytes
    }

    static func publicKey(for privateKey: Bytes) -> Bytes {
        precondition(privateKey.count == keySize)
        var key = Bytes(repeating: 0, count: keySize)
        _ = nacl_scalarmult_base(&key, privateKey)
        return key
    }

    /// X25519 that refuses the all-zero result of a low-order point.
    static func scalarMult(_ scalar: Bytes, _ point: Bytes) throws -> Bytes {
        precondition(scalar.count == keySize && point.count == keySize)
        var product = Bytes(repeating: 0, count: keySize)
        _ = nacl_scalarmult(&product, scalar, point)
        guard product.contains(where: { $0 != 0 }) else { throw FrameoError.protocolViolation }
        return product
    }

    static func sharedKey(publicKey: Bytes, privateKey: Bytes) -> Bytes {
        precondition(publicKey.count == keySize && privateKey.count == keySize)
        var key = Bytes(repeating: 0, count: keySize)
        _ = nacl_box_beforenm(&key, publicKey, privateKey)
        return key
    }

    static func seal(_ plain: Bytes, nonce: Bytes, key: Bytes) -> Bytes {
        precondition(nonce.count == nonceSize && key.count == keySize)
        let padded = Bytes(repeating: 0, count: 32) + plain
        var sealed = Bytes(repeating: 0, count: padded.count)
        _ = nacl_box_afternm(&sealed, padded, UInt64(padded.count), nonce, key)
        return Bytes(sealed[16...])
    }

    static func open(_ sealed: Bytes, nonce: Bytes, key: Bytes) throws -> Bytes {
        precondition(nonce.count == nonceSize && key.count == keySize)
        guard sealed.count >= overhead else { throw FrameoError.protocolViolation }
        let padded = Bytes(repeating: 0, count: 16) + sealed
        var plain = Bytes(repeating: 0, count: padded.count)
        guard nacl_box_open_afternm(&plain, padded, UInt64(padded.count), nonce, key) == 0 else {
            throw FrameoError.protocolViolation
        }
        return Bytes(plain[32...])
    }

    static func xorStream(_ input: Bytes, nonce: Bytes, key: Bytes) -> Bytes {
        precondition(nonce.count == nonceSize && key.count == keySize)
        var output = Bytes(repeating: 0, count: input.count)
        _ = nacl_stream_xor(&output, input, UInt64(input.count), nonce, key)
        return output
    }

    static func sha512(_ bytes: Bytes) -> Bytes { Bytes(SHA512.hash(data: bytes)) }
}

/// This iPhone's long-term key pair. A frame is paired to the public half, and
/// every later connection proves possession of the private one.
struct Identity: Sendable, Equatable {
    let privateKey: Bytes
    let publicKey: Bytes

    init(privateKey: Bytes = NaCl.random(NaCl.keySize)) {
        self.privateKey = privateKey
        publicKey = NaCl.publicKey(for: privateKey)
    }
}

extension Array where Element == UInt8 {
    var hex: String { map { String(format: "%02x", $0) }.joined() }

    init?(hex: String) {
        guard hex.count.isMultiple(of: 2) else { return nil }
        var bytes = Bytes()
        var index = hex.startIndex
        while index < hex.endIndex {
            let next = hex.index(index, offsetBy: 2)
            guard let byte = UInt8(hex[index..<next], radix: 16) else { return nil }
            bytes.append(byte)
            index = next
        }
        self = bytes
    }

    init<T: FixedWidthInteger>(bigEndian value: T) {
        self = Swift.withUnsafeBytes(of: value.bigEndian) { Bytes($0) }
    }

    /// Reads a big-endian integer; the caller has already checked the length.
    func bigEndian<T: FixedWidthInteger>(at offset: Int, as type: T.Type) -> T {
        self[offset..<(offset + MemoryLayout<T>.size)].reduce(0) { ($0 << 8) | T($1) }
    }
}
