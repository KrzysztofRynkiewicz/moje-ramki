// SPDX-License-Identifier: GPL-3.0-only

import CoreTransferable
import Foundation
import ImageIO
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers
import os

/// A photo converted for the frame and waiting to be sent.
struct PreparedPhoto: Sendable {
    let file: URL
    let takenAt: Date
    let thumbnail: CGImage

    func discard() { try? FileManager.default.removeItem(at: file) }
}

enum PhotoPreparer {
    /// Twice the resolution of a 10-inch frame, so photos stay sharp on larger
    /// ones too, while a file still travels in a second or two.
    static let longestSide = 2560
    private static let thumbnailSide = 480

    static let folder = FileManager.default.temporaryDirectory.appending(path: "Zdjecia", directoryHint: .isDirectory)

    static func prepare(
        _ item: PhotosPickerItem, progress: @escaping @Sendable (Double) -> Void
    ) async throws -> PreparedPhoto {
        try await prepare(try await fetch(item, progress: progress))
    }

    static func prepare(_ original: Data) async throws -> PreparedPhoto { try await Converter.shared.convert(original) }

    /// Downloads wait on the network, but converting needs a lot of memory, so
    /// it handles one photo at a time.
    private actor Converter {
        static let shared = Converter()

        func convert(_ original: Data) throws -> PreparedPhoto {
            try autoreleasepool { try PhotoPreparer.convert(original) }
        }
    }

    private static func fetch(_ item: PhotosPickerItem, progress: @escaping @Sendable (Double) -> Void) async throws -> Data {
        let request = OSAllocatedUnfairLock<(Progress, NSKeyValueObservation)?>(uncheckedState: nil)
        defer { request.withLockUnchecked { $0?.1.invalidate() } }
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let loading = item.loadTransferable(type: OriginalPhoto.self) { result in
                    continuation.resume(with: result.flatMap { photo in
                        photo.map { .success($0.data) } ?? .failure(FrameoError.photoUnreadable)
                    })
                }
                let observation = loading.observe(\.fractionCompleted) { loading, _ in progress(loading.fractionCompleted) }
                request.withLockUnchecked { $0 = (loading, observation) }
                if Task.isCancelled { loading.cancel() }
            }
        } onCancel: {
            request.withLockUnchecked { $0?.0 }?.cancel()
        }
    }

    /// Converts any photo iOS can open, HEIC included, to an upright sRGB JPEG.
    /// Frames ignore colour profiles, and none of the original metadata, such
    /// as where the photo was taken, is carried over.
    private static func convert(_ original: Data) throws -> PreparedPhoto {
        guard let source = CGImageSourceCreateWithData(original as CFData, nil),
              let image = render(source, longestSide: longestSide)
        else { throw FrameoError.photoUnreadable }

        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appending(path: "\(UUID().uuidString).jpg")
        do {
            guard let destination = CGImageDestinationCreateWithURL(file as CFURL, UTType.jpeg.identifier as CFString, 1, nil)
            else { throw FrameoError.photoUnreadable }
            CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
            guard CGImageDestinationFinalize(destination), let thumbnail = thumbnail(of: image)
            else { throw FrameoError.photoUnreadable }
            return PreparedPhoto(file: file, takenAt: captureDate(of: source) ?? .now, thumbnail: thumbnail)
        } catch {
            try? FileManager.default.removeItem(at: file)
            throw error
        }
    }

    /// The thumbnail stays compressed until it is drawn. Hundreds of decoded
    /// ones would take hundreds of megabytes.
    private static func thumbnail(of image: CGImage) -> CGImage? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, [
            kCGImageDestinationImageMaxPixelSize: thumbnailSide, kCGImageDestinationLossyCompressionQuality: 0.8,
        ] as CFDictionary)
        guard CGImageDestinationFinalize(destination), let source = CGImageSourceCreateWithData(data, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCache: false] as CFDictionary)
    }

    static func removeAll() { try? FileManager.default.removeItem(at: folder) }

    private static func render(_ source: CGImageSource, longestSide: Int) -> CGImage? {
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: longestSide,
        ] as CFDictionary
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, CGImageSourceGetPrimaryImageIndex(source), options),
              let context = CGContext(
                data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { return nil }
        let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(bounds)
        context.draw(image, in: bounds)
        return context.makeImage()
    }

    private static func captureDate(of source: CGImageSource) -> Date? {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any],
              let taken = exif[kCGImagePropertyExifDateTimeOriginal] as? String
        else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        if let offset = exif[kCGImagePropertyExifOffsetTimeOriginal] as? String {
            formatter.dateFormat = "yyyy:MM:dd HH:mm:ssZZZZZ"
            if let date = formatter.date(from: taken + offset) { return date }
        }
        formatter.dateFormat = "yyyy:MM:dd HH:mm:ss"
        return formatter.date(from: taken)
    }
}

/// The original as bytes. Asking the picker for a file instead takes half a
/// second longer per photo, one after another, which adds up to minutes.
private struct OriginalPhoto: Transferable {
    let data: Data

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(importedContentType: .image) { OriginalPhoto(data: $0) }
    }
}
