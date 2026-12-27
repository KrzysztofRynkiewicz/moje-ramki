// SPDX-License-Identifier: GPL-3.0-only

import PhotosUI
import SwiftUI
import os
import Testing

@testable import MojeRamki

private final class MemoryVault: Vault {
    private let contents: OSAllocatedUnfairLock<VaultContents?>
    private let isBroken: Bool

    init(_ contents: VaultContents? = nil, isBroken: Bool = false) {
        self.contents = OSAllocatedUnfairLock(initialState: contents)
        self.isBroken = isBroken
    }

    func load() throws -> VaultContents? {
        if isBroken { throw FrameoError.storageFailed }
        return contents.withLock { $0 }
    }

    func save(_ new: VaultContents) throws {
        if isBroken { throw FrameoError.storageFailed }
        contents.withLock { $0 = new }
    }
}

/// Stands in for the frames: records what each one received, by the photo's
/// position in the selection, and fails where a test asks it to.
private actor FakeFrames {
    var received: [String: [Int]] = [:]
    var failures: [String: [Int: FrameoError]] = [:]
    var unreachable: Set<String> = []
    var hangs = false

    func setFailures(_ new: [String: [Int: FrameoError]]) { failures = new }
    func setUnreachable(_ new: Set<String>) { unreachable = new }
    func setHangs() { hangs = true }

    func open(_ name: String) throws -> Session {
        if unreachable.contains(name) { throw FrameoError.frameNotFound }
        return Session(frames: self, name: name)
    }

    func accept(_ photo: Int, on name: String) async throws {
        if hangs { try await Task.sleep(for: .seconds(60)) }
        if let error = failures[name]?[photo] { throw error }
        received[name, default: []].append(photo)
    }

    struct Session: PhotoSession {
        let frames: FakeFrames
        let name: String

        func send(jpeg: Data, takenAt: Date, progress: @escaping @Sendable (Double) -> Void) async throws {
            try await frames.accept(Int(String(decoding: jpeg, as: UTF8.self))!, on: name)
            progress(1)
        }

        func close() async {}
    }
}

/// Stands in for iCloud: photos can fail a number of times, hang for good
/// without reacting to cancellation, or creep along.
private actor FakeCloud {
    private var failures: [String: Int]
    private let stuck: Set<String>
    private let slow: Set<String>
    private let isOffline: Bool
    private(set) var running = 0
    private(set) var peak = 0

    init(failures: [String: Int] = ["zepsute": .max], stuck: Set<String> = [], slow: Set<String> = [], isOffline: Bool = false) {
        self.failures = failures
        self.stuck = stuck
        self.slow = slow
        self.isOffline = isOffline
    }

    func recover() { failures = [:] }

    func fetch(_ id: String, progress: @Sendable (Double) -> Void) async throws {
        running += 1
        peak = max(peak, running)
        defer { running -= 1 }
        if isOffline || stuck.contains(id) { await withUnsafeContinuation { (_: UnsafeContinuation<Void, Never>) in } }
        if slow.contains(id) {
            for step in 1...20 {
                try await Task.sleep(for: .milliseconds(50))
                progress(Double(step) / 20)
            }
        }
        await Task.yield()
        if let left = failures[id], left > 0 {
            failures[id] = left - 1
            throw FrameoError.photoUnreadable
        }
    }
}

@MainActor
struct AppModelTests {
    private let fake = FakeFrames()
    private let salon = SavedFrame(key: Data([1]), name: "Salon")
    private let kuchnia = SavedFrame(key: Data([2]), name: "Kuchnia")

