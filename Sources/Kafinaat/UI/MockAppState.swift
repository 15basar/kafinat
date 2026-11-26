// MockAppState.swift — Mock model for SwiftUI previews and standalone UI development
// Sahip: Neon

import Foundation
import KafinaatCore
import Observation

@Observable
@MainActor
final class MockAppState: AppStateModel {
    var sessionState: SessionState
    var activeDuration: SessionDuration?
    var preparedDuration: SessionDuration?
    var rememberLastDuration: Bool {
        didSet {
            if rememberLastDuration {
                if let activeDuration {
                    preparedDuration = activeDuration
                }
            } else {
                preparedDuration = nil
            }
        }
    }
    var lastError: CaffeinateError?

    init(
        sessionState: SessionState = .idle,
        activeDuration: SessionDuration? = nil,
        preparedDuration: SessionDuration? = nil,
        rememberLastDuration: Bool = false,
        lastError: CaffeinateError? = nil
    ) {
        self.sessionState = sessionState
        self.activeDuration = activeDuration
        self.preparedDuration = preparedDuration
        self.rememberLastDuration = rememberLastDuration
        self.lastError = lastError
    }

    func select(_ duration: SessionDuration) {
        if case .running = sessionState, duration == activeDuration {
            stop()
            return
        }

        if case .custom(let minutes) = duration,
           !SessionDuration.customMinutesRange.contains(minutes)
        {
            lastError = .invalidCustomMinutes(minutes)
            return
        }

        let endsAt = Self.computeEndsAt(for: duration)
        sessionState = .running(endsAt: endsAt)
        activeDuration = duration
        lastError = nil

        if rememberLastDuration {
            preparedDuration = duration
        }
    }

    func toggle() {
        switch sessionState {
        case .running:
            stop()
        case .idle:
            select(preparedDuration ?? .indefinite)
        }
    }

    func stop() {
        sessionState = .idle
        activeDuration = nil
        lastError = nil
    }

    // MARK: - Preview Presets

    static var idle: MockAppState {
        MockAppState()
    }

    static var idleWithLastDuration: MockAppState {
        MockAppState(
            sessionState: .idle,
            activeDuration: nil,
            preparedDuration: .hours2,
            rememberLastDuration: true
        )
    }

    static var runningIndefinite: MockAppState {
        MockAppState(
            sessionState: .running(endsAt: nil),
            activeDuration: .indefinite,
            preparedDuration: .custom(minutes: 90),
            rememberLastDuration: true
        )
    }

    static var runningWithRemainingTime: MockAppState {
        MockAppState(
            sessionState: .running(endsAt: Date().addingTimeInterval(4320)),
            activeDuration: .hours2,
            preparedDuration: .hours2,
            rememberLastDuration: true
        )
    }

    static var error: MockAppState {
        MockAppState(
            sessionState: .idle,
            activeDuration: nil,
            preparedDuration: .custom(minutes: 90),
            rememberLastDuration: true,
            lastError: .executableMissing
        )
    }

    private static func computeEndsAt(for duration: SessionDuration) -> Date? {
        switch duration {
        case .minutes30:
            Date().addingTimeInterval(30 * 60)
        case .hour1:
            Date().addingTimeInterval(60 * 60)
        case .hours2:
            Date().addingTimeInterval(120 * 60)
        case .hours4:
            Date().addingTimeInterval(240 * 60)
        case .indefinite:
            nil
        case .custom(let minutes):
            Date().addingTimeInterval(Double(minutes) * 60)
        }
    }
}
