import Carbon
import AppKit
import Bindings

// Registration is event-driven. No global keyboard event stream or polling.
final class Hotkeys {
    private var handler: EventHandlerRef?
    private var refs: [UInt32: EventHotKeyRef] = [:]
    private var callbacks: [UInt32: () -> Void] = [:]
    private var nextID: UInt32 = 1
    private var pressed = Set<UInt32>()
    private static let signature: OSType = 0x484F544B // HOTK

    init() {
        var events = [EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
                      EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased))]
        let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            var identifier = EventHotKeyID()
            let result = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &identifier)
            guard result == noErr, identifier.signature == Hotkeys.signature else {
                return OSStatus(eventNotHandledErr)
            }
            let owner = Unmanaged<Hotkeys>.fromOpaque(context).takeUnretainedValue()
            let id = identifier.id
            let released = GetEventKind(event) == UInt32(kEventHotKeyReleased)
            if released { owner.pressed.remove(id) }
            else if owner.pressed.insert(id).inserted { DispatchQueue.main.async { owner.callbacks[id]?() } }
            return noErr
        }, 2, &events, Unmanaged.passUnretained(self).toOpaque(), &handler)
        if status != noErr { handler = nil }
    }

    func register(_ chord: Chord, action: @escaping () -> Void) throws {
        guard handler != nil else { throw Failure("Could not install the keyboard shortcut handler.") }
        let id = nextID
        nextID &+= 1
        var ref: EventHotKeyRef?
        let result = RegisterEventHotKey(chord.code, chord.modifiers,
            EventHotKeyID(signature: Self.signature, id: id), GetApplicationEventTarget(), 0, &ref)
        guard result == noErr, let ref else {
            throw Failure("The shortcut is unavailable (macOS error \(result)). Choose another combination.")
        }
        refs[id] = ref
        callbacks[id] = action
    }
    func clear() {
        refs.values.forEach { UnregisterEventHotKey($0) }
        refs.removeAll()
        callbacks.removeAll()
        pressed.removeAll()
    }
    deinit {
        clear()
        if let handler { RemoveEventHandler(handler) }
    }
}
