// DurationCapsules.swift — Segmented 3-capsule duration selector with inline custom editor
// Sahip: Neon

import AppKit
import KafinaatCore
import SwiftUI

fileprivate enum CapsuleSegment: Hashable {
    case indefinite
    case last
    case custom
}

struct DurationCapsules: View {
    let activeDuration: SessionDuration?
    let preparedDuration: SessionDuration?
    let onSelect: (SessionDuration) -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Namespace private var selectionNamespace

    @State private var isEditingCustom = false

    /// Shown only when a non-indefinite remembered duration exists.
    private var lastDuration: SessionDuration? {
        guard let preparedDuration, preparedDuration != .indefinite else {
            return nil
        }
        return preparedDuration
    }

    /// Maps the currently running duration to whichever capsule represents it.
    private var selectedSegment: CapsuleSegment? {
        guard let activeDuration else { return nil }
        if activeDuration == .indefinite {
            return .indefinite
        }
        if let lastDuration, activeDuration == lastDuration {
            return .last
        }
        if case .custom = activeDuration {
            return .custom
        }
        return nil
    }

    private var initialCustomMinutes: Int? {
        if case .custom(let minutes) = activeDuration {
            return minutes
        }
        if case .custom(let minutes) = preparedDuration {
            return minutes
        }
        return nil
    }

    private var selectionAnimation: Animation? {
        KafinaatMotion.selection(reduceMotion: reduceMotion)
    }

    private var expandAnimation: Animation? {
        KafinaatMotion.expand(reduceMotion: reduceMotion)
    }

    private var rowTransition: AnyTransition {
        reduceMotion
            ? .identity
            : .opacity.combined(with: .scale(scale: 0.97, anchor: .center))
    }

    var body: some View {
        ZStack {
            if isEditingCustom {
                CustomDurationField(
                    initialMinutes: initialCustomMinutes,
                    onSubmit: { duration in
                        withAnimation(expandAnimation) {
                            isEditingCustom = false
                        }
                        onSelect(duration)
                    },
                    onCancel: {
                        withAnimation(expandAnimation) {
                            isEditingCustom = false
                        }
                    }
                )
                .transition(rowTransition)
            } else {
                segmentedRow
                    .transition(rowTransition)
            }
        }
        .animation(expandAnimation, value: isEditingCustom)
        .onDisappear {
            isEditingCustom = false
        }
    }

    // MARK: - Segmented Capsule Track

    private var segmentedRow: some View {
        HStack(spacing: 2) {
            DurationCapsuleButton(
                title: "Indefinite",
                accessibilityLabelText: "Indefinite",
                isActive: selectedSegment == .indefinite,
                isPrepared: false,
                onTap: { onSelect(.indefinite) }
            )
            .matchedGeometryEffect(id: CapsuleSegment.indefinite, in: selectionNamespace, isSource: true)

            if let last = lastDuration {
                DurationCapsuleButton(
                    title: shortLabel(for: last),
                    accessibilityLabelText: accessibilityName(for: last),
                    isActive: selectedSegment == .last,
                    isPrepared: activeDuration == nil,
                    onTap: { onSelect(last) }
                )
                .matchedGeometryEffect(id: CapsuleSegment.last, in: selectionNamespace, isSource: true)
            }

            DurationCapsuleButton(
                title: "Custom…",
                accessibilityLabelText: "Custom duration",
                isActive: selectedSegment == .custom,
                isPrepared: false,
                onTap: {
                    withAnimation(expandAnimation) {
                        isEditingCustom = true
                    }
                }
            )
            .matchedGeometryEffect(id: CapsuleSegment.custom, in: selectionNamespace, isSource: true)
        }
        .background {
            ZStack {
                Color.clear
                if let selected = selectedSegment {
                    activeSelectionPill
                        .matchedGeometryEffect(id: selected, in: selectionNamespace, isSource: false)
                        .transition(
                            reduceMotion
                                ? .identity
                                : .opacity.combined(with: .scale(scale: 0.94))
                        )
                }
            }
        }
        .padding(3)
        .background(trackBackground)
        .overlay(trackBorder)
        .animation(selectionAnimation, value: selectedSegment)
        .animation(selectionAnimation, value: lastDuration)
    }

    // MARK: - Sliding Selection Pill

