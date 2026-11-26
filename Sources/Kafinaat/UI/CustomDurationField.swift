// CustomDurationField.swift — Inline custom duration input (1–1440 minutes)
// Sahip: Neon

import AppKit
import KafinaatCore
import SwiftUI

struct CustomDurationField: View {
    let initialMinutes: Int?
    let onSubmit: (SessionDuration) -> Void
    let onCancel: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @State private var inputText: String
    @State private var validationMessage: String?
    @FocusState private var isTextFieldFocused: Bool

    init(
        initialMinutes: Int? = nil,
        onSubmit: @escaping (SessionDuration) -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.initialMinutes = initialMinutes
        self.onSubmit = onSubmit
        self.onCancel = onCancel
        self._inputText = State(initialValue: initialMinutes.map(String.init) ?? "")
    }

    private var parsedValidMinutes: Int? {
        let trimmed = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let value = Int(trimmed), SessionDuration.customMinutesRange.contains(value) else {
            return nil
        }
        return value
    }

    private var expandAnimation: Animation? {
        KafinaatMotion.expand(reduceMotion: reduceMotion)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                HStack(spacing: 6) {
                    TextField("1–1440", text: $inputText)
                        .textFieldStyle(.plain)
                        .focusEffectDisabled()
                        .font(.system(size: 12, weight: .medium))
                        .monospacedDigit()
                        .focused($isTextFieldFocused)
                        .onSubmit(submit)
                        .onExitCommand(perform: cancel)
                        .onKeyPress(.escape) {
                            MainActor.assumeIsolated {
                                cancel()
                            }
                            return .handled
                        }
                        .onChange(of: inputText) { _, newValue in
                            if newValue.isEmpty || parsedValidMinutes != nil {
                                validationMessage = nil
                            }
                        }

                    Text("min")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 10)
                .frame(height: 32)
                .background(fieldBackground)
                .overlay(fieldFocusRing)
                .animation(KafinaatMotion.hover(reduceMotion: reduceMotion), value: isTextFieldFocused)
                .animation(KafinaatMotion.hover(reduceMotion: reduceMotion), value: validationMessage != nil)

                Button(action: submit) {
                    Text("Start")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .frame(height: 32)
                        .background(startButtonBackground)
                        .overlay(startButtonBorder)
                }
                .buttonStyle(
                    KafinaatInteractiveButtonStyle(
                        pressedScale: 0.96,
                        pressedOpacity: 0.88,
                        cornerRadius: 8,
                        hoverHighlight: .luminous,
                        highlightMode: .overlay
                    )
                )
                .disabled(parsedValidMinutes == nil)
                .animation(KafinaatMotion.hover(reduceMotion: reduceMotion), value: parsedValidMinutes != nil)
                .accessibilityLabel("Start custom duration")

                Button(action: cancel) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 32, height: 32)
                        .background(cancelButtonBackground)
                        .overlay(cancelButtonBorder)
                }
                .buttonStyle(
                    KafinaatInteractiveButtonStyle(
                        pressedScale: 0.96,
                        pressedOpacity: 0.88,
                        cornerRadius: 8,
                        hoverHighlight: .neutral,
                        highlightMode: .overlay
                    )
                )
                .keyboardShortcut(.cancelAction)
                .accessibilityLabel("Cancel")
            }
            .padding(3)
            .background(trackBackground)
            .overlay(trackBorder)

            if let validationMessage {
                Text(validationMessage)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.red)
                    .padding(.horizontal, 4)
                    .transition(
                        reduceMotion
                            ? .identity
                            : .opacity.combined(with: .scale(scale: 0.98, anchor: .top))
                    )
            }
        }
        .animation(expandAnimation, value: validationMessage != nil)
        .onAppear {
            isTextFieldFocused = true
        }
    }

    // MARK: - Actions

    private func cancel() {
        isTextFieldFocused = false
        validationMessage = nil
        onCancel()
    }

    private func submit() {
        guard let minutes = parsedValidMinutes else {
            withAnimation(expandAnimation) {
                validationMessage = "Enter a duration between 1 and 1440 min."
            }
            return
        }
        isTextFieldFocused = false
        validationMessage = nil
        onSubmit(.custom(minutes: minutes))
    }

    // MARK: - Surfaces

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

    private var fieldBackground: some View {
        RoundedRectangle(cornerRadius: 8, style: .continuous)
            .fill(
                reduceTransparency
                    ? Color(nsColor: .textBackgroundColor)
                    : (colorScheme == .dark ? Color.white.opacity(0.08) : Color.white.opacity(0.65))
            )
    }

    @ViewBuilder
    private var fieldFocusRing: some View {
        let hasError = validationMessage != nil
        let isFocused = isTextFieldFocused
        let innerColor: Color = {
            if hasError {
                return Color.red.opacity(0.85)
            }
            if isFocused {
                return Color.accentColor.opacity(0.85)
            }
            if reduceTransparency {
                return Color(nsColor: .separatorColor)
            }
            return colorScheme == .dark ? Color.white.opacity(0.14) : Color.black.opacity(0.10)
        }()

        RoundedRectangle(cornerRadius: 8, style: .continuous)
            .strokeBorder(innerColor, lineWidth: (isFocused || hasError) ? 1.25 : 0.75)
            .allowsHitTesting(false)
    }

    private var startButtonBackground: some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        let isValid = parsedValidMinutes != nil
        return shape
            .fill(isValid ? Color.accentColor : Color.accentColor.opacity(colorScheme == .dark ? 0.34 : 0.40))
            .overlay(
                shape.fill(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(isValid ? 0.16 : 0.0),
                            Color.clear,
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
            )
    }

    private var startButtonBorder: some View {
        let isValid = parsedValidMinutes != nil
        return RoundedRectangle(cornerRadius: 8, style: .continuous)
            .strokeBorder(
                Color.white.opacity(isValid ? 0.22 : 0.08),
                lineWidth: 0.75
            )
    }

    private var cancelButtonBackground: some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        if reduceTransparency {
            return shape.fill(Color(nsColor: .controlBackgroundColor))
        }
        return shape.fill(
            colorScheme == .dark
                ? Color.white.opacity(0.06)
                : Color.black.opacity(0.04)
        )
    }

    private var cancelButtonBorder: some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        let color: Color = reduceTransparency
            ? Color(nsColor: .separatorColor)
            : (colorScheme == .dark ? Color.white.opacity(0.10) : Color.black.opacity(0.08))
        return shape.strokeBorder(color, lineWidth: 0.75)
    }
}
