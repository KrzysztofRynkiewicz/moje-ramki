// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// The small part of the protobuf wire format that the two protocols need.
struct ProtoWriter {
    private(set) var bytes = Bytes()

    mutating func varint(_ field: Int, _ value: UInt64) {
        tag(field, 0)
        raw(value)
    }

    /// `sint64`: small negative numbers stay short on the wire.
    mutating func zigzag(_ field: Int, _ value: Int64) {
        varint(field, UInt64(bitPattern: (value << 1) ^ (value >> 63)))
    }

    mutating func fixed32(_ field: Int, _ value: UInt32) {
        tag(field, 5)
        bytes += withUnsafeBytes(of: value.littleEndian) { Bytes($0) }
    }

    mutating func float(_ field: Int, _ value: Float) { fixed32(field, value.bitPattern) }

    mutating func data(_ field: Int, _ value: some Collection<UInt8>) {
        tag(field, 2)
        raw(UInt64(value.count))
        bytes += value
    }

    mutating func string(_ field: Int, _ value: String) { data(field, value.utf8) }

    private mutating func tag(_ field: Int, _ wireType: Int) { raw(UInt64(field << 3 | wireType)) }

    private mutating func raw(_ value: UInt64) {
        var rest = value
        while rest >= 0x80 {
            bytes.append(UInt8(rest & 0x7f) | 0x80)
            rest >>= 7
        }
        bytes.append(UInt8(rest))
    }
}

/// A decoded message. The last value wins when a field repeats, which is what
/// protobuf prescribes for the singular fields read here.
struct ProtoMessage {
    private var numbers: [Int: UInt64] = [:]
    private var blobs: [Int: Bytes] = [:]

    init(_ bytes: some Collection<UInt8>) throws {
        let bytes = Bytes(bytes)
        var position = 0

        func varint() throws -> UInt64 {
            var value: UInt64 = 0
            for shift in stride(from: 0, to: 64, by: 7) {
                guard position < bytes.count else { throw FrameoError.protocolViolation }
                let byte = bytes[position]
                position += 1
                value |= UInt64(byte & 0x7f) << UInt64(shift)
                if byte < 0x80 { return value }
            }
            throw FrameoError.protocolViolation
        }

        func take(_ count: UInt64) throws -> Bytes {
            guard count <= UInt64(bytes.count - position) else { throw FrameoError.protocolViolation }
            defer { position += Int(count) }
            return Bytes(bytes[position..<(position + Int(count))])
        }

        while position < bytes.count {
            let tag = try varint()
            guard let field = Int(exactly: tag >> 3), field > 0 else { throw FrameoError.protocolViolation }
            switch tag & 7 {
            case 0: numbers[field] = try varint()
            case 1: numbers[field] = try take(8).reversed().reduce(0) { $0 << 8 | UInt64($1) }
            case 2: blobs[field] = try take(try varint())
            case 5: numbers[field] = try take(4).reversed().reduce(0) { $0 << 8 | UInt64($1) }
            default: throw FrameoError.protocolViolation
            }
        }
    }

    func number(_ field: Int) -> UInt64 { numbers[field] ?? 0 }
    func data(_ field: Int) -> Bytes? { blobs[field] }
    func string(_ field: Int) -> String? { blobs[field].map { String(decoding: $0, as: UTF8.self) } }
    func message(_ field: Int) throws -> ProtoMessage? { try blobs[field].map { try ProtoMessage($0) } }
}
