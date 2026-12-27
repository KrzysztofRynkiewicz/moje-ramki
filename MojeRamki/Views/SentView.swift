// SPDX-License-Identifier: GPL-3.0-only

import SwiftUI

struct SentView: View {
    let summary: SentSummary
    let onReturn: () -> Void

    @State private var hasAppeared = false

    var body: some View {
        ViewThatFits(in: .vertical) {
            content
            ScrollView { content }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Color.paper)
        .bottomBar { Button("Wróć", action: onReturn).buttonStyle(ChunkyButtonStyle()) }
        .toolbar(.hidden, for: .navigationBar)
        .sensoryFeedback(.success, trigger: hasAppeared)
        .onAppear { hasAppeared = true }
    }

    private var content: some View {
        VStack(spacing: 0) {
            SentIllustration(thumbnails: summary.thumbnails)
            Spacer(minLength: 24)
            Text("Zdjęcia wysłane!")
                .font(.heading(37, .largeTitle))
                .tracking(-0.7)
                .minimumScaleFactor(0.7)
                .lineLimit(1)
                .foregroundStyle(Color.ink)
                .accessibilityAddTraits(.isHeader)
            Text(Polish.photos(summary.photoCount))
                .font(.text(19, .bold))
                .foregroundStyle(Color.successDark)
                .padding(.horizontal, 18)
                .padding(.vertical, 7)
                .background(Color.successSoft, in: .capsule)
                .padding(.top, 14)
            Text("Wysłano do: \(Text(summary.frameNames.joined(separator: ", ")).font(.text(20, .bold)).foregroundStyle(Color.ink))")
                .font(.text(20))
                .foregroundStyle(Color.inkSoft)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 16)
            if summary.failedCount > 0 {
                WarningCard {
                    Text("Nie udało się wczytać: \(Polish.photos(summary.failedCount)). Po powrocie możesz spróbować ponownie.")
                }
                .padding(.top, 16)
            }
            Spacer(minLength: 24)
        }
        .padding(.horizontal, 16)
        .readableWidth()
    }
}

/// The sent photos behind a green badge, on a 358 x 404 canvas scaled to fit.
private struct SentIllustration: View {
    private static let canvas = CGSize(width: 358, height: 404)

    let thumbnails: [CGImage]

    var body: some View {
        Color.successSoft
            .aspectRatio(Self.canvas.width / Self.canvas.height, contentMode: .fit)
            .overlay {
                GeometryReader { proxy in
                    drawing
                        .frame(width: Self.canvas.width, height: Self.canvas.height)
                        .scaleEffect(proxy.size.width / Self.canvas.width, anchor: .topLeading)
                }
            }
            .clipShape(.rect(cornerRadius: 28, style: .continuous))
            .frame(maxHeight: Self.canvas.height)
            .accessibilityHidden(true)
    }

    private var drawing: some View {
        ZStack {
            dot(.sun, 18, at: 34, 48)
            dot(.violet, 16, at: 323, 40)
            dot(.rose, 16, at: 28, 270)
            dot(.sun, 20, at: 331, 276)
            dot(.violet, 18, at: 66, 356)
            dot(.teal, 16, at: 301, 360)
            squiggle(.rose, at: 86, 24)
            squiggle(.teal, at: 40, 316)
            squiggle(.rose, at: 316, 318)

            // One photo sits in the middle; two or three fan out.
            if thumbnails.count == 1 {
                card(thumbnails[0], angle: -4, at: 179, 104)
            } else {
                if thumbnails.count > 2 { card(thumbnails[1], angle: 0, at: 179, 95) }
                if let first = thumbnails.first { card(first, angle: -10, at: 88, 164) }
                if let last = thumbnails.last { card(last, angle: 10, at: 270, 161) }
            }

            Scallop().fill(Color.successDark).frame(width: 206, height: 206).position(x: 179, y: 283)
            Scallop().fill(Color.success).frame(width: 206, height: 206).position(x: 179, y: 278)
            Checkmark()
                .stroke(.white, style: StrokeStyle(lineWidth: 22, lineCap: .round, lineJoin: .round))
                .frame(width: 84, height: 60)
                .position(x: 180, y: 281)
        }
    }

    private func dot(_ color: Color, _ size: CGFloat, at x: CGFloat, _ y: CGFloat) -> some View {
        Circle().fill(color).frame(width: size, height: size).position(x: x, y: y)
    }

    private func squiggle(_ color: Color, at x: CGFloat, _ y: CGFloat) -> some View {
        Squiggle()
            .stroke(color, style: StrokeStyle(lineWidth: 5.5, lineCap: .round))
            .frame(width: 40, height: 9)
            .position(x: x, y: y)
    }

    private func card(_ image: CGImage, angle: Double, at x: CGFloat, _ y: CGFloat) -> some View {
        Image(decorative: image, scale: 1)
            .resizable()
            .scaledToFill()
            .frame(width: 124, height: 124)
            .clipShape(.rect(cornerRadius: 15, style: .continuous))
            .padding(7)
            .background(.white, in: .rect(cornerRadius: 21, style: .continuous))
            .shadow(color: Color.ink.opacity(0.14), radius: 8, y: 5)
            .rotationEffect(.degrees(angle))
            .position(x: x, y: y)
    }
}

/// A round badge with twelve soft petals.
private struct Scallop: Shape {
    func path(in rect: CGRect) -> Path {
        let petals = 12
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let petal = rect.width * 0.132
        let ring = rect.width / 2 - petal
        var path = Path(ellipseIn: CGRect(x: center.x - ring, y: center.y - ring, width: ring * 2, height: ring * 2))
        for index in 0..<petals {
            let angle = Double(index) / Double(petals) * 2 * .pi
            let middle = CGPoint(x: center.x + ring * sin(angle), y: center.y - ring * cos(angle))
            path.addEllipse(in: CGRect(x: middle.x - petal, y: middle.y - petal, width: petal * 2, height: petal * 2))
        }
        return path
    }
}

private struct Checkmark: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.addLines([
            CGPoint(x: rect.minX, y: rect.minY + rect.height * 0.55),
            CGPoint(x: rect.minX + rect.width * 0.34, y: rect.maxY),
            CGPoint(x: rect.maxX, y: rect.minY),
        ])
        return path
    }
}

private struct Squiggle: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.midY))
        path.addCurve(
            to: CGPoint(x: rect.maxX, y: rect.midY),
            control1: CGPoint(x: rect.minX + rect.width * 0.4, y: rect.minY - rect.height * 1.6),
            control2: CGPoint(x: rect.minX + rect.width * 0.6, y: rect.maxY + rect.height * 1.6))
        return path
    }
}
