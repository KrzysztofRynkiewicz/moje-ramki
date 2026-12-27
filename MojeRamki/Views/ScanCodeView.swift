// SPDX-License-Identifier: GPL-3.0-only

@preconcurrency import AVFoundation
import SwiftUI

/// Reads the QR code on a frame's screen with the camera.
struct ScanCodeView: View {
    private enum Access { case unknown, granted, denied, unavailable }

    let onCode: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var access = Access.unknown
    @State private var isForeign = false
    @State private var hasRead = false

    /// False on the rare device without any camera, where scanning is not offered.
    static var isAvailable: Bool { DebugCamera.current != nil || QRCamera.device != nil }

    var body: some View {
        ZStack {
            Color.ink.ignoresSafeArea()
            if access == .granted {
                camera.ignoresSafeArea().accessibilityHidden(true)
                viewfinder
            }
            VStack(spacing: 14) {
                header
                Spacer(minLength: 0)
                switch access {
                case .unknown: EmptyView()
                case .granted: hint
                case .denied:
                    problem("Aplikacja nie ma dostępu do aparatu. Możesz go włączyć w Ustawieniach albo wpisać kod ręcznie.")
                    Button("Otwórz Ustawienia") { openURL(URL(string: UIApplication.openSettingsURLString)!) }
                        .buttonStyle(ChunkyButtonStyle(face: .sun, edge: .sunDark, text: .ink, height: 54))
                    manualButton
                case .unavailable:
                    problem("Aparat jest teraz niedostępny. Możesz wpisać kod ręcznie.")
                    manualButton
                }
            }
            .padding(16)
            .readableWidth()
        }
        .sensoryFeedback(.success, trigger: hasRead)
        .task { await askForAccess() }
    }

    private var header: some View {
        HStack(spacing: 14) {
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(Color.ink)
                    .frame(width: 46, height: 44)
                    .background(.white, in: .rect(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Zamknij")
            Text("Skanuj kod QR")
                .font(.heading(28, .largeTitle))
                .tracking(-0.5)
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.4), radius: 6)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
        }
    }

    private var viewfinder: some View {
        RoundedRectangle(cornerRadius: 34, style: .continuous)
            .strokeBorder(Color.sun, lineWidth: 5)
            .frame(maxWidth: 270, maxHeight: 270)
            .aspectRatio(1, contentMode: .fit)
            .padding(40)
            .accessibilityHidden(true)
    }

    @ViewBuilder private var hint: some View {
        if isForeign {
            WarningCard { Text("To nie jest kod z ramki Frameo. Dotknij na ramce „Dodaj znajomego” i zeskanuj kod, który się pojawi.") }
                .accessibilityIdentifier("foreignCode")
        } else {
            VStack(spacing: 4) {
                Text("Skieruj aparat na kod QR na ramce").font(.text(18, .semibold))
                Text("Pojawi się, gdy dotkniesz na niej „Dodaj znajomego”").font(.text(16)).opacity(0.9)
            }
            .foregroundStyle(.white)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(14)
            .frame(maxWidth: .infinity)
            .background(Color.ink.opacity(0.85), in: .rect(cornerRadius: 18, style: .continuous))
        }
    }

    private func problem(_ text: LocalizedStringKey) -> some View {
        WarningCard { Text(text) }.accessibilityIdentifier("cameraProblem")
    }

    private var manualButton: some View {
        Button("Wpisz kod ręcznie") { dismiss() }
            .font(.text(17, .bold))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 44)
    }

    @ViewBuilder private var camera: some View {
        if let debug = DebugCamera.current {
            DebugCameraView(images: debug.images, onText: read)
        } else {
            QRCamera(onText: read) { access = .unavailable }
        }
    }

    private func askForAccess() async {
        if let debug = DebugCamera.current {
            access = debug.isDenied ? .denied : .granted
            return
        }
        guard QRCamera.device != nil else { return access = .unavailable }
        access = await AVCaptureDevice.requestAccess(for: .video) ? .granted : .denied
    }

    private func read(_ text: String) {
        guard !hasRead else { return }
        guard let code = FriendCode.read(fromQR: text) else { return isForeign = true }
        hasRead = true
        onCode(code)
        dismiss()
    }
}

