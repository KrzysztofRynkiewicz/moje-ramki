// SPDX-License-Identifier: GPL-3.0-only

import SwiftUI

extension Color {
    init(hex: UInt32) {
        self.init(
            .sRGB, red: Double(hex >> 16 & 0xff) / 255, green: Double(hex >> 8 & 0xff) / 255, blue: Double(hex & 0xff) / 255)
    }

    static let paper = Color(hex: 0xFAF7F2)
    static let sunken = Color(hex: 0xE9E2D6)
    static let line = Color(hex: 0xE6DFD3)
    static let lineStrong = Color(hex: 0xD3C9B9)
    static let ink = Color(hex: 0x1F1B2D)
    static let inkSoft = Color(hex: 0x57516A)
    static let inkFaint = Color(hex: 0x686078)

    static let violet = Color(hex: 0x6D4AFF)
    static let violetDark = Color(hex: 0x4F2FD6)
    static let violetSoft = Color(hex: 0xECE7FF)
    static let violetInk = Color(hex: 0x3A1FA8)

    static let sun = Color(hex: 0xFFC233)
    static let sunDark = Color(hex: 0xC98F00)
    static let teal = Color(hex: 0x087C7C)
    static let rose = Color(hex: 0xC83368)

    static let success = Color(hex: 0x148050)
    static let successDark = Color(hex: 0x116747)
    static let successSoft = Color(hex: 0xDCF5E9)
    static let warning = Color(hex: 0xE8590C)
    static let warningDark = Color(hex: 0xA23808)
    static let warningSoft = Color(hex: 0xFFE8D9)
}

extension Font {
    static func heading(_ size: CGFloat, _ style: TextStyle = .headline) -> Font {
        .custom("BricolageGrotesque-ExtraBold", size: size, relativeTo: style)
    }

    static func button(_ size: CGFloat) -> Font {
        .custom("BricolageGrotesque-Bold", size: size, relativeTo: .headline)
    }

    enum BodyWeight: String { case regular = "Regular", medium = "Medium", semibold = "SemiBold", bold = "Bold" }

    static func text(_ size: CGFloat, _ weight: BodyWeight = .regular) -> Font {
        .custom("Figtree-\(weight.rawValue)", size: size, relativeTo: .body)
    }
}

/// A button with a solid lower edge that it sinks onto when pressed.
struct ChunkyButtonStyle: ButtonStyle {
    var face = Color.violet
    var edge = Color.violetDark
    var text = Color.white
    var height: CGFloat = 60

    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        let isDown = configuration.isPressed || !isEnabled
        configuration.label
            .font(.button(21))
            .foregroundStyle(isEnabled ? text : .inkFaint)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: height)
            .background(isEnabled ? face : .sunken, in: shape)
            .offset(y: isDown ? 4 : 0)
            .background { shape.fill(isEnabled ? edge : .clear).offset(y: 4) }
            .padding(.bottom, 4)
            .contentShape(shape)
            .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
    }
}

/// A digital photo frame on its stand, drawn on a 24-point grid.
struct FrameGlyph: Shape {
    var showsPicture = true

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.addRoundedRect(in: CGRect(x: 2.5, y: 3.5, width: 19, height: 13.5), cornerSize: CGSize(width: 3.6, height: 3.6))
        if showsPicture {
            path.addLines([
                CGPoint(x: 6.6, y: 13.2), CGPoint(x: 10, y: 8.6), CGPoint(x: 12.4, y: 11.2),
                CGPoint(x: 14.4, y: 9.4), CGPoint(x: 17.4, y: 13.2),
            ])
        }
        path.addLines([CGPoint(x: 8, y: 21), CGPoint(x: 16, y: 21)])
        let scale = min(rect.width, rect.height) / 24
        return path.applying(CGAffineTransform(translationX: rect.minX, y: rect.minY).scaledBy(x: scale, y: scale))
    }
}

/// A coloured square with a glyph and a darker lower edge.
struct IconTile<Glyph: View>: View {
    let color: Color
    let edge: Color
    var size: CGFloat = 40
    @ViewBuilder let glyph: Glyph

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.31, style: .continuous)
        glyph
            .frame(width: size * 0.6, height: size * 0.6)
            .frame(width: size, height: size)
            .background(color, in: shape)
            .background { shape.fill(edge).offset(y: 3) }
            .padding(.bottom, 3)
            .accessibilityHidden(true)
    }
}

struct CheckBadge: View {
    var color = Color.success
    var size: CGFloat = 28

    var body: some View {
        Image(systemName: "checkmark")
            .font(.system(size: size * 0.48, weight: .heavy))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(color, in: .circle)
            .accessibilityHidden(true)
    }
}

/// An orange note about something the user has to deal with.
struct WarningCard<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.circle.fill")
                .foregroundStyle(Color.warning)
                .font(.system(size: 20))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 8) { content }
                .font(.text(15, .medium))
                .foregroundStyle(Color.warningDark)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color.warningSoft, in: .rect(cornerRadius: 18, style: .continuous))
    }
}

extension View {
    /// Pins the screen's main action below the scrolling content.
    func bottomBar(@ViewBuilder _ content: () -> some View) -> some View {
        let bar = VStack(spacing: 12) { content() }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .readableWidth()
            .background(alignment: .top) {
                Color.paper.ignoresSafeArea()
                    .overlay(alignment: .top) { Color.line.frame(height: 2) }
            }
        return safeAreaInset(edge: .bottom, spacing: 0) { bar }
    }

    /// Keeps the phone layout in the middle of an iPad's screen.
    func readableWidth() -> some View {
        frame(maxWidth: 560).frame(maxWidth: .infinity)
    }
}
