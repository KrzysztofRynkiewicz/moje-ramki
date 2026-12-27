// SPDX-License-Identifier: GPL-3.0-only

import Observation
import PhotosUI
import SwiftUI

struct SendingProgress {
    var frameName: String
    /// The photo being sent and how many this frame is getting, once connected.
    var position: (photo: Int, count: Int)?
    var fraction: Double
}

/// What went wrong with one frame, and how far it got.
struct SendingProblem: Identifiable, Equatable {
    let frame: SavedFrame
    let sent: Int
    let total: Int
    let error: FrameoError

    var id: Data { frame.id }

    var message: String {
        sent == 0 ? error.message : "Wysłano \(sent) z \(Polish.ofPhotos(total)). \(error.message)"
    }
}

struct SentSummary {
    let photoCount: Int
    /// Photos left out because they could not be loaded.
    let failedCount: Int
    let frameNames: [String]
    let thumbnails: [CGImage]
}

@MainActor @Observable
final class AppModel {
    typealias SessionOpener = @Sendable (SavedFrame, Identity) async throws -> any PhotoSession
    typealias Pairer = @Sendable (_ code: String, Identity) async throws -> Bytes

    private(set) var frames: [SavedFrame] = []
    let loader: PhotoLoader
    /// The user already tapped send, but some photos are still loading.
    private(set) var isWaitingForPhotos = false
    private(set) var progress: SendingProgress?
    private(set) var problems: [SendingProblem] = []
    var storageError: FrameoError?
    var summary: SentSummary?

    var pickerSelection: [PhotosPickerItem] = [] {
        didSet { if pickerSelection != oldValue { selectionChanged() } }
    }

    @ObservationIgnored private let vault: any Vault
    @ObservationIgnored private let pairer: Pairer
    @ObservationIgnored private let openSession: SessionOpener
    @ObservationIgnored private var sending: Task<Void, Never>?
    /// Photos each frame has confirmed, so trying again never sends one twice.
    @ObservationIgnored private var delivered: [SavedFrame.ID: Set<PickedPhoto.ID>] = [:]

    init(
        vault: any Vault, pairer: @escaping Pairer, openSession: @escaping SessionOpener,
        patience: Duration, prepare: @escaping PhotoLoader.Preparer
    ) {
        self.vault = vault
        self.pairer = pairer
        self.openSession = openSession
        loader = PhotoLoader(patience: patience, prepare: prepare)
        PhotoPreparer.removeAll()
        do {
            frames = try vault.load()?.frames ?? []
        } catch {
            storageError = .storageFailed
        }
    }

    var photos: [PickedPhoto] { loader.photos }
    var isSending: Bool { progress != nil || isWaitingForPhotos }
    /// Sending may be requested while photos still load. It starts once they have.
    var canSend: Bool { !isSending && !photos.isEmpty && frames.contains(where: \.isSelected) }

    // MARK: Frames

    /// Without a name, a new frame gets the next free "Ramka 1", "Ramka 2" and
    /// so on, and one that was added before keeps the name it has.
    func addFrame(code: String, name: String?) async throws {
        var contents = try vault.load() ?? VaultContents(privateKey: Data(NaCl.random(NaCl.keySize)))
        // Saved before pairing: once the frame accepts this key, losing it
        // would leave the frame paired to nobody.
        try vault.save(contents)

        let key = Data(try await pairer(code, Identity(privateKey: Bytes(contents.privateKey))))
        contents.frames = frames
        if let index = contents.frames.firstIndex(where: { $0.key == key }) {
            if let name { contents.frames[index].name = name }
            contents.frames[index].isSelected = true
        } else {
            contents.frames.append(SavedFrame(key: key, name: name ?? freeName))
        }
        try vault.save(contents)
        frames = contents.frames
    }

    private var freeName: String {
        let taken = Set(frames.map(\.name))
        return (1...).lazy.map { "Ramka \($0)" }.first { !taken.contains($0) }!
    }

    func toggle(_ frame: SavedFrame) { update { $0[$1].isSelected.toggle() } at: { $0.id == frame.id } }

    func rename(_ frame: SavedFrame, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        update { $0[$1].name = name } at: { $0.id == frame.id }
    }

