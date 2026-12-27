// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers

@testable import MojeRamki

struct PhotoPreparerTests {
    /// Writes a photo whose left half is red and right half blue as stored.
    private func makePhoto(_ type: UTType, width: Int, height: Int, orientation: Int = 1) throws -> Data {
        let context = try #require(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.displayP3)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width / 2, height: height))
        context.setFillColor(red: 0, green: 0, blue: 1, alpha: 1)
        context.fill(CGRect(x: width / 2, y: 0, width: width / 2, height: height))

        let data = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, try #require(context.makeImage()), [
            kCGImagePropertyOrientation: orientation,
            kCGImagePropertyExifDictionary: [
                kCGImagePropertyExifDateTimeOriginal: "2024:07:14 18:30:00",
                kCGImagePropertyExifOffsetTimeOriginal: "+02:00",
            ],
            kCGImagePropertyGPSDictionary: [
                kCGImagePropertyGPSLatitude: 52.23, kCGImagePropertyGPSLatitudeRef: "N",
                kCGImagePropertyGPSLongitude: 21.01, kCGImagePropertyGPSLongitudeRef: "E",
            ],
        ] as CFDictionary)
        try #require(CGImageDestinationFinalize(destination))
        return data as Data
    }

    private func pixel(_ image: CGImage, x: Double, y: Double) throws -> (red: UInt8, blue: UInt8) {
        var bytes = Bytes(repeating: 0, count: 4)
        let context = try #require(CGContext(
            data: &bytes, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        let size = CGSize(width: image.width, height: image.height)
        context.draw(image, in: CGRect(origin: CGPoint(x: -x * size.width, y: -(1 - y) * size.height), size: size))
        return (bytes[0], bytes[2])
    }

    @Test func rotatedHEICBecomesAnUprightJPEGWithoutMetadata() async throws {
        let original = try makePhoto(.heic, width: 4032, height: 3024, orientation: 6)
        let photo = try await PhotoPreparer.prepare(original)

        let source = try #require(CGImageSourceCreateWithURL(photo.file as CFURL, nil))
        #expect(CGImageSourceGetType(source) as String? == UTType.jpeg.identifier)
        let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        #expect(image.width == 1920 && image.height == 2560)

        // Orientation 6 is a quarter turn clockwise: the stored left is the top.
        #expect(try pixel(image, x: 0.5, y: 0.1).red > 200)
        #expect(try pixel(image, x: 0.5, y: 0.9).blue > 200)

        let properties = try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
        #expect(properties[kCGImagePropertyGPSDictionary] == nil)
        #expect(properties[kCGImagePropertyOrientation] as? Int ?? 1 == 1)
        #expect((properties[kCGImagePropertyExifDictionary] as? [CFString: Any])?[kCGImagePropertyExifDateTimeOriginal] == nil)

        #expect(photo.takenAt == ISO8601DateFormatter().date(from: "2024-07-14T18:30:00+02:00"))
    }

    @Test func smallPhotosAreNotEnlarged() async throws {
        let photo = try await PhotoPreparer.prepare(try makePhoto(.png, width: 640, height: 480))
        let source = try #require(CGImageSourceCreateWithURL(photo.file as CFURL, nil))
        let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        #expect(image.width == 640 && image.height == 480)
    }

    @Test func damagedFileIsReported() async throws {
        let damaged = Data("to nie jest zdjęcie".utf8)
        await #expect(throws: FrameoError.photoUnreadable) { try await PhotoPreparer.prepare(damaged) }
    }
}
