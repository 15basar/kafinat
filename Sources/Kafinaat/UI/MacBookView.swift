// MacBookView.swift — Interactive Space Black MacBook Pro 14" illustration
// Sahip: Neon

import SwiftUI

struct MacBookView: View {
    let isOn: Bool
    let onTap: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    /// Tracks the visual lid state so the panel always starts closed on appear
    /// and plays a one-shot spring opening animation when a session is running.
    @State private var isLidOpen = false
    @State private var openAnimationTask: Task<Void, Never>?

    private var effectiveLidOpen: Bool {
        reduceMotion ? isOn : isLidOpen
    }

    private var lidAngle: Double {
        effectiveLidOpen ? 0 : -82   // negative: the lid folds forward onto the keyboard, not backward
    }

    var body: some View {
        Button(action: onTap) {
            ZStack {
                // Static ambient screen glow when open (never animates continuously)
                if effectiveLidOpen {
                    ambientGlow
                        .transition(reduceMotion ? .identity : .opacity)
                }

                VStack(spacing: -1) {
                    displayLid
                        .rotation3DEffect(
                            .degrees(lidAngle),
                            axis: (x: 1, y: 0, z: 0),
                            anchor: .bottom,
                            anchorZ: 0,
                            perspective: 0.42
                        )
                        // the screen fades out as the lid folds down; the closed shell takes over
                        .opacity(effectiveLidOpen ? 1.0 : 0.0)
                        .zIndex(3)

                    chassisBase
                        .zIndex(2)
                }

                // Fully closed: the lid lies flat and covers the whole keyboard deck, like a real laptop
                closedLid
                    .opacity(effectiveLidOpen ? 0.0 : 1.0)
                    .offset(y: 32)
                    .allowsHitTesting(false)
                    .zIndex(4)
            }
            .frame(width: 184, height: 100)
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(
            KafinaatInteractiveButtonStyle(
                pressedScale: 0.965,
                hoverScale: 1.015,
                pressedOpacity: 0.90,
                cornerRadius: 14,
                hoverHighlight: .backdrop,
                highlightMode: .background
            )
        )
        .onAppear {
            handleAppear()
        }
        .onDisappear {
            openAnimationTask?.cancel()
            openAnimationTask = nil
            isLidOpen = false
        }
        .onChange(of: isOn) { _, newValue in
            openAnimationTask?.cancel()
            openAnimationTask = nil
            if reduceMotion {
                isLidOpen = newValue
            } else {
                withAnimation(KafinaatMotion.lid(reduceMotion: reduceMotion)) {
                    isLidOpen = newValue
                }
            }
        }
        .accessibilityLabel("MacBook display awake toggle")
        .accessibilityValue(isOn ? "On" : "Off")
        .accessibilityHint(
            isOn
                ? "Click to stop keeping the display awake"
                : "Click to start keeping the display awake"
        )
    }

    // MARK: - Opening Lifecycle

    private func handleAppear() {
        openAnimationTask?.cancel()
        openAnimationTask = nil

        if reduceMotion {
            isLidOpen = isOn
            return
        }

        // Always start closed when the panel becomes visible
        isLidOpen = false
        guard isOn else { return }

        // Commit the closed initial frame, then open once with a ~0.45s light spring
        openAnimationTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 45_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(KafinaatMotion.lidOpen(reduceMotion: reduceMotion)) {
                isLidOpen = true
            }
            openAnimationTask = nil
        }
    }

    // MARK: - Ambient Glow

    private var ambientGlow: some View {
        let glowOpacity: Double = {
            if reduceTransparency {
                return colorScheme == .dark ? 0.22 : 0.14
            }
            return colorScheme == .dark ? 0.30 : 0.18
        }()

        return Ellipse()
            .fill(
                RadialGradient(
                    colors: [
                        Color.accentColor.opacity(glowOpacity),
                        Color.accentColor.opacity(0.0),
                    ],
                    center: .center,
                    startRadius: 6,
                    endRadius: 74
                )
            )
            .frame(width: 152, height: 80)
            .offset(y: -10)
            .allowsHitTesting(false)
    }

    // MARK: - Closed Lid (outer shell, seen from above)

