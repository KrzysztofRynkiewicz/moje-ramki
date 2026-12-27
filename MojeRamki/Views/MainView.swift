// SPDX-License-Identifier: GPL-3.0-only

import PhotosUI
import SwiftUI

struct MainView: View {
    @Bindable var model: AppModel

    @State private var isAddingFrame = false
    @State private var renamed: SavedFrame?
    @State private var newName = ""
    @State private var removed: SavedFrame?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header
                    PhotosCard(model: model).padding(.top, 12)
                    Text("Gdzie wysłać?")
                        .font(.heading(22))
                        .foregroundStyle(Color.ink)
                        .accessibilityAddTraits(.isHeader)
                        .padding(.top, 18)
                        .padding(.bottom, 12)
                    frameList
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 20)
                .readableWidth()
                .disabled(model.isSending)
            }
            .scrollBounceBehavior(.basedOnSize)
            .background(Color.paper)
            .bottomBar { SendingBar(model: model) }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(isPresented: $isAddingFrame) { AddFrameView(model: model) }
            .navigationDestination(isPresented: isShowingSummary) {
                if let summary = model.summary { SentView(summary: summary, onReturn: model.startOver) }
            }
        }
        .tint(.violet)
        // A locked iPhone would pause both loading and sending.
        .onChange(of: model.loader.isLoading || model.isSending) { _, isBusy in
            UIApplication.shared.isIdleTimerDisabled = isBusy
        }
        .alert("Zmień nazwę", isPresented: isPresent($renamed), presenting: renamed) { frame in
            TextField("Nazwa ramki", text: $newName)
            Button("Anuluj", role: .cancel) {}
            Button("Zapisz") { model.rename(frame, to: newName) }
        }
        .alert("Usunąć ramkę „\(removed?.name ?? "")”?", isPresented: isPresent($removed), presenting: removed) { frame in
            Button("Anuluj", role: .cancel) {}
            Button("Usuń", role: .destructive) { model.remove(frame) }
        } message: { _ in
            Text("Zdjęcia na ramce zostaną. Żeby znów wysyłać na nią zdjęcia, trzeba będzie dodać ją ponownie.")
        }
        .alert("Coś poszło nie tak", isPresented: isPresent($model.storageError), presenting: model.storageError) { _ in
            Button("OK") {}
        } message: { Text($0.message) }
    }

    private var header: some View {
        HStack(spacing: 12) {
            IconTile(color: .ink, edge: .black, size: 42) {
                FrameGlyph(showsPicture: false)
                    .stroke(.white, style: StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round))
                    .overlay(alignment: .topTrailing) {
                        Circle().fill(Color.sun).frame(width: 6, height: 6).offset(x: -5, y: 7)
                    }
            }
            Text("Moje ramki")
                .font(.heading(32, .largeTitle))
                .tracking(-0.6)
                .foregroundStyle(Color.ink)
                .accessibilityAddTraits(.isHeader)
        }
    }

    private var frameList: some View {
        VStack(spacing: 10) {
            ForEach(Array(model.frames.enumerated()), id: \.element.id) { index, frame in
                FrameRow(frame: frame, colorIndex: index) { model.toggle(frame) }
                    .contextMenu {
                        Button("Zmień nazwę", systemImage: "pencil") {
                            newName = frame.name
                            renamed = frame
                        }
                        Button("Usuń", systemImage: "trash", role: .destructive) { removed = frame }
                    }
            }
            Button { isAddingFrame = true } label: {
                Label { Text("Dodaj ramkę") } icon: { Image(systemName: "plus").fontWeight(.heavy).foregroundStyle(Color.violet) }
                    .font(.text(19, .bold))
                    .foregroundStyle(Color.violetInk)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .contentShape(.rect)
                    .overlay {
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .strokeBorder(Color(hex: 0xB9AE9C), style: StrokeStyle(lineWidth: 2, dash: [6, 5]))
                    }
            }
            .buttonStyle(.plain)
        }
    }

    private var isShowingSummary: Binding<Bool> {
        Binding { model.summary != nil } set: { if !$0 { model.startOver() } }
    }

    private func isPresent<T>(_ item: Binding<T?>) -> Binding<Bool> {
        Binding { item.wrappedValue != nil } set: { if !$0 { item.wrappedValue = nil } }
    }
}