    private func makeModel(
        _ vault: MemoryVault, pairedKey: Bytes = [9], cloud: FakeCloud = FakeCloud(), patience: Duration = .seconds(60)
    ) -> AppModel {
        AppModel(
            vault: vault, pairer: { _, _ in pairedKey },
            openSession: { [fake] frame, _ in try await fake.open(frame.name) },
            patience: patience,
            prepare: { item, progress in
                let id = item.itemIdentifier!
                try await cloud.fetch(id, progress: progress)
                let file = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
                try Data(id.utf8).write(to: file)
                let context = CGContext(
                    data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 0,
                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
                return PreparedPhoto(file: file, takenAt: .now, thumbnail: context.makeImage()!)
            })
    }

    private func pick(_ ids: [String], in model: AppModel) async throws {
        model.pickerSelection = ids.map { PhotosPickerItem(itemIdentifier: $0) }
        while model.loader.isLoading { try await Task.sleep(for: .milliseconds(5)) }
    }

    private func readyModel(photos: Int = 3) async throws -> AppModel {
        let model = makeModel(MemoryVault(VaultContents(privateKey: Data(count: 32), frames: [salon, kuchnia])))
        try await pick((1...photos).map(String.init), in: model)
        return model
    }

    @Test func sendsEveryPhotoToEverySelectedFrame() async throws {
        let model = try await readyModel()
        #expect(model.canSend)
        await model.sendPhotos()
        #expect(await fake.received == ["Salon": [1, 2, 3], "Kuchnia": [1, 2, 3]])
        #expect(model.summary?.photoCount == 3)
        #expect(model.summary?.frameNames == ["Salon", "Kuchnia"])
        #expect(model.problems.isEmpty && !model.isSending)
    }

    @Test func skipsFramesThatAreNotSelected() async throws {
        let model = try await readyModel()
        model.toggle(salon)
        await model.sendPhotos()
        #expect(await fake.received == ["Kuchnia": [1, 2, 3]])
        model.toggle(kuchnia)
        #expect(!model.canSend)
    }

    @Test func unreachableFrameDoesNotStopTheOthers() async throws {
        let model = try await readyModel()
        await fake.setUnreachable(["Salon"])
        await model.sendPhotos()
        #expect(await fake.received == ["Kuchnia": [1, 2, 3]])
        #expect(model.problems == [SendingProblem(frame: salon, sent: 0, total: 3, error: .frameNotFound)])
        #expect(model.summary == nil)
    }

    @Test func tryingAgainSendsOnlyWhatIsMissing() async throws {
        let model = try await readyModel()
        await fake.setFailures(["Salon": [2: .connectionLost]])
        await model.sendPhotos()
        #expect(model.problems == [SendingProblem(frame: salon, sent: 1, total: 3, error: .connectionLost)])
        #expect(model.problems.first?.message.hasPrefix("Wysłano 1 z 3 zdjęć.") == true)

        await fake.setFailures([:])
        await model.sendPhotos()
        #expect(await fake.received == ["Salon": [1, 2, 3], "Kuchnia": [1, 2, 3]])
        #expect(model.summary?.photoCount == 3)
    }

    @Test func oneRefusedPhotoDoesNotStopTheRest() async throws {
        let model = try await readyModel()
        await fake.setFailures(["Salon": [2: .refused(code: 3)]])
        await model.sendPhotos()
        #expect(await fake.received["Salon"] == [1, 3])
        #expect(model.problems == [SendingProblem(frame: salon, sent: 2, total: 3, error: .refused(code: 3))])
    }

    @Test func refusingThePhoneEndsTheTransfer() async throws {
        let model = try await readyModel()
        await fake.setFailures(["Salon": [1: .refused(code: 1)]])
        await model.sendPhotos()
        #expect(await fake.received["Salon"] == nil)
        #expect(await fake.received["Kuchnia"] == [1, 2, 3])
    }

    @Test func cancellingReportsEveryUnfinishedFrame() async throws {
        let model = try await readyModel()
        await fake.setHangs()
        let sending = Task { await model.sendPhotos() }
        while model.progress?.position == nil { try await Task.sleep(for: .milliseconds(5)) }
        sending.cancel()
        await sending.value
        #expect(model.problems.map(\.error) == [.cancelled, .cancelled])
        #expect(!model.isSending && model.canSend)
    }

    @Test func unreadablePhotosAreLeftOutAndCounted() async throws {
        let model = try await readyModel()
        try await pick(["1", "zepsute", "2"], in: model)
        #expect(model.photos.count == 2)
        #expect(model.loader.failed.count == 1)
    }

    private func model(_ cloud: FakeCloud, patience: Duration = .seconds(60)) -> AppModel {
        makeModel(MemoryVault(VaultContents(privateKey: Data(count: 32), frames: [salon])), cloud: cloud, patience: patience)
    }

    @Test func hundredsOfPhotosLoadAFewAtATimeAndAreAllSent() async throws {
        let cloud = FakeCloud()
        let model = model(cloud)
        try await pick((1...500).map(String.init), in: model)
        #expect(model.photos.count == 500 && model.loader.fraction == 1)
        #expect(await cloud.peak == 4)
        await model.sendPhotos()
        #expect(await fake.received["Salon"] == Array(1...500))
    }

    @Test func stuckPhotosDoNotHoldUpTheRest() async throws {
        // Enough to take every download slot at once.
        let model = model(FakeCloud(stuck: ["1", "2", "3", "4"]), patience: .milliseconds(300))
        try await pick((1...284).map(String.init), in: model)
        #expect(model.photos.count == 280)
        #expect(model.loader.failed.map(\.itemIdentifier) == ["1", "2", "3", "4"])
        #expect(model.canSend)
    }

    @Test func slowPhotosThatKeepMovingAreNotGivenUpOn() async throws {
        let model = model(FakeCloud(slow: ["1", "2"]), patience: .milliseconds(400))
        try await pick(["1", "2"], in: model)
        #expect(model.photos.count == 2 && model.loader.failed.isEmpty)
    }

    @Test func deadConnectionIsReportedWithoutWaitingForEveryPhoto() async throws {
        let model = model(FakeCloud(isOffline: true), patience: .milliseconds(200))
        let start = ContinuousClock.now
        try await pick((1...284).map(String.init), in: model)
        #expect(model.loader.failed.count == 284 && !model.canSend)
        #expect(ContinuousClock.now - start < .seconds(5))
    }

    @Test func momentaryErrorsAreRetriedAndTheRestOnRequest() async throws {
        let cloud = FakeCloud(failures: ["1": 1, "2": 5])
        let model = model(cloud)
        try await pick(["1", "2", "3"], in: model)
        #expect(model.photos.map(\.id) == ["1", "3"])
        #expect(model.loader.finished == 3 && model.loader.total == 3)

        await cloud.recover()
        model.loader.retry()
        while model.loader.isLoading { try await Task.sleep(for: .milliseconds(5)) }
        #expect(model.photos.map(\.id) == ["1", "2", "3"] && model.loader.failed.isEmpty)
    }

    @Test func sendingCanBeRequestedWhilePhotosLoad() async throws {
        let model = model(FakeCloud(slow: ["2"]))
        model.pickerSelection = ["1", "2", "3"].map { PhotosPickerItem(itemIdentifier: $0) }
        #expect(model.canSend)
        model.send()
        #expect(model.isWaitingForPhotos && !model.canSend)
        while model.summary == nil { try await Task.sleep(for: .milliseconds(5)) }
        #expect(await fake.received["Salon"] == [1, 2, 3])
    }

    @Test func cancellingTheWaitKeepsLoading() async throws {
        let model = model(FakeCloud(slow: ["1"]))
        model.pickerSelection = [PhotosPickerItem(itemIdentifier: "1")]
        model.send()
        model.cancelSending()
        while model.isWaitingForPhotos || model.loader.isLoading { try await Task.sleep(for: .milliseconds(5)) }
        #expect(model.photos.count == 1 && model.canSend && model.summary == nil)
        #expect(await fake.received.isEmpty)
    }

    @Test func photosThatDidNotLoadStayAfterSendingTheRest() async throws {
        let model = model(FakeCloud())
        try await pick(["1", "zepsute", "2"], in: model)
        await model.sendPhotos()
        #expect(model.summary?.photoCount == 2 && model.summary?.failedCount == 1)
        model.startOver()
        #expect(model.photos.isEmpty && model.pickerSelection.map(\.itemIdentifier) == ["zepsute"])
        #expect(model.loader.failed.count == 1 && !model.loader.isLoading)
    }

    @Test func droppedAndSentPhotosAreRemovedFromTheTemporaryFolder() async throws {
        let model = model(FakeCloud())
        try await pick(["1", "2"], in: model)
        let files = model.photos.compactMap(\.prepared?.file.path)
        try await pick(["2"], in: model)
        #expect(files.map(FileManager.default.fileExists) == [false, true])
        await model.sendPhotos()
        model.startOver()
        #expect(files.map(FileManager.default.fileExists) == [false, false])
    }

    @Test func framesSurviveARelaunch() async throws {
        let vault = MemoryVault()
        let model = makeModel(vault)
        try await model.addFrame(code: "4829153607", name: "Salon")
        model.rename(model.frames[0], to: "  Jadalnia ")
        model.toggle(model.frames[0])

        let relaunched = makeModel(vault)
        #expect(relaunched.frames == [SavedFrame(key: Data([9]), name: "Jadalnia", isSelected: false)])
        relaunched.remove(relaunched.frames[0])
        #expect(makeModel(vault).frames.isEmpty)
    }

    @Test func pairingAgainUpdatesTheFrameAndKeepsTheKey() async throws {
        let vault = MemoryVault()
        let model = makeModel(vault)
        try await model.addFrame(code: "4829153607", name: "Salon")
        let key = try vault.load()?.privateKey
        try await model.addFrame(code: "7316402958", name: "Kuchnia")
        #expect(model.frames.map(\.name) == ["Kuchnia"])
        #expect(try vault.load()?.privateKey == key)
    }

    @Test func scannedFramesGetTheNextFreeNameAndKeepAnExistingOne() async throws {
        let vault = MemoryVault(VaultContents(privateKey: Data(count: 32), frames: [SavedFrame(key: Data([1]), name: "Ramka 1")]))
        let model = makeModel(vault)
        try await model.addFrame(code: "4829153607", name: nil)
        #expect(model.frames.map(\.name) == ["Ramka 1", "Ramka 2"])

        model.rename(model.frames[1], to: "Salon")
        try await model.addFrame(code: "7316402958", name: nil)
        #expect(model.frames.map(\.name) == ["Ramka 1", "Salon"])
    }

    @Test func unreadableStorageIsReportedAndNeverOverwritten() async throws {
        let model = makeModel(MemoryVault(isBroken: true))
        #expect(model.storageError == .storageFailed)
        await #expect(throws: FrameoError.storageFailed) { try await model.addFrame(code: "4829153607", name: "Salon") }
    }
}

struct KeychainVaultTests {
    @Test func storesOnThisDeviceOnly() throws {
        let vault = KeychainVault()
        let previous = try vault.load()
        defer {
            vault.erase()
            if let previous { try? vault.save(previous) }
        }
        vault.erase()
        #expect(try vault.load() == nil)

        var contents = VaultContents(privateKey: Data(1...32), frames: [SavedFrame(key: Data([1]), name: "Salon")])
        try vault.save(contents)
        contents.frames[0].name = "Kuchnia"
        try vault.save(contents)
        #expect(try vault.load() == contents)

        var item: CFTypeRef?
        SecItemCopyMatching([
            kSecClass: kSecClassGenericPassword, kSecAttrService: "MojeRamki", kSecReturnAttributes: true,
        ] as CFDictionary, &item)
        let attributes = try #require(item as? [CFString: Any])
        #expect(attributes[kSecAttrAccessible] as? String == kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String)
    }
}

struct PolishTests {
    @Test(arguments: [
        (1, "1 zdjęcie"), (2, "2 zdjęcia"), (4, "4 zdjęcia"), (5, "5 zdjęć"), (12, "12 zdjęć"), (14, "14 zdjęć"),
        (21, "21 zdjęć"), (22, "22 zdjęcia"), (112, "112 zdjęć"), (123, "123 zdjęcia"),
    ])
    func countsPhotos(_ count: Int, _ expected: String) { #expect(Polish.photos(count) == expected) }
}

struct FontTests {
    @Test(arguments: [
        "BricolageGrotesque-ExtraBold", "BricolageGrotesque-Bold", "Figtree-Regular", "Figtree-Medium",
        "Figtree-SemiBold", "Figtree-Bold",
    ])
    @MainActor func bundledFontLoads(_ name: String) { #expect(UIFont(name: name, size: 12)?.fontName == name) }
}
