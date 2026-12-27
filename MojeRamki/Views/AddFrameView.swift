// SPDX-License-Identifier: GPL-3.0-only

import SwiftUI

struct AddFrameView: View {
    private enum Field { case code, name }

    let model: AppModel

    @Environment(\.dismiss) private var dismiss
    @FocusState private var focus: Field?
    @State private var code = ""
    @State private var name = ""
    @State private var pairing: Task<Void, Never>?
    @State private var error: FrameoError?
    @State private var isScanning = false
    /// A scanned code connects right away, so it works without a name.
    @State private var scannedCode: String?

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var canConnect: Bool {
        code.count >= FriendCode.shortest && (!trimmedName.isEmpty || code == scannedCode) && pairing == nil
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                header
                hero
                step(ScanCodeView.isAvailable ? "Albo wpisz kod" : "Wpisz kod", isDone: code.count == FriendCode.length) { codeField }
                step("Nazwij ramkę", isDone: !trimmedName.isEmpty) { nameField }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 18)
            .readableWidth()
            .disabled(pairing != nil)
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollDismissesKeyboard(.interactively)
        .background(Color.paper)
        .bottomBar {
            if let error {
                WarningCard { Text(error.message) }.accessibilityIdentifier("pairingError")
            }
            Button(action: connect) {
                HStack(spacing: 12) {
                    if pairing != nil { ProgressView().tint(.inkFaint) }
                    Text(pairing == nil ? "Połącz" : "Łączenie…")
                }
            }
            .buttonStyle(ChunkyButtonStyle())
            .disabled(!canConnect)
        }
        .toolbar(.hidden, for: .navigationBar)
        .onDisappear { pairing?.cancel() }
        .fullScreenCover(isPresented: $isScanning) {
            ScanCodeView { code in
                self.code = code
                scannedCode = code
                connect()
            }
        }
    }

    private var header: some View {
        HStack(spacing: 14) {
            Button { dismiss() } label: {
                let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
                Image(systemName: "chevron.left")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(Color.ink)
                    .frame(width: 46, height: 44)
                    .background(.white, in: shape)
                    .overlay { shape.strokeBorder(Color.line, lineWidth: 2) }
                    .background { shape.fill(Color.line).offset(y: 3) }
                    .padding(.bottom, 3)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Wróć")
            Text("Dodaj ramkę")
                .font(.heading(32, .largeTitle))
                .tracking(-0.6)
                .foregroundStyle(Color.ink)
                .accessibilityAddTraits(.isHeader)
        }
    }

    private var hero: some View {
        VStack(spacing: 20) {
            VStack(spacing: 0) {
                Text("48291 53607")
                    .font(.heading(29))
                    .tracking(-0.3)
                    .foregroundStyle(Color.ink)
                    .frame(width: 198, height: 98)
                    .background(Color.sun, in: .rect(cornerRadius: 15, style: .continuous))
                    .padding(11)
                    .background(Color.ink, in: .rect(cornerRadius: 25, style: .continuous))
                UnevenRoundedRectangle(bottomLeadingRadius: 9, bottomTrailingRadius: 9)
                    .fill(Color.ink)
                    .frame(width: 84, height: 11)
            }
            .dynamicTypeSize(.large)
            .accessibilityHidden(true)
            VStack(spacing: 4) {
                Text("Kod zobaczysz na ekranie ramki").font(.text(18, .semibold))
                Text("Dotknij na niej „Dodaj znajomego”").font(.text(16)).opacity(0.9)
            }
            .foregroundStyle(.white)
            .multilineTextAlignment(.center)
            if ScanCodeView.isAvailable {
                Button {
                    focus = nil
                    error = nil
                    isScanning = true
                } label: {
                    Label("Skanuj kod QR", systemImage: "qrcode.viewfinder").labelStyle(ActionLabelStyle())
                }
                .buttonStyle(ChunkyButtonStyle(face: .sun, edge: .sunDark, text: .ink, height: 54))
            }
        }
        .padding(.vertical, ScanCodeView.isAvailable ? 24 : 34)
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity)
        .background(alignment: .topTrailing) {
            FrameGlyph()
                .stroke(.white.opacity(0.13), style: StrokeStyle(lineWidth: 17, lineCap: .round, lineJoin: .round))
                .frame(width: 180, height: 180)
                .offset(x: 46, y: -22)
        }
        .background(Color.teal)
        .clipShape(.rect(cornerRadius: 28, style: .continuous))
    }

    private func step(_ title: String, isDone: Bool, @ViewBuilder field: () -> some View) -> some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        return VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 10) {
                if isDone {
                    CheckBadge()
                } else {
                    Circle().strokeBorder(Color.lineStrong, lineWidth: 2).frame(width: 28, height: 28)
                }
                Text(title).font(.button(19)).foregroundStyle(Color.ink)
            }
            .accessibilityHidden(true)
            field()
        }
        .padding(15)
        .background(.white, in: shape)
        .overlay { shape.strokeBorder(Color.line, lineWidth: 2) }
        .shadow(color: Color.ink.opacity(0.05), radius: 8, y: 5)
    }

    /// One box per digit, in the two groups of five people read a code in. The
    /// real text field lies invisibly on top, so pasting works as usual.
    private var codeField: some View {
        let digits = Array(code)
        return HStack(spacing: 4) {
            ForEach(0..<FriendCode.length, id: \.self) { index in
                let isNext = focus == .code && index == min(digits.count, FriendCode.length - 1)
                Text(index < digits.count ? String(digits[index]) : " ")
                    .font(.heading(23))
                    .foregroundStyle(Color.ink)
                    .frame(maxWidth: .infinity, minHeight: 54)
                    .overlay {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(isNext ? Color.violet : .lineStrong, lineWidth: 2)
                    }
                    .padding(.trailing, index == FriendCode.length / 2 - 1 ? 6 : 0)
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .accessibilityHidden(true)
        .overlay {
            TextField("", text: $code)
                .keyboardType(.numberPad)
                .focused($focus, equals: .code)
                .foregroundStyle(.clear)
                .tint(.clear)
                .frame(maxHeight: .infinity)
                .contentShape(.rect)
                .accessibilityLabel("Kod z ekranu ramki")
                .accessibilityIdentifier("code")
        }
        .onChange(of: code) { _, new in
            let digits = String(new.filter { ("0"..."9").contains($0) }.prefix(FriendCode.length))
            if digits != new { code = digits }
            error = nil
            if digits.count == FriendCode.length, focus == .code { focus = trimmedName.isEmpty ? .name : nil }
        }
    }

    private var nameField: some View {
        TextField("Nazwa ramki", text: $name, prompt: Text("np. Salon").foregroundStyle(Color.inkFaint))
            .font(.text(20, .medium))
            .foregroundStyle(Color.ink)
            .submitLabel(.done)
            .focused($focus, equals: .name)
            .padding(.horizontal, 16)
            .frame(minHeight: 54)
            .overlay {
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .strokeBorder(focus == .name ? Color.violet : .lineStrong, lineWidth: 2)
            }
            .contentShape(.rect)
            .onTapGesture { focus = .name }
            .accessibilityIdentifier("name")
            .onChange(of: name) { _, new in if new.count > 40 { name = String(new.prefix(40)) } }
    }

    private func connect() {
        focus = nil
        error = nil
        pairing = Task {
            do {
                try await model.addFrame(code: code, name: trimmedName.isEmpty ? nil : trimmedName)
                dismiss()
            } catch {
                if !Task.isCancelled { self.error = error as? FrameoError ?? .protocolViolation }
            }
            pairing = nil
        }
    }
}