private struct FrameRow: View {
    private static let palette: [(Color, Color)] = [
        (.teal, Color(hex: 0x065D5D)), (.rose, Color(hex: 0x942349)), (Color(hex: 0x2365CF), Color(hex: 0x184799)),
        (Color(hex: 0xAE5700), Color(hex: 0x843E00)), (Color(hex: 0x237B36), Color(hex: 0x195E29)),
    ]

    let frame: SavedFrame
    let colorIndex: Int
    let onTap: () -> Void

    var body: some View {
        let (color, edge) = Self.palette[colorIndex % Self.palette.count]
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        Button(action: onTap) {
            HStack(spacing: 12) {
                IconTile(color: color, edge: edge) {
                    FrameGlyph().stroke(.white, style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
                }
                Text(frame.name)
                    .font(.button(21))
                    .foregroundStyle(frame.isSelected ? Color.violetInk : .ink)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if frame.isSelected {
                    CheckBadge(color: .violet, size: 30)
                } else {
                    Circle().strokeBorder(Color.lineStrong, lineWidth: 2).frame(width: 30, height: 30)
                }
            }
            .padding(.leading, 12)
            .padding(.trailing, 16)
            .frame(minHeight: 62)
            .background(frame.isSelected ? Color.violetSoft : .white, in: shape)
            .overlay { shape.strokeBorder(frame.isSelected ? Color.violet : .line, lineWidth: 2) }
            .contentShape(.contextMenuPreview, shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(frame.name)
        .accessibilityAddTraits(frame.isSelected ? .isSelected : [])
    }
}

private struct PhotosCard: View {
    @Bindable var model: AppModel

    private static let visibleTiles = 6

    private var loader: PhotoLoader { model.loader }

    private var title: String {
        if loader.isLoading { return "Wczytywanie \(loader.finished) z \(loader.total)" }
        return model.photos.isEmpty ? "Nie wybrano zdjęć" : Polish.photos(model.photos.count)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 9) {
                    Circle().fill(model.photos.isEmpty ? Color.inkFaint : .sun).frame(width: 9, height: 9)
                    Text(title)
                        .font(.text(18, .semibold))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                }
                .padding(.leading, 4)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("photos")

                if loader.isLoading {
                    ProgressTrack(
                        label: "Postęp wczytywania", fraction: loader.fraction, color: .sun, background: .white.opacity(0.16))
                    Text("Zdjęcia z iCloud wczytują się dłużej. Zostaw aplikację otwartą.")
                        .font(.text(15, .medium))
                        .foregroundStyle(.white.opacity(0.78))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 9), count: 3), spacing: 9) {
                if model.photos.isEmpty {
                    ForEach(0..<Self.visibleTiles, id: \.self) { _ in PhotoTile(photo: nil) }
                } else {
                    ForEach(model.photos.prefix(Self.visibleTiles)) { photo in
                        PhotoTile(photo: photo, hiddenCount: photo.id == lastVisible?.id ? hiddenCount : 0)
                    }
                }
            }
            .accessibilityHidden(true)

            if !loader.failed.isEmpty, !loader.isLoading {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Nie udało się wczytać: \(Polish.photos(loader.failed.count)). Sprawdź internet i wolne miejsce w telefonie.")
                        .font(.text(15, .medium))
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("failedPhotos")
                    Button("Spróbuj ponownie", systemImage: "arrow.clockwise", action: loader.retry)
                        .font(.text(17, .bold))
                        .frame(minHeight: 40)
                }
                .foregroundStyle(Color.sun)
            }

