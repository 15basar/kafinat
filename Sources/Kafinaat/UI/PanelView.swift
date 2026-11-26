// PanelView.swift — Main menu bar popover panel and shared interaction styles
// Sahip: Neon

import AppKit
import KafinaatCore
import SwiftUI

// MARK: - Shared Motion & Interaction System (Apple Spring)

enum KafinaatMotion {
    static func press(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .snappy(duration: 0.20, extraBounce: 0.0)
    }

    static func hover(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .smooth(duration: 0.18)
    }

    static func selection(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .spring(response: 0.30, dampingFraction: 0.80)
    }

    static func expand(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .smooth(duration: 0.26)
    }

    static func lidOpen(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .spring(duration: 0.45, bounce: 0.18)
    }

    static func lid(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .spring(duration: 0.40, bounce: 0.15)
    }
}

enum KafinaatHoverHighlight: Sendable {
    case neutral
    case luminous
    case backdrop
}

struct KafinaatInteractiveButtonStyle: ButtonStyle {
    enum HighlightMode: Sendable {
        case overlay
        case background
    }

    var pressedScale: CGFloat = 0.965
    var hoverScale: CGFloat = 1.0
    var pressedOpacity: Double = 0.88
    var cornerRadius: CGFloat = 8
    var hoverHighlight: KafinaatHoverHighlight = .neutral
    var highlightMode: HighlightMode = .overlay

    func makeBody(configuration: Configuration) -> some View {
        KafinaatInteractiveButtonBody(
            configuration: configuration,
            pressedScale: pressedScale,
            hoverScale: hoverScale,
            pressedOpacity: pressedOpacity,
            cornerRadius: cornerRadius,
            hoverHighlight: hoverHighlight,
            highlightMode: highlightMode
        )
    }
}

fileprivate struct KafinaatInteractiveButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let pressedScale: CGFloat
    let hoverScale: CGFloat
    let pressedOpacity: Double
    let cornerRadius: CGFloat
    let hoverHighlight: KafinaatHoverHighlight
    let highlightMode: KafinaatInteractiveButtonStyle.HighlightMode

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    private var isActivePress: Bool {
        configuration.isPressed && isEnabled
    }

    private var isActiveHover: Bool {
        isHovered && isEnabled
    }

    private var currentScale: CGFloat {
        guard !reduceMotion else { return 1.0 }
        if isActivePress { return pressedScale }
        if isActiveHover { return hoverScale }
        return 1.0
    }

    private var currentOpacity: Double {
        isActivePress ? pressedOpacity : 1.0
    }

    private var highlightShape: RoundedRectangle {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
    }

    private var highlightFillColor: Color {
        switch hoverHighlight {
        case .neutral:
            if reduceTransparency {
                return Color(nsColor: .selectedControlColor).opacity(isActivePress ? 0.28 : 0.18)
            }
            if colorScheme == .dark {
                return Color.white.opacity(isActivePress ? 0.12 : 0.08)
            }
            return Color.black.opacity(isActivePress ? 0.08 : 0.05)

        case .luminous:
            return Color.white.opacity(isActivePress ? 0.18 : 0.13)

        case .backdrop:
            if reduceTransparency {
                return Color(nsColor: .controlBackgroundColor).opacity(isActivePress ? 0.95 : 0.75)
            }
            if colorScheme == .dark {
                return Color.white.opacity(isActivePress ? 0.08 : 0.055)
            }
            return Color.black.opacity(isActivePress ? 0.065 : 0.04)
        }
    }

    var body: some View {
        configuration.label
            .background {
                if highlightMode == .background {
                    highlightShape
                        .fill(highlightFillColor)
                        .opacity(isActiveHover || isActivePress ? 1.0 : 0.0)
                }
            }
            .overlay {
                if highlightMode == .overlay {
                    highlightShape
                        .fill(highlightFillColor)
                        .opacity(isActiveHover || isActivePress ? 1.0 : 0.0)
                        .allowsHitTesting(false)
                }
            }
            .scaleEffect(currentScale)
            .opacity(currentOpacity)
            .contentShape(highlightShape)
            .onHover { hovering in
                withAnimation(KafinaatMotion.hover(reduceMotion: reduceMotion)) {
                    isHovered = hovering
                }
            }
            .animation(KafinaatMotion.press(reduceMotion: reduceMotion), value: isActivePress)
            .animation(KafinaatMotion.hover(reduceMotion: reduceMotion), value: isActiveHover)
    }
}

