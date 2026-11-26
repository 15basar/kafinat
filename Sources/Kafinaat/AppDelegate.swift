import AppKit
import KafinaatCore
import Observation

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var controller: (any CaffeinateControlling)?
    private var preferences: (any PreferencesStoring)?
    private var appState: AppState?
    private var panelController: PanelController?
    private var statusItemController: StatusItemController?
    private var hotKey: HotKey?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let caffeinateController = CaffeinateController()
        let prefs = Preferences()
        let state = AppState(controller: caffeinateController, preferences: prefs)

        self.controller = caffeinateController
        self.preferences = prefs
        self.appState = state

        let statusController = StatusItemController(
            onTogglePanel: { [weak self] in
                guard let self, let panel = self.ensurePanel() else { return }
                panel.toggle(relativeTo: self.statusItemController?.statusButton)
            },
            onClosePanel: { [weak self] in
                self?.panelController?.close()
            },
            isRememberOn: { [weak self] in
                self?.appState?.rememberLastDuration ?? true
            },
            onToggleRemember: { [weak self] in
                guard let state = self?.appState else { return }
                state.rememberLastDuration.toggle()
            },
            onQuit: { [weak self] in
                guard let self else { return }
                self.panelController?.close()
                self.appState?.stop()
                self.controller?.stop()
                NSApp.terminate(nil)
            }
        )
        self.statusItemController = statusController

        self.hotKey = HotKey { [weak self] in
            self?.appState?.toggle()
        }

        observeSessionState()
    }

    /// Panel ilk tıklamaya kadar oluşturulmaz (boşta RAM için).
    private func ensurePanel() -> PanelController? {
        if let panelController { return panelController }
        guard let appState else { return nil }
        let panel = PanelController(model: appState)
        panelController = panel
        return panel
    }

    func applicationWillTerminate(_ notification: Notification) {
        panelController?.close()
        appState?.stop()
        controller?.stop()
    }

    private func observeSessionState() {
        guard let appState else { return }
        let currentState = withObservationTracking {
            appState.sessionState
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                self?.observeSessionState()
            }
        }

        let isRunning: Bool
        if case .running = currentState {
            isRunning = true
        } else {
            isRunning = false
        }
        statusItemController?.updateState(isRunning: isRunning)
    }
}
