import AppKit

@MainActor
final class StatusItemController: NSObject {
    private let statusItem: NSStatusItem
    private let onTogglePanel: @MainActor () -> Void
    private let onClosePanel: @MainActor () -> Void
    private let onQuit: @MainActor () -> Void
    private let isRememberOn: @MainActor () -> Bool
    private let onToggleRemember: @MainActor () -> Void
    private let rememberItem = NSMenuItem()
    private let quitMenu: NSMenu
    private var isRunning: Bool = false

    var statusButton: NSStatusBarButton? {
        statusItem.button
    }

    init(
        onTogglePanel: @escaping @MainActor () -> Void,
        onClosePanel: @escaping @MainActor () -> Void,
        isRememberOn: @escaping @MainActor () -> Bool,
        onToggleRemember: @escaping @MainActor () -> Void,
        onQuit: @escaping @MainActor () -> Void
    ) {
        self.isRememberOn = isRememberOn
        self.onToggleRemember = onToggleRemember
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        self.onTogglePanel = onTogglePanel
        self.onClosePanel = onClosePanel
        self.onQuit = onQuit
        self.quitMenu = NSMenu()
        super.init()

        rememberItem.title = "Remember Last Duration"
        rememberItem.action = #selector(handleRememberMenuItem(_:))
        rememberItem.target = self
        quitMenu.addItem(rememberItem)
        quitMenu.addItem(.separator())

        let quitItem = NSMenuItem(
            title: "Quit",
            action: #selector(handleQuitMenuItem(_:)),
            keyEquivalent: "q"
        )
        quitItem.target = self
        quitMenu.addItem(quitItem)

        if let button = statusItem.button {
            button.image = StatusIconRenderer.image(isOn: false)
            button.imagePosition = .imageOnly
            button.toolTip = "Kafinat"
            button.target = self
            button.action = #selector(handleStatusBarClick(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
    }

    func updateState(isRunning newIsRunning: Bool) {
        guard newIsRunning != isRunning else { return }
        isRunning = newIsRunning
        if let button = statusItem.button {
            StatusIconRenderer.animateTransition(on: button, toOn: newIsRunning)
        }
    }

    @objc private func handleStatusBarClick(_ sender: NSStatusBarButton) {
        guard let event = NSApp.currentEvent else {
            onTogglePanel()
            return
        }

        let isRightClick = event.type == .rightMouseUp
            || (event.type == .leftMouseUp && event.modifierFlags.contains(.control))

        if isRightClick {
            onClosePanel()
            rememberItem.state = isRememberOn() ? .on : .off
            statusItem.menu = quitMenu
            sender.performClick(nil)
            statusItem.menu = nil
        } else {
            onTogglePanel()
        }
    }

    @objc private func handleRememberMenuItem(_ sender: NSMenuItem) {
        onToggleRemember()
    }

    @objc private func handleQuitMenuItem(_ sender: NSMenuItem) {
        onQuit()
    }
}