    private var closedLid: some View {
        let dark = colorScheme == .dark
        let shape = ClosedLidShape(inset: 11.5)
        let top = dark ? Color(red: 0.25, green: 0.25, blue: 0.28) : Color(red: 0.22, green: 0.22, blue: 0.24)
        let bottom = dark ? Color(red: 0.16, green: 0.16, blue: 0.18) : Color(red: 0.12, green: 0.12, blue: 0.14)
        return ZStack {
            shape.fill(LinearGradient(colors: [top, bottom], startPoint: .top, endPoint: .bottom))
            shape.stroke(bottom, style: StrokeStyle(lineWidth: 1.6, lineJoin: .round))
            shape.fill(LinearGradient(colors: [Color.white.opacity(0.10), Color.clear], startPoint: .top, endPoint: .center))
            shape.stroke(Color.white.opacity(dark ? 0.18 : 0.10), style: StrokeStyle(lineWidth: 0.5, lineJoin: .round))
        }
        .frame(width: 138, height: 23.5)
        .shadow(color: Color.black.opacity(dark ? 0.5 : 0.24), radius: 4.5, y: 2.5)
    }

    // MARK: - Space Black Display Lid

    private var displayLid: some View {
        let lidShape = RoundedRectangle(cornerRadius: 6.5, style: .continuous)
        let screenShape = UnevenRoundedRectangle(
            topLeadingRadius: 3.5,
            bottomLeadingRadius: 1.2,
            bottomTrailingRadius: 1.2,
            topTrailingRadius: 3.5,
            style: .continuous
        )

        return ZStack {
            // Anodized Space Black aluminum lid shell (~#2B2C30) with subtle top sheen
            lidShape
                .fill(lidShellGradient)
                .overlay(alignment: .top) {
                    LinearGradient(
                        colors: [
                            Color.white.opacity(0.16),
                            Color.clear,
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: 8)
                }
                .clipShape(lidShape)
                .overlay(
                    lidShape
                        .strokeBorder(spaceBlackEdgeStroke, lineWidth: 0.5)
                )

            // Thin jet-black display bezel
            RoundedRectangle(cornerRadius: 5.2, style: .continuous)
                .fill(Color(red: 0.035, green: 0.037, blue: 0.043))
                .padding(1.5)

            // Liquid Retina XDR screen surface
            screenShape
                .fill(screenGradient)
                .overlay(alignment: .top) {
                    if effectiveLidOpen {
                        Rectangle()
                            .fill(Color.white.opacity(colorScheme == .dark ? 0.09 : 0.15))
                            .frame(height: 4.5)
                    }
                }
                .overlay(alignment: .topLeading) {
                    if effectiveLidOpen {
                        screenGlint
                    }
                }
                .clipShape(screenShape)
                .padding(.top, 2.8)
                .padding(.horizontal, 2.8)
                .padding(.bottom, 3.8)

            // Top-center MacBook Pro camera notch
            VStack(spacing: 0) {
                ZStack {
                    UnevenRoundedRectangle(
                        topLeadingRadius: 0,
                        bottomLeadingRadius: 2.4,
                        bottomTrailingRadius: 2.4,
                        topTrailingRadius: 0,
                        style: .continuous
                    )
                    .fill(Color(red: 0.035, green: 0.037, blue: 0.043))
                    .frame(width: 19, height: 4.8)

                    // Subtle camera lens inside the notch
                    Circle()
                        .fill(
                            effectiveLidOpen
                                ? Color(red: 0.45, green: 0.64, blue: 0.88).opacity(0.50)
                                : Color.white.opacity(0.12)
                        )
                        .frame(width: 1.9, height: 1.9)
                        .overlay(
                            Circle()
                                .strokeBorder(
                                    Color.white.opacity(effectiveLidOpen ? 0.20 : 0.07),
                                    lineWidth: 0.35
                                )
                        )
                }
                Spacer(minLength: 0)
            }
            .padding(.top, 2.4)
        }
        .frame(width: 114, height: 70)
        .shadow(
            color: Color.black.opacity(colorScheme == .dark ? 0.46 : 0.22),
            radius: effectiveLidOpen ? 7 : 2,
            y: effectiveLidOpen ? 3 : 1
        )
    }

    private var screenGlint: some View {
        GeometryReader { geo in
            Path { path in
                let w = geo.size.width
                let h = geo.size.height
                path.move(to: CGPoint(x: 0, y: 0))
                path.addLine(to: CGPoint(x: w * 0.56, y: 0))
                path.addLine(to: CGPoint(x: w * 0.22, y: h))
                path.addLine(to: CGPoint(x: 0, y: h))
                path.closeSubpath()
            }
            .fill(
                LinearGradient(
                    colors: [
                        Color.white.opacity(0.22),
                        Color.white.opacity(0.03),
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
        }
        .allowsHitTesting(false)
    }

    // MARK: - Space Black Base (Hinge + Keyboard Deck + Trackpad + Front Lip)

    private var chassisBase: some View {
        VStack(spacing: 0) {
            // Recessed dark hinge clutch bar
            RoundedRectangle(cornerRadius: 1.0, style: .continuous)
                .fill(hingeGradient)
                .frame(width: 84, height: 2.5)
                .zIndex(2)
                .offset(y: 0.8)

            // Space Black perspective aluminum deck with speaker grilles, fine key grid, trackpad
            keyboardDeck
                .frame(width: 138, height: 20)
                .zIndex(1)

            // Front Space Black lip with subtle top highlight and thumb notch
            frontEdgeLip
                .zIndex(2)
        }
        .shadow(
            color: Color.black.opacity(colorScheme == .dark ? 0.52 : 0.24),
            radius: 4.5,
            y: 2.5
        )
    }

    private var keyboardDeck: some View {
        let deckColors = deckGradientColors
        let edgeStroke = spaceBlackEdgeStroke
        let wellColor = Color(red: 0.068, green: 0.070, blue: 0.078)
        let keyColor = Color(red: 0.175, green: 0.180, blue: 0.196)
        let grilleColor = Color.black.opacity(0.48)
        let trackpadFill = Color.black.opacity(0.18)
        let trackpadStroke = Color.white.opacity(0.12)

        return Canvas { context, size in
            let topInset: CGFloat = 11.5

            func deckPoint(u: CGFloat, t: CGFloat) -> CGPoint {
                let left = topInset * (1.0 - t)
                let right = size.width - topInset * (1.0 - t)
                return CGPoint(x: left + u * (right - left), y: t * size.height)
            }

            func quad(u0: CGFloat, u1: CGFloat, t0: CGFloat, t1: CGFloat) -> Path {
                Path { path in
                    path.move(to: deckPoint(u: u0, t: t0))
                    path.addLine(to: deckPoint(u: u1, t: t0))
                    path.addLine(to: deckPoint(u: u1, t: t1))
                    path.addLine(to: deckPoint(u: u0, t: t1))
                    path.closeSubpath()
                }
            }

            // 1. Space Black top deck trapezoid
            let deckPath = quad(u0: 0.0, u1: 1.0, t0: 0.0, t1: 1.0)
            context.fill(
                deckPath,
                with: .linearGradient(
                    Gradient(colors: deckColors),
                    startPoint: CGPoint(x: size.width * 0.5, y: 0),
                    endPoint: CGPoint(x: size.width * 0.5, y: size.height)
                )
            )
            context.stroke(deckPath, with: .color(edgeStroke), lineWidth: 0.5)

            // 2. Subtle speaker grilles flanking the keyboard well
            let grilleCols: [CGFloat] = [0.058, 0.086, 0.914, 0.942]
            let grilleRows: [CGFloat] = [0.18, 0.28, 0.38, 0.48, 0.56]
            for u in grilleCols {
                for t in grilleRows {
                    let p = deckPoint(u: u, t: t)
                    let dot = Path(ellipseIn: CGRect(x: p.x - 0.4, y: p.y - 0.4, width: 0.8, height: 0.8))
                    context.fill(dot, with: .color(grilleColor))
                }
            }

            // 3. Recessed black keyboard well
            let wellPath = quad(u0: 0.125, u1: 0.875, t0: 0.10, t1: 0.61)
            context.fill(wellPath, with: .color(wellColor))

            // 4. Fine 5-row perspective keyboard grid
            let rowDefinitions: [(heightWeight: CGFloat, keyWeights: [CGFloat])] = [
                (0.70, [1.25, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1.15]),
                (1.00, [1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1.4]),
                (1.00, [1.35, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1.05]),
                (1.00, [1.6, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1.6]),
                (1.05, [1.0, 1.0, 1.15, 5.1, 1.15, 1.0, 2.2]),
            ]

            let uStart: CGFloat = 0.138
            let uEnd: CGFloat = 0.862
            let tStart: CGFloat = 0.135
            let tEnd: CGFloat = 0.575
            let rowGap: CGFloat = 0.025
            let colGap: CGFloat = 0.007

            let totalRowWeight = rowDefinitions.reduce(CGFloat(0)) { $0 + $1.heightWeight }
            let usableT = (tEnd - tStart) - rowGap * CGFloat(rowDefinitions.count - 1)

            var currentT = tStart
            for row in rowDefinitions {
                let rowHeight = usableT * (row.heightWeight / totalRowWeight)
                let totalKeyWeight = row.keyWeights.reduce(CGFloat(0), +)
                let usableU = (uEnd - uStart) - colGap * CGFloat(row.keyWeights.count - 1)

                var currentU = uStart
                for weight in row.keyWeights {
                    let keyWidth = usableU * (weight / totalKeyWeight)
                    let keyPath = quad(
                        u0: currentU,
                        u1: currentU + keyWidth,
                        t0: currentT,
                        t1: currentT + rowHeight
                    )
                    context.fill(keyPath, with: .color(keyColor))
                    currentU += keyWidth + colGap
                }

                currentT += rowHeight + rowGap
            }

            // 5. Wide centered Force Touch trackpad
            let trackpadPath = quad(u0: 0.34, u1: 0.66, t0: 0.67, t1: 0.93)
            context.fill(trackpadPath, with: .color(trackpadFill))
            context.stroke(trackpadPath, with: .color(trackpadStroke), lineWidth: 0.5)
        }
        .allowsHitTesting(false)
    }

    private var frontEdgeLip: some View {
        let lipShape = UnevenRoundedRectangle(
            topLeadingRadius: 0.5,
            bottomLeadingRadius: 4.5,
            bottomTrailingRadius: 4.5,
            topTrailingRadius: 0.5,
            style: .continuous
        )

        return ZStack(alignment: .top) {
            lipShape
                .fill(chassisFrontGradient)
                .overlay(
                    lipShape
                        .strokeBorder(spaceBlackEdgeStroke, lineWidth: 0.5)
                )
                .frame(width: 138, height: 5.5)

            // Crisp top anodized bevel sheen
            Rectangle()
                .fill(Color.white.opacity(0.24))
                .frame(width: 136, height: 0.5)
                .offset(y: 0.25)

            // Centered front thumb notch
            UnevenRoundedRectangle(
                topLeadingRadius: 0,
                bottomLeadingRadius: 2.2,
                bottomTrailingRadius: 2.2,
                topTrailingRadius: 0,
                style: .continuous
            )
            .fill(Color(red: 0.055, green: 0.058, blue: 0.066))
            .frame(width: 21, height: 2.3)
            .offset(y: 0.2)
        }
    }

    // MARK: - Single Space Black Palette (~#2B2C30)

    private var lidShellGradient: LinearGradient {
        LinearGradient(
            stops: [
                .init(color: Color(red: 0.235, green: 0.240, blue: 0.262), location: 0.0),
                .init(color: Color(red: 0.169, green: 0.173, blue: 0.188), location: 0.28),
                .init(color: Color(red: 0.130, green: 0.134, blue: 0.148), location: 1.0),
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    private var deckGradientColors: [Color] {
        [
            Color(red: 0.210, green: 0.215, blue: 0.235),
            Color(red: 0.169, green: 0.173, blue: 0.188),
            Color(red: 0.142, green: 0.146, blue: 0.160),
        ]
    }

    private var chassisFrontGradient: LinearGradient {
        LinearGradient(
            colors: [
                Color(red: 0.208, green: 0.213, blue: 0.232),
                Color(red: 0.169, green: 0.173, blue: 0.188),
                Color(red: 0.118, green: 0.121, blue: 0.134),
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    private var hingeGradient: LinearGradient {
        LinearGradient(
            colors: [
                Color(red: 0.075, green: 0.078, blue: 0.088),
                Color(red: 0.035, green: 0.037, blue: 0.043),
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    /// 0.5 pt light edge stroke so Space Black stays clearly separated from dark surfaces.
    private var spaceBlackEdgeStroke: Color {
        if reduceTransparency {
            return colorScheme == .dark ? Color.white.opacity(0.32) : Color.white.opacity(0.20)
        }
        return colorScheme == .dark ? Color.white.opacity(0.24) : Color.white.opacity(0.16)
    }

    private var screenGradient: LinearGradient {
        if effectiveLidOpen {
            LinearGradient(
                colors: [
                    Color.accentColor.opacity(colorScheme == .dark ? 0.80 : 0.74),
                    Color.accentColor.opacity(colorScheme == .dark ? 0.44 : 0.50),
                    Color(red: 0.10, green: 0.15, blue: 0.26),
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        } else {
            LinearGradient(
                colors: [
                    Color(red: 0.10, green: 0.105, blue: 0.12),
                    Color(red: 0.045, green: 0.048, blue: 0.056),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
    }
}


/// The closed lid seen from the same angle as the open laptop: it lies on the deck, so it has the
/// same trapezoid as the keyboard deck (narrow at the hinge, wide at the front edge).
private struct ClosedLidShape: Shape {
    let inset: CGFloat

    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.minX + inset, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX - inset, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
            path.closeSubpath()
        }
    }
}
