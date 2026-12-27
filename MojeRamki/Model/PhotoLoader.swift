// SPDX-License-Identifier: GPL-3.0-only

import Observation
import PhotosUI
import SwiftUI

/// A photo the user picked. It has no `prepared` version until the original has
/// been fetched, possibly from iCloud, and converted.
struct PickedPhoto: Identifiable {
    let item: PhotosPickerItem
    var prepared: PreparedPhoto?

    var id: String { item.photoID }
}

extension PhotosPickerItem {
    /// Two items for the same photo are not equal, so they cannot tell whether
    /// a photo is already loaded when the selection changes.
    fileprivate var photoID: String { itemIdentifier ?? "\(hashValue)" }
}

/// Fetches and converts the picked photos, a few at a time. A photo that fails
/// or gets stuck is set aside so the others can carry on.
@MainActor @Observable
final class PhotoLoader {
    typealias Preparer = @Sendable (PhotosPickerItem, _ progress: @escaping @Sendable (Double) -> Void) async throws -> PreparedPhoto

    /// Enough to keep a slow iCloud download from holding up the rest, while
    /// each still gets a fair share of the connection.
    private static let maxDownloads = 4

    /// The selection in the user's order, without the photos in `failed`.
    private(set) var photos: [PickedPhoto] = []
    private(set) var failed: [PhotosPickerItem] = []

    private struct Download {
        let token = UUID()
        var task: Task<Void, Never>?
        var lastMovement: ContinuousClock.Instant
    }

    @ObservationIgnored private let prepare: Preparer
    @ObservationIgnored private let patience: Duration
    @ObservationIgnored private var selection: [PhotosPickerItem] = []
    @ObservationIgnored private var queue: [PhotosPickerItem] = []
    @ObservationIgnored private var downloads: [String: Download] = [:]
    @ObservationIgnored private var secondTries: Set<String> = []
    @ObservationIgnored private var stuckInARow = 0
    @ObservationIgnored private var watchdog: Task<Void, Never>?
    /// How far the running downloads are, so the bar moves on slow ones too.
    private var fractions: [String: Double] = [:]

    /// `patience` is how long a photo may go without any sign of progress.
    init(patience: Duration, prepare: @escaping Preparer) {
        self.patience = patience
        self.prepare = prepare
    }

    var isLoading: Bool { photos.contains { $0.prepared == nil } }
    var total: Int { photos.count + failed.count }
    var finished: Int { photos.count { $0.prepared != nil } + failed.count }
    var fraction: Double {
        total == 0 ? 0 : (Double(finished) + fractions.values.reduce(0, +)) / Double(total)
    }

    /// Keeps what is already loaded or loading. Photos that failed before stay
    /// failed until `retry`.
    func select(_ items: [PhotosPickerItem]) {
        let selected = Set(items.map(\.photoID))
        for photo in photos where !selected.contains(photo.id) { photo.prepared?.discard() }
        for id in downloads.keys where !selected.contains(id) { stopDownload(of: id) }

        let known = Dictionary(photos.map { ($0.id, $0) }) { first, _ in first }
        selection = items
        failed.removeAll { !selected.contains($0.photoID) }
        let failed = Set(failed.map(\.photoID))
        photos = items.filter { !failed.contains($0.photoID) }.map { known[$0.photoID] ?? PickedPhoto(item: $0) }
        loadMissing()
    }

    func retry() {
        let known = Dictionary(photos.map { ($0.id, $0) }) { first, _ in first }
        failed = []
        photos = selection.map { known[$0.photoID] ?? PickedPhoto(item: $0) }
        loadMissing()
    }

    private func loadMissing() {
        queue = photos.filter { $0.prepared == nil && downloads[$0.id] == nil }.map(\.item)
        secondTries = []
        stuckInARow = 0
        startDownloads()
        if isLoading, watchdog == nil { watchdog = Task { await watch() } }
    }

    private func startDownloads() {
        while downloads.count < Self.maxDownloads, !queue.isEmpty {
            let item = queue.removeFirst()
            var download = Download(lastMovement: .now)
            let token = download.token
            download.task = Task { [prepare] in
                let prepared = try? await prepare(item) { fraction in
                    Task { @MainActor in self.moved(item.photoID, token, to: fraction) }
                }
                self.ended(item, token, with: prepared)
            }
            downloads[item.photoID] = download
        }
    }

    private func moved(_ id: String, _ token: UUID, to fraction: Double) {
        guard downloads[id]?.token == token else { return }
        downloads[id]?.lastMovement = .now
        stuckInARow = 0
        if fraction - fractions[id, default: 0] >= 0.05 { fractions[id] = min(fraction, 1) }
    }

    private func ended(_ item: PhotosPickerItem, _ token: UUID, with prepared: PreparedPhoto?) {
        // A download that was given up on may still end, long after.
        let id = item.photoID
        guard downloads[id]?.token == token else {
            prepared?.discard()
            return
        }
        stopDownload(of: id)
        if let prepared {
            stuckInARow = 0
            if let index = photos.firstIndex(where: { $0.id == id }) { photos[index].prepared = prepared }
        } else if secondTries.insert(id).inserted {
            // iCloud errors are often momentary, so it goes to the back of the line.
            queue.append(item)
        } else {
            giveUp(on: [id])
        }
        startDownloads()
    }

    private func stopDownload(of id: String) {
        downloads.removeValue(forKey: id)?.task?.cancel()
        fractions[id] = nil
    }

    private func giveUp(on ids: Set<String>) {
        for id in ids { stopDownload(of: id) }
        queue.removeAll { ids.contains($0.photoID) }
        photos.removeAll { ids.contains($0.id) }
        failed += selection.filter { ids.contains($0.photoID) }
    }

    private func watch() async {
        let tick = min(patience / 10, .seconds(1))
        var last = ContinuousClock.now
        while isLoading {
            try? await Task.sleep(for: tick)
            let now = ContinuousClock.now
            // iOS pauses the app in the background. That time says nothing
            // about the downloads.
            let paused = now - last - tick
            last = now
            if paused > .seconds(5) {
                for id in downloads.keys { downloads[id]?.lastMovement += paused }
            }

            let stuck = downloads.filter { now - $0.value.lastMovement > patience }.keys
            guard !stuck.isEmpty else { continue }
            stuckInARow += stuck.count
            // One batch can be bad luck. After a second one, the connection is
            // gone and waiting for each remaining photo in turn is pointless.
            let isHopeless = stuckInARow >= Self.maxDownloads * 2
            giveUp(on: isHopeless ? Set(photos.filter { $0.prepared == nil }.map(\.id)) : Set(stuck))
            startDownloads()
        }
        watchdog = nil
    }
}