/// The live camera picture. Reports the text of every QR code it sees.
private struct QRCamera: UIViewRepresentable {
    static var device: AVCaptureDevice? {
        AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) ?? .default(for: .video)
    }

    let onText: (String) -> Void
    let onFailure: () -> Void

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.onText = onText
        if !view.start() { Task { onFailure() } }
        return view
    }

    func updateUIView(_ view: PreviewView, context: Context) { view.onText = onText }

    static func dismantleUIView(_ view: PreviewView, coordinator: ()) { view.stop() }

    final class PreviewView: UIView, @preconcurrency AVCaptureMetadataOutputObjectsDelegate {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }

        var onText: (String) -> Void = { _ in }

        // Starting and stopping block, so they run on the queue. Everything
        // else happens before the first start.
        private let session = AVCaptureSession()
        private let queue = DispatchQueue(label: "com.example.mojeramki.camera")
        private var rotation: AVCaptureDevice.RotationCoordinator?
        private var rotationObserver: NSKeyValueObservation?

        private var preview: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }

        func start() -> Bool {
            let output = AVCaptureMetadataOutput()
            guard let device = QRCamera.device, let input = try? AVCaptureDeviceInput(device: device),
                  session.canAddInput(input), session.canAddOutput(output)
            else { return false }
            session.addInput(input)
            session.addOutput(output)
            guard output.availableMetadataObjectTypes.contains(.qr) else { return false }
            output.setMetadataObjectsDelegate(self, queue: .main)
            output.metadataObjectTypes = [.qr]

            preview.session = session
            preview.videoGravity = .resizeAspectFill
            // Keeps the picture upright when an iPad is turned.
            let rotation = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: preview)
            self.rotation = rotation
            rotationObserver = rotation.observe(\.videoRotationAngleForHorizonLevelPreview, options: [.initial, .new]) {
                @Sendable [weak self] _, _ in
                Task { @MainActor in self?.applyRotation() }
            }
            queue.async { [session] in session.startRunning() }
            return true
        }

        func stop() {
            rotationObserver?.invalidate()
            queue.async { [session] in session.stopRunning() }
        }

        private func applyRotation() {
            guard let angle = rotation?.videoRotationAngleForHorizonLevelPreview, let connection = preview.connection,
                  connection.isVideoRotationAngleSupported(angle)
            else { return }
            connection.videoRotationAngle = angle
        }

        func metadataOutput(
            _ output: AVCaptureMetadataOutput, didOutput objects: [AVMetadataObject], from connection: AVCaptureConnection
        ) {
            for case let object as AVMetadataMachineReadableCodeObject in objects {
                if let text = object.stringValue { onText(text) }
            }
        }
    }
}

/// Stands in for the camera in the simulator, which has none. The UI tests put
/// pictures of QR codes in front of it, or deny access to it.
private struct DebugCamera {
    let isDenied: Bool
    let images: [UIImage]

    static let current: DebugCamera? = {
        #if DEBUG
        guard let value = ProcessInfo.processInfo.environment["MOJERAMKI_CAMERA"] else { return nil }
        return DebugCamera(isDenied: value == "denied", images: value.split(separator: ":").compactMap { UIImage(contentsOfFile: String($0)) })
        #else
        return nil
        #endif
    }()
}

private struct DebugCameraView: View {
    let images: [UIImage]
    let onText: (String) -> Void

    @State private var index = 0

    var body: some View {
        Color.gray
            .overlay {
                if images.indices.contains(index) { Image(uiImage: images[index]).resizable().scaledToFit().frame(width: 200) }
            }
            .task {
                let detector = CIDetector(ofType: CIDetectorTypeQRCode, context: nil)
                for index in images.indices {
                    self.index = index
                    try? await Task.sleep(for: .seconds(3))
                    if Task.isCancelled { return }
                    let found = CIImage(image: images[index]).map { detector?.features(in: $0) ?? [] } ?? []
                    for case let code as CIQRCodeFeature in found { code.messageString.map(onText) }
                    try? await Task.sleep(for: .seconds(3))
                }
            }
    }
}