    private var activeSelectionPill: some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        return shape
            .fill(Color.accentColor)
            .overlay(
                shape.fill(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(colorScheme == .dark ? 0.18 : 0.22),
                            Color.clear,
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
            )
            .overlay(
                shape.strokeBorder(
                    Color.white.opacity(colorScheme == .dark ? 0.24 : 0.20),
                    lineWidth: 0.75
                )
            )
            .shadow(
                color: reduceTransparency
                    ? Color.black.opacity(0.14)
                    : Color.accentColor.opacity(colorScheme == .dark ? 0.34 : 0.24),
                radius: reduceTransparency ? 2 : 6,
                y: reduceTransparency ? 1 : 2
            )
            .allowsHitTesting(false)
    }

    // MARK: - Segmented Track Surface

    private var trackBackground: some View {
        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
        if reduceTransparency {
            return shape.fill(Color(nsColor: .controlBackgroundColor))
        }
        return shape.fill(
            colorScheme == .dark
                ? Color.white.opacity(0.06)
                : Color.black.opacity(0.045)
        )
    }

    private var trackBorder: some View {
        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
        let color: Color
        if reduceTransparency {
            color = Color(nsColor: .separatorColor)
        } else {
            color = colorScheme == .dark
                ? Color.white.opacity(0.10)
                : Color.black.opacity(0.07)
        }
        return shape
            .strokeBorder(color, lineWidth: 0.75)
            .allowsHitTesting(false)
    }
}

// MARK: - Single Capsule Button

fileprivate struct DurationCapsuleButton: View {
    let title: String
    let accessibilityLabelText: String
    let isActive: Bool
    let isPrepared: Bool
    let onTap: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private var selectionAnimation: Animation? {
        KafinaatMotion.selection(reduceMotion: reduceMotion)
    }

    var body: some View {
        Button(action: onTap) {
            Text(title)
                .font(.system(size: 12, weight: isActive ? .semibold : .medium))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .padding(.horizontal, 6)
                .foregroundStyle(foregroundColor)
                .frame(maxWidth: .infinity)
                .frame(height: 32)
                .background(preparedBackground)
                .overlay(preparedBorder)
        }
        .buttonStyle(
            KafinaatInteractiveButtonStyle(
                pressedScale: 0.96,
                pressedOpacity: 0.88,
                cornerRadius: 8,
                hoverHighlight: isActive ? .luminous : .neutral,
                highlightMode: .overlay
            )
        )
        .animation(selectionAnimation, value: isActive)
        .animation(selectionAnimation, value: isPrepared)
        .accessibilityLabel(accessibilityLabelText)
        .accessibilityValue(isActive ? "Active" : (isPrepared ? "Remembered" : ""))
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }

    @ViewBuilder
    private var preparedBackground: some View {
        if isPrepared && !isActive {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(
                    Color.accentColor.opacity(
                        reduceTransparency
                            ? (colorScheme == .dark ? 0.20 : 0.14)
                            : (colorScheme == .dark ? 0.14 : 0.09)
                    )
                )
        }
    }

    @ViewBuilder
    private var preparedBorder: some View {
        if isPrepared && !isActive {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(
                    Color.accentColor.opacity(colorScheme == .dark ? 0.45 : 0.36),
                    lineWidth: 0.75
                )
        }
    }

    private var foregroundColor: Color {
        if isActive {
            return .white
        }
        if isPrepared {
            return .accentColor
        }
        return .primary
    }
}

// MARK: - Short Labels

fileprivate func shortLabel(for duration: SessionDuration) -> String {
    switch duration {
    case .minutes30:
        "30 min"
    case .hour1:
        "1 h"
    case .hours2:
        "2 h"
    case .hours4:
        "4 h"
    case .indefinite:
        "Indefinite"
    case .custom(let minutes):
        "\(minutes) min"
    }
}

fileprivate func accessibilityName(for duration: SessionDuration) -> String {
    switch duration {
    case .minutes30:
        "30 minutes"
    case .hour1:
        "1 hour"
    case .hours2:
        "2 hours"
    case .hours4:
        "4 hours"
    case .indefinite:
        "Indefinite"
    case .custom(let minutes):
        minutes == 1 ? "1 minute" : "\(minutes) minutes"
    }
}