// MARK: - Main Panel View

struct PanelView<Model: AppStateModel>: View {
    @Bindable private var model: Model

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var isPanelVisible = false

    init(model: Model) {
        self.model = model
    }

    private var isRunning: Bool {
        if case .running = model.sessionState {
            return true
        }
        return false
    }

    var body: some View {
        VStack(spacing: 8) {
            // 1. Space Black MacBook Pro illustration
            MacBookView(isOn: isRunning) {
                model.toggle()
            }

            // 2. Control Center style wide toggle card
            toggleCard
                .animation(KafinaatMotion.selection(reduceMotion: reduceMotion), value: isRunning)

            // Inline error line (shown below the card only when an error is present)
            if let error = model.lastError {
                errorLine(for: error)
                    .transition(
                        reduceMotion
                            ? .identity
                            : .opacity.combined(with: .scale(scale: 0.98, anchor: .top))
                    )
            }

            // 3. Three-capsule segmented duration selector + inline custom editor
            DurationCapsules(
                activeDuration: model.activeDuration,
                preparedDuration: model.preparedDuration,
                onSelect: { model.select($0) }
            )
        }
        .padding(16)
        .frame(width: 304)
        .background(panelBackground)
        .overlay(panelRimOverlay)
        .animation(KafinaatMotion.expand(reduceMotion: reduceMotion), value: model.lastError)
        .onAppear { isPanelVisible = true }
        .onDisappear { isPanelVisible = false }
    }

    // MARK: - Control Center Toggle Card

    private var toggleCard: some View {
        Button {
            if isRunning {
                model.stop()
            } else {
                model.toggle()
            }
        } label: {
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(toggleIconCircleFill)

                    if isRunning {
                        Circle()
                            .fill(
                                LinearGradient(
                                    colors: [
                                        Color.white.opacity(colorScheme == .dark ? 0.18 : 0.22),
                                        Color.clear,
                                    ],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                        Circle()
                            .strokeBorder(Color.white.opacity(0.22), lineWidth: 0.5)
                    }

                    Image(systemName: "display")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(toggleIconForeground)
                }
                .frame(width: 34, height: 34)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Display Awake")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.primary)

                    toggleCardSubtitle
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity)
            .frame(height: 56)
            .background(toggleCardBackground)
            .overlay(toggleCardBorder)
        }
        .buttonStyle(
            KafinaatInteractiveButtonStyle(
                pressedScale: 0.97,
                pressedOpacity: 0.88,
                cornerRadius: 14,
                hoverHighlight: .neutral,
                highlightMode: .overlay
            )
        )
        .help("Keyboard shortcut: ⌃⌥⌘K")
        .accessibilityLabel("Display Awake")
        .accessibilityValue(isRunning ? "On" : "Off")
        .accessibilityHint(
            isRunning
                ? "Click to turn off keeping the display awake"
                : "Click to turn on keeping the display awake"
        )
    }