            PhotosPicker(
                selection: $model.pickerSelection, selectionBehavior: .ordered, matching: .images,
                preferredItemEncoding: .current, photoLibrary: .shared()
            ) {
                Label("Wybierz zdjęcia", systemImage: "photo").labelStyle(ActionLabelStyle())
            }
            .buttonStyle(ChunkyButtonStyle(face: .sun, edge: .sunDark, text: .ink, height: 54))
        }
        .padding(14)
        .background(Color.ink, in: .rect(cornerRadius: 26, style: .continuous))
    }

    private var lastVisible: PickedPhoto? { model.photos.prefix(Self.visibleTiles).last }
    private var hiddenCount: Int { max(0, model.photos.count - Self.visibleTiles) }
}

private struct PhotoTile: View {
    let photo: PickedPhoto?
    var hiddenCount = 0

    var body: some View {
        Color.white.opacity(0.08)
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let thumbnail = photo?.prepared?.thumbnail {
                    Image(decorative: thumbnail, scale: 1).resizable().scaledToFill()
                } else if photo != nil {
                    ProgressView().tint(.white)
                } else {
                    Image(systemName: "photo").font(.system(size: 24)).foregroundStyle(.white.opacity(0.22))
                }
            }
            .overlay {
                if hiddenCount > 0 {
                    Color.ink.opacity(0.62)
                    Text("+\(hiddenCount + 1)").font(.heading(24)).foregroundStyle(.white)
                }
            }
            .clipShape(.rect(cornerRadius: 16, style: .continuous))
    }
}

struct ActionLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 12) {
            configuration.icon.font(.system(size: 21, weight: .bold))
            configuration.title
        }
    }
}

/// The send button, which turns into a progress display while photos travel.
private struct SendingBar: View {
    let model: AppModel

    var body: some View {
        if let progress = model.progress {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    Text(progress.frameName).font(.button(19)).foregroundStyle(Color.ink).lineLimit(1)
                    Spacer()
                    Text(progress.position.map { "Zdjęcie \($0.photo) z \($0.count)" } ?? "Łączenie z ramką…")
                        .font(.text(15, .semibold))
                        .monospacedDigit()
                        .foregroundStyle(Color.inkSoft)
                }
                ProgressTrack(label: "Postęp wysyłania", fraction: progress.fraction)
                cancelButton
            }
        } else if model.isWaitingForPhotos {
            Text("Wysyłanie zacznie się, gdy zdjęcia się wczytają.")
                .font(.text(17, .semibold))
                .foregroundStyle(Color.ink)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("waiting")
            cancelButton
        } else {
            if !model.problems.isEmpty {
                WarningCard {
                    ForEach(problemGroups, id: \.message) { group in
                        Text("\(Text(group.names).font(.text(15, .bold))): \(group.message)")
                    }
                }
                .accessibilityIdentifier("problems")
            }
            Button(action: model.send) {
                Label(model.problems.isEmpty ? "Wyślij" : "Wyślij brakujące", systemImage: "paperplane")
                    .labelStyle(ActionLabelStyle())
            }
            .buttonStyle(ChunkyButtonStyle())
            .disabled(!model.canSend)
            .accessibilityIdentifier("send")
        }
    }

    private var cancelButton: some View {
        Button("Anuluj", action: model.cancelSending)
            .font(.text(17, .bold))
            .foregroundStyle(Color.violetInk)
            .frame(maxWidth: .infinity, minHeight: 36)
    }

    /// Frames with the same problem share a line. They usually fail together,
    /// for example when the phone is on another network.
    private var problemGroups: [(names: String, message: String)] {
        var messages: [String] = []
        for problem in model.problems where !messages.contains(problem.message) { messages.append(problem.message) }
        return messages.map { message in
            (model.problems.filter { $0.message == message }.map(\.frame.name).joined(separator: ", "), message)
        }
    }
}

private struct ProgressTrack: View {
    let label: LocalizedStringKey
    let fraction: Double
    var color = Color.violet
    var background = Color.sunken

    var body: some View {
        Capsule().fill(background)
            .overlay(alignment: .leading) {
                GeometryReader { proxy in
                    Capsule().fill(color).frame(width: max(12, proxy.size.width * fraction))
                }
            }
            .frame(height: 12)
            .animation(.linear(duration: 0.15), value: fraction)
            .accessibilityElement()
            .accessibilityLabel(label)
            .accessibilityValue("\(Int(fraction * 100))%")
    }
}
