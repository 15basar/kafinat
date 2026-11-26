// AppState.swift — Çekirdek ↔ arayüz bağı (Dalga 2)
// Sahip: Opus. Sözleşme: CONTRACTS.md §8.

import Foundation
import KafinaatCore
import Observation

/// `CaffeinateControlling` ve `PreferencesStoring`'i arayüzün gördüğü
/// `AppStateModel`'e bağlayan gerçek model.
///
/// Kurallar (CONTRACTS.md §8, BRIEF.md "Kararlar"):
/// - Aktif kapsüle tekrar tıklamak durdurur; başka kapsül yeniden başlatır.
/// - Hatırlanan süre yalnızca `preparedDuration` olarak vurgulanır, otomatik başlatılmaz.
/// - Kısayol: çalışıyorsa durdurur; değilse hatırlanan süre, yoksa süresiz.
/// - `start` hatası `lastError`'a yansır (arayüz satır içi gösterir); başarılı
///   başlatma/durdurma `lastError`'ı temizler.
@Observable
@MainActor
final class AppState: AppStateModel {
    @ObservationIgnored private let controller: any CaffeinateControlling
    @ObservationIgnored private let preferences: any PreferencesStoring

    private(set) var sessionState: SessionState
    private(set) var activeDuration: SessionDuration?
    private(set) var preparedDuration: SessionDuration?
    private(set) var lastError: CaffeinateError?

    private var storedRememberLastDuration: Bool

    var rememberLastDuration: Bool {
        get { storedRememberLastDuration }
        set {
            guard newValue != storedRememberLastDuration else { return }
            storedRememberLastDuration = newValue
            preferences.rememberLastDuration = newValue
            if newValue {
                // Tik çalışan bir oturum sırasında açıldıysa o süreyi hemen hatırla.
                if let activeDuration {
                    preferences.lastDuration = activeDuration
                }
                preparedDuration = preferences.lastDuration
            } else {
                // Preferences kayıtlı süreyi siler; vurgu da kalkar.
                preparedDuration = nil
            }
        }
    }

    init(controller: any CaffeinateControlling, preferences: any PreferencesStoring) {
        self.controller = controller
        self.preferences = preferences
        self.sessionState = controller.state
        self.activeDuration = nil
        self.storedRememberLastDuration = preferences.rememberLastDuration
        // Yalnızca vurgu: burada kesinlikle `start` çağrılmaz.
        self.preparedDuration = preferences.lastDuration
        self.lastError = nil

        controller.onChange = { [weak self] newState in
            self?.handleControllerChange(newState)
        }
    }

    // MARK: - AppStateModel

    func select(_ duration: SessionDuration) {
        if isRunning, duration == activeDuration {
            stop()
            return
        }

        do {
            try controller.start(duration)
        } catch {
            // Geçersiz özel süre: denetleyici durumu değiştirmez (çalışan oturum sürer).
            // Spawn hatası: denetleyici `.idle` olur ve `onChange(.idle)` gelmiştir.
            syncStateFromController()
            if !isRunning {
                activeDuration = nil
            }
            lastError = error
            return
        }

        syncStateFromController()
        activeDuration = duration
        lastError = nil
        if storedRememberLastDuration {
            preferences.lastDuration = duration
            preparedDuration = preferences.lastDuration
        }
    }

    func toggle() {
        if isRunning {
            stop()
        } else {
            select(preferences.lastDuration ?? .indefinite)
        }
    }

    func stop() {
        controller.stop()
        syncStateFromController()
        activeDuration = nil
        lastError = nil
    }

    // MARK: - Yardımcılar

    private var isRunning: Bool {
        if case .running = controller.state { return true }
        return false
    }

    /// Denetleyiciden gelen her bildirim (eşzamanlı ya da kendiliğinden bitiş).
    private func handleControllerChange(_ newState: SessionState) {
        if sessionState != newState {
            sessionState = newState
        }
        if newState == .idle, activeDuration != nil {
            // `-t` doldu ya da süreç dışarıdan öldü.
            activeDuration = nil
        }
    }

    /// `onChange` zaten çağrılmış olmalı; yine de gerçeği savunmacı biçimde eşitle.
    private func syncStateFromController() {
        let current = controller.state
        if sessionState != current {
            sessionState = current
        }
    }
}
