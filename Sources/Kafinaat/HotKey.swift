import Carbon
import Foundation

@MainActor
final class HotKey {
    private let registration: HotKeyRegistration

    init(handler: @escaping @MainActor () -> Void) {
        let box = HandlerBox(handler: handler)
        self.registration = HotKeyRegistration(box: box)
    }
}

@MainActor
fileprivate final class HandlerBox {
    let handler: @MainActor () -> Void

    init(handler: @escaping @MainActor () -> Void) {
        self.handler = handler
    }
}

fileprivate final class HotKeyRegistration: @unchecked Sendable {
    private static let signature: OSType = 0x4B41_464E // 'KAFN'
    private static let hotKeyIDValue: UInt32 = 1

    fileprivate let box: HandlerBox
    private var hotKeyRef: EventHotKeyRef?
    private var eventHandlerRef: EventHandlerRef?

    init(box: HandlerBox) {
        self.box = box

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        let callback: EventHandlerUPP = { _, event, userData in
            guard let event, let userData else {
                return OSStatus(eventNotHandledErr)
            }

            var receivedID = EventHotKeyID()
            let status = GetEventParameter(
                event,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &receivedID
            )

            guard status == noErr,
                  receivedID.signature == 0x4B41_464E,
                  receivedID.id == 1
            else {
                return OSStatus(eventNotHandledErr)
            }

            let registration = Unmanaged<HotKeyRegistration>.fromOpaque(userData).takeUnretainedValue()
            let handlerBox = registration.box

            if Thread.isMainThread {
                MainActor.assumeIsolated {
                    handlerBox.handler()
                }
            } else {
                Task { @MainActor in
                    handlerBox.handler()
                }
            }

            return noErr
        }

        let installStatus = InstallEventHandler(
            GetApplicationEventTarget(),
            callback,
            1,
            &eventType,
            Unmanaged.passUnretained(self).toOpaque(),
            &eventHandlerRef
        )

        guard installStatus == noErr else { return }

        let hotKeyID = EventHotKeyID(
            signature: Self.signature,
            id: Self.hotKeyIDValue
        )
        let modifiers = UInt32(controlKey | optionKey | cmdKey)
        let keyCode = UInt32(kVK_ANSI_K)

        _ = RegisterEventHotKey(
            keyCode,
            modifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )
    }

    deinit {
        if let hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
        }
        if let eventHandlerRef {
            RemoveEventHandler(eventHandlerRef)
        }
    }
}