    @ViewBuilder
    private var toggleCardSubtitle: some View {
        switch model.sessionState {
        case .idle:
            Text("Off")
                .font(.system(size: 11.5, weight: .regular))
                .foregroundStyle(.secondary)

        case .running(let endsAt):
            if let endsAt {
                if isPanelVisible {
                    // Countdown updates via TimelineView only while the panel is visible
                    TimelineView(.periodic(from: .now, by: 1.0)) { context in
                        Text(remainingTimeText(until: endsAt, now: context.date))
                            .font(.system(size: 11.5, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Text(remainingTimeText(until: endsAt, now: Date()))
                        .font(.system(size: 11.5, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            } else {
                Text("Indefinitely")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var toggleIconCircleFill: Color {
        if isRunning {
            return .accentColor
        }
        if reduceTransparency {
            return Color(white: colorScheme == .dark ? 0.30 : 0.82)
        }
        return colorScheme == .dark
            ? Color.white.opacity(0.14)
            : Color.black.opacity(0.10)
    }

    private var toggleIconForeground: Color {
        if isRunning {
            return .white
        }
        return colorScheme == .dark
            ? Color.white.opacity(0.78)
            : Color.black.opacity(0.62)
    }

    @ViewBuilder
    private var toggleCardBackground: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        if isRunning {
            ZStack {
                shape.fill(
                    reduceTransparency
                        ? Color(nsColor: .controlBackgroundColor)
                        : (colorScheme == .dark ? Color.white.opacity(0.04) : Color.white.opacity(0.32))
                )
                shape.fill(
                    Color.accentColor.opacity(
                        reduceTransparency
                            ? (colorScheme == .dark ? 0.22 : 0.14)
                            : (colorScheme == .dark ? 0.16 : 0.11)
                    )
                )
            }
        } else {
            shape.fill(
                reduceTransparency
                    ? Color(nsColor: .controlBackgroundColor)
                    : (colorScheme == .dark ? Color.white.opacity(0.065) : Color.black.opacity(0.045))
            )
        }
    }

    private var toggleCardBorder: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        let color: Color = {
            if isRunning {
                return Color.accentColor.opacity(colorScheme == .dark ? 0.34 : 0.26)
            }
            if reduceTransparency {
                return Color(nsColor: .separatorColor)
            }
            return colorScheme == .dark
                ? Color.white.opacity(0.10)
                : Color.black.opacity(0.08)
        }()
        return shape
            .strokeBorder(color, lineWidth: 0.75)
            .allowsHitTesting(false)
    }

    // MARK: - Inline Error Line

    private func errorLine(for error: CaffeinateError) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Image(systemName: "exclamationmark.circle.fill")
                .font(.system(size: 11, weight: .semibold))

            Text(errorMessage(for: error))
                .font(.system(size: 11, weight: .medium))
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 0)
        }
        .foregroundStyle(.red)
        .padding(.horizontal, 4)
    }

    // MARK: - Panel Surface & Rim (Reduce Transparency Compatible)

    @ViewBuilder
    private var panelBackground: some View {
        if reduceTransparency {
            Color(nsColor: .windowBackgroundColor)
        } else {
            Color.clear
        }
    }

    private var panelRimOverlay: some View {
        RoundedRectangle(cornerRadius: 14, style: .continuous)
            .strokeBorder(
                reduceTransparency
                    ? Color(nsColor: .separatorColor)
                    : (colorScheme == .dark ? Color.white.opacity(0.12) : Color.black.opacity(0.07)),
                lineWidth: 0.75
            )
            .allowsHitTesting(false)
    }
}

// MARK: - Formatting Helpers

fileprivate func remainingTimeText(until endsAt: Date, now: Date) -> String {
    let remaining = max(0, Int(endsAt.timeIntervalSince(now).rounded(.up)))
    if remaining == 0 {
        return "Ending…"
    }

    let hours = remaining / 3600
    let minutes = (remaining % 3600) / 60
    let seconds = remaining % 60

    if hours > 0 {
        if minutes > 0 {
            return "\(hours) h \(minutes) min left"
        }
        return "\(hours) h left"
    }
    if minutes > 0 {
        return "\(minutes) min \(seconds) s left"
    }
    return "\(seconds) s left"
}

fileprivate func errorMessage(for error: CaffeinateError) -> String {
    switch error {
    case .invalidCustomMinutes(let minutes):
        "Invalid duration (\(minutes) min). Must be 1–1440 min."
    case .executableMissing:
        "/usr/bin/caffeinate not found."
    case .spawnFailed(let errno):
        "Failed to start session (error \(errno))."
    }
}

// MARK: - Previews

#Preview("Idle") {
    PanelView(model: MockAppState.idle)
}

#Preview("Idle (Last: 2 h)") {
    PanelView(model: MockAppState.idleWithLastDuration)
}

#Preview("Running (Indefinite)") {
    PanelView(model: MockAppState.runningIndefinite)
}

#Preview("Running (Remaining Time)") {
    PanelView(model: MockAppState.runningWithRemainingTime)
}

#Preview("Error") {
    PanelView(model: MockAppState.error)
}
