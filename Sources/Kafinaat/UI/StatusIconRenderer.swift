// StatusIconRenderer.swift — Menü çubuğu için durağan template MacBook ikonu ve tek seferlik geçiş
// Sahip: Neon

import AppKit

@MainActor
enum StatusIconRenderer {
    private static let iconSize = NSSize(width: 22, height: 18)
    private static let transitionFrames = 10
    private static let frameIntervalNanoseconds: UInt64 = 28_000_000 // ~0.28 sn toplam (≤ 0.4 sn)
    private static var transitionTask: Task<Void, Never>?

    /// Menü çubuğu için durağan, template `NSImage` döndürür.
    static func image(isOn: Bool) -> NSImage {
        renderImage(openProgress: isOn ? 1.0 : 0.0)
    }

    /// Açık/kapalı geçişinde tek seferlik, ≤ 0,4 sn süren kapak hareketi oynatır ve durur.
    /// Reduce Motion açıksa animasyon atlanır, son durum hemen uygulanır.
    static func animateTransition(on button: NSStatusBarButton, toOn: Bool) {
        transitionTask?.cancel()
        transitionTask = nil

        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            button.image = image(isOn: toOn)
            return
        }

        let startProgress: CGFloat = toOn ? 0.0 : 1.0
        let endProgress: CGFloat = toOn ? 1.0 : 0.0
        let totalFrames = transitionFrames
        let interval = frameIntervalNanoseconds

        transitionTask = Task { @MainActor [weak button] in
            for step in 1...totalFrames {
                if Task.isCancelled { return }
                guard let button else { return }

                let t = CGFloat(step) / CGFloat(totalFrames)
                // Yumuşak ease-out kübik eğri
                let eased = 1.0 - pow(1.0 - t, 3.0)
                let progress = startProgress + (endProgress - startProgress) * eased
                button.image = renderImage(openProgress: progress)

                if step < totalFrames {
                    try? await Task.sleep(nanoseconds: interval)
                }
            }

            if !Task.isCancelled, let button {
                button.image = image(isOn: toOn)
            }
            transitionTask = nil
        }
    }

    // MARK: - Vektör Çizim

    private static func renderImage(openProgress: CGFloat) -> NSImage {
        let clamped = min(max(openProgress, 0.0), 1.0)
        let size = iconSize
        let img = NSImage(size: size, flipped: false) { rect in
            Self.drawMacBook(in: rect, openProgress: clamped)
            return true
        }
        img.isTemplate = true
        return img
    }

    /// Menü çubuğu template ikonu olarak MacBook silüeti çizer (`openProgress`: 0 = kapalı, 1 = açık).
    private nonisolated static func drawMacBook(in rect: NSRect, openProgress: CGFloat) {
        NSColor.black.setStroke()
        NSColor.black.setFill()

        let midX = rect.midX

        // Alt gövde (klavye tabanı): her durumda sabit, geniş ve ince şerit
        let baseWidth: CGFloat = 19.0
        let baseHeight: CGFloat = 2.2
        let baseY: CGFloat = 3.0
        let baseRect = NSRect(
            x: midX - baseWidth / 2.0,
            y: baseY,
            width: baseWidth,
            height: baseHeight
        )
        let basePath = NSBezierPath(roundedRect: baseRect, xRadius: 1.0, yRadius: 1.0)
        basePath.fill()

        // Kapak yüksekliği: kapalıyken ince bir çizgi (1.4 pt), açıkken tam ekran (9.6 pt)
        let closedLidHeight: CGFloat = 1.4
        let openLidHeight: CGFloat = 9.6
        let lidHeight = closedLidHeight + (openLidHeight - closedLidHeight) * openProgress

        // Kapak genişliği: kapalıyken tabana yakın, açıkken ekran oranında
        let closedLidWidth: CGFloat = 16.4
        let openLidWidth: CGFloat = 14.8
        let lidWidth = closedLidWidth + (openLidWidth - closedLidWidth) * openProgress

        // Menteşe boşluğu
        let hingeGap: CGFloat = 0.8 + 0.4 * openProgress
        let lidY = baseY + baseHeight + hingeGap

        let lidRect = NSRect(
            x: midX - lidWidth / 2.0,
            y: lidY,
            width: lidWidth,
            height: lidHeight
        )

        if openProgress < 0.18 {
            // Kapalı konum: ince dolu kapak çubuğu
            let closedPath = NSBezierPath(roundedRect: lidRect, xRadius: 0.7, yRadius: 0.7)
            closedPath.fill()
        } else {
            // Open / opening: solid screen with a knocked-out notch (reads clearly at menu bar size)
            let path = NSBezierPath(roundedRect: lidRect, xRadius: 1.9, yRadius: 1.9)
            if openProgress > 0.50 {
                let notchScale = min(max((openProgress - 0.50) / 0.50, 0.0), 1.0)
                let notchWidth: CGFloat = 4.2
                let notchHeight: CGFloat = 1.5 * notchScale
                let notchRect = NSRect(
                    x: midX - notchWidth / 2.0,
                    y: lidRect.maxY - notchHeight,
                    width: notchWidth,
                    height: notchHeight
                )
                path.append(NSBezierPath(roundedRect: notchRect, xRadius: 0.6, yRadius: 0.6))
                path.windingRule = .evenOdd
            }
            path.fill()
        }
    }
}
