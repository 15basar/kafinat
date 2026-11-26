import AppKit
import KafinaatCore
import SwiftUI

@MainActor
final class PanelController: NSObject, NSWindowDelegate {
    private let panel: FloatingPanel
    private let visualEffectView: NSVisualEffectView
    private let makeHostingView: @MainActor () -> NSView
    private var hostingView: NSView?
    private weak var anchorButton: NSStatusBarButton?
    private var globalClickMonitor: Any?

    var isVisible: Bool {
        panel.isVisible
    }

    init<Model: AppStateModel>(model: Model) {
        let initialRect = NSRect(x: 0, y: 0, width: 300, height: 280)
        let floatingPanel = FloatingPanel(
            contentRect: initialRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        floatingPanel.isFloatingPanel = true
        floatingPanel.level = .popUpMenu
        floatingPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        floatingPanel.isOpaque = false
        floatingPanel.backgroundColor = .clear
        floatingPanel.hasShadow = true
        floatingPanel.isMovable = false
        floatingPanel.hidesOnDeactivate = false
        floatingPanel.isReleasedWhenClosed = false

        let effectView = NSVisualEffectView(frame: initialRect)
        effectView.material = .popover
        effectView.blendingMode = .behindWindow
        effectView.state = .active
        effectView.wantsLayer = true
        effectView.layer?.cornerRadius = 14
        effectView.layer?.cornerCurve = .continuous
        effectView.layer?.masksToBounds = true

        floatingPanel.contentView = effectView

        self.panel = floatingPanel
        self.visualEffectView = effectView
        self.makeHostingView = {
            NSHostingView(rootView: PanelView(model: model))
        }

        super.init()

        floatingPanel.delegate = self
        floatingPanel.onEscape = { [weak self] in
            self?.close()
        }
    }

    func toggle(relativeTo button: NSStatusBarButton?) {
        if panel.isVisible {
            close()
        } else {
            open(relativeTo: button)
        }
    }

    func open(relativeTo button: NSStatusBarButton?) {
        anchorButton = button

        hostingView?.removeFromSuperview()
        let contentView = makeHostingView()
        contentView.translatesAutoresizingMaskIntoConstraints = false
        visualEffectView.addSubview(contentView)
        NSLayoutConstraint.activate([
            contentView.leadingAnchor.constraint(equalTo: visualEffectView.leadingAnchor),
            contentView.trailingAnchor.constraint(equalTo: visualEffectView.trailingAnchor),
            contentView.topAnchor.constraint(equalTo: visualEffectView.topAnchor),
            contentView.bottomAnchor.constraint(equalTo: visualEffectView.bottomAnchor),
        ])
        hostingView = contentView

        visualEffectView.layoutSubtreeIfNeeded()
        let fitting = contentView.fittingSize
        let width = fitting.width > 10 ? fitting.width : 300
        let height = fitting.height > 10 ? fitting.height : 280
        let panelSize = NSSize(width: width, height: height)

        let origin = calculateOrigin(for: panelSize, relativeTo: button)
        panel.anchorTopY = nil
        panel.setFrame(NSRect(origin: origin, size: panelSize), display: true)
        panel.anchorTopY = origin.y + panelSize.height

        installDismissMonitors()

        NSApp.activate()
        panel.makeKeyAndOrderFront(nil)
        panel.invalidateShadow()
    }

    func close() {
        removeDismissMonitors()
        panel.anchorTopY = nil

        if panel.isVisible {
            panel.orderOut(nil)
        }

        hostingView?.removeFromSuperview()
        hostingView = nil
        anchorButton = nil
    }

    func windowDidResignKey(_ notification: Notification) {
        guard panel.isVisible else { return }
        if let statusWindowFrame = anchorButton?.window?.frame,
           statusWindowFrame.contains(NSEvent.mouseLocation)
        {
            return
        }
        close()
    }

    @objc private func handleAppDidResignActive(_ notification: Notification) {
        close()
    }

    private func handleOutsideMouseDown() {
        guard panel.isVisible else { return }
        let mouseLocation = NSEvent.mouseLocation
        if panel.frame.contains(mouseLocation) {
            return
        }
        if let statusWindowFrame = anchorButton?.window?.frame,
           statusWindowFrame.contains(mouseLocation)
        {
            return
        }
        close()
    }

    private func installDismissMonitors() {
        removeDismissMonitors()

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleAppDidResignActive(_:)),
            name: NSApplication.didResignActiveNotification,
            object: nil
        )

        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown]
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleOutsideMouseDown()
            }
        }
    }

    private func removeDismissMonitors() {
        NotificationCenter.default.removeObserver(
            self,
            name: NSApplication.didResignActiveNotification,
            object: nil
        )

        if let globalClickMonitor {
            NSEvent.removeMonitor(globalClickMonitor)
            self.globalClickMonitor = nil
        }
    }

    private func calculateOrigin(for size: NSSize, relativeTo button: NSStatusBarButton?) -> NSPoint {
        if let button, let buttonWindow = button.window {
            let rectInWindow = button.convert(button.bounds, to: nil)
            let screenRect = buttonWindow.convertToScreen(rectInWindow)
            let screen = buttonWindow.screen ?? NSScreen.main ?? NSScreen.screens.first

            var x = round(screenRect.midX - size.width / 2)
            var y = round(screenRect.minY - size.height - 6)

            if let visibleFrame = screen?.visibleFrame {
                x = min(max(x, visibleFrame.minX + 8), visibleFrame.maxX - size.width - 8)
                y = max(y, visibleFrame.minY + 8)
            }

            return NSPoint(x: x, y: y)
        }

        if let visibleFrame = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame {
            let x = round(visibleFrame.maxX - size.width - 16)
            let y = round(visibleFrame.maxY - size.height - 8)
            return NSPoint(x: x, y: y)
        }

        return .zero
    }
}

fileprivate final class FloatingPanel: NSPanel {
    var anchorTopY: CGFloat?
    var onEscape: (@MainActor () -> Void)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) {
        onEscape?()
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 {
            cancelOperation(nil)
        } else {
            super.keyDown(with: event)
        }
    }

    override func setFrame(_ frameRect: NSRect, display flag: Bool) {
        var adjusted = frameRect
        if let anchorTopY, abs(adjusted.height - frame.height) > 0.5 {
            adjusted.origin.y = anchorTopY - adjusted.height
        }
        super.setFrame(adjusted, display: flag)
    }
}