    func remove(_ frame: SavedFrame) { update { $0.remove(at: $1) } at: { $0.id == frame.id } }

    private func update(_ change: (inout [SavedFrame], Int) -> Void, at match: (SavedFrame) -> Bool) {
        do {
            guard var contents = try vault.load(), let index = contents.frames.firstIndex(where: match) else { return }
            change(&contents.frames, index)
            try vault.save(contents)
            frames = contents.frames
            problems = []
        } catch {
            storageError = .storageFailed
        }
    }

    // MARK: Photos

    private func selectionChanged() {
        problems = []
        loader.select(pickerSelection)
    }

    // MARK: Sending

    func send() {
        guard canSend else { return }
        isWaitingForPhotos = true
        sending = Task {
            await waitForPhotos()
            guard !Task.isCancelled, !photos.isEmpty else { return }
            // Leaving the app for a moment should not cut a transfer short.
            let background = UIApplication.shared.beginBackgroundTask { self.cancelSending() }
            await sendPhotos()
            UIApplication.shared.endBackgroundTask(background)
        }
    }

    private func waitForPhotos() async {
        problems = []
        defer { isWaitingForPhotos = false }
        while loader.isLoading, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(100)) }
    }

    func cancelSending() { sending?.cancel() }

    func sendPhotos() async {
        problems = []
        let targets = frames.filter(\.isSelected)
        let work = targets.map { frame in
            (frame, photos.filter { !delivered[frame.id, default: []].contains($0.id) })
        }
        let total = work.reduce(0) { $0 + $1.1.count }
        var finished = 0
        var found: [SendingProblem] = []

        for (frame, pending) in work where !pending.isEmpty {
            let error = Task.isCancelled ? .cancelled : await send(pending, to: frame, finished: finished, total: total)
            finished += pending.count
            if let error {
                let sent = photos.count { delivered[frame.id, default: []].contains($0.id) }
                found.append(SendingProblem(frame: frame, sent: sent, total: photos.count, error: error))
            }
        }

        progress = nil
        problems = found
        if found.isEmpty {
            summary = SentSummary(
                photoCount: photos.count, failedCount: loader.failed.count, frameNames: targets.map(\.name),
                thumbnails: photos.prefix(3).compactMap { $0.prepared?.thumbnail })
        }
    }

    /// Returns what stopped the frame from getting every photo, if anything did.
    private func send(_ pending: [PickedPhoto], to frame: SavedFrame, finished: Int, total: Int) async -> FrameoError? {
        progress = SendingProgress(frameName: frame.name, fraction: Double(finished) / Double(total))
        do {
            guard let contents = try vault.load() else { throw FrameoError.storageFailed }
            let session = try await openSession(frame, Identity(privateKey: Bytes(contents.privateKey)))
            var problem: FrameoError?
            for (index, photo) in pending.enumerated() {
                do {
                    try await send(photo, over: session, position: (index + 1, pending.count), finished: finished + index, total: total)
                    delivered[frame.id, default: []].insert(photo.id)
                } catch {
                    problem = Task.isCancelled ? .cancelled : error as? FrameoError ?? .connectionLost
                    if problem!.endsTransfer { break }
                }
            }
            await session.close()
            return problem
        } catch {
            return Task.isCancelled ? .cancelled : error as? FrameoError ?? .connectionLost
        }
    }

    private func send(
        _ photo: PickedPhoto, over session: any PhotoSession, position: (Int, Int), finished: Int, total: Int
    ) async throws {
        try Task.checkCancellation()
        guard let prepared = photo.prepared, let jpeg = try? Data(contentsOf: prepared.file, options: .mappedIfSafe) else {
            throw FrameoError.photoUnreadable
        }
        progress?.position = position
        try await session.send(jpeg: jpeg, takenAt: prepared.takenAt) { sent in
            Task { @MainActor in
                guard let progress = self.progress, progress.position?.photo == position.0 else { return }
                self.progress?.fraction = max(progress.fraction, (Double(finished) + sent) / Double(total))
            }
        }
    }

    /// Clears what was sent. Photos that failed to load stay, to be tried again.
    func startOver() {
        summary = nil
        pickerSelection = loader.failed
        delivered = [:]
    }
}
