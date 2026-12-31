import SwiftUI
import AppKit
import Carbon
import Bindings

@MainActor
struct ShortcutField: NSViewRepresentable {
    var chord: Chord?
    var onBegin: (@escaping () -> Void) -> Void
    var onEnd: () -> Void
    var onChange: (Chord?) -> Void
    var usesKeycaps = false

    func makeNSView(context: Context) -> RecordingField {
        let view = RecordingField()
        view.font = .systemFont(ofSize: NSFont.systemFontSize)
        view.alignment = .center
        view.isEditable = true
        view.isSelectable = true
        view.isEnabled = true
        view.drawsBackground = true
        view.backgroundColor = .textBackgroundColor
        view.focusRingType = .exterior
        view.setAccessibilityLabel("Keyboard shortcut")
        view.toolTip = "Press a modifier and a key. Delete clears. Escape cancels."
        view.isBordered = true
        view.isBezeled = true
        view.bezelStyle = .roundedBezel
        return view
    }
    func updateNSView(_ view: RecordingField, context: Context) {
        view.usesKeycaps = usesKeycaps
        view.onBegin = onBegin
        view.onEnd = onEnd
        view.onChange = onChange
        view.setShortcut(chord.map(display) ?? "")
    }
    static func dismantleNSView(_ view: RecordingField, coordinator: ()) { view.finish() }
}

func display(_ chord: Chord) -> String {
    chord.modifierLabel + " " + (chord.label ?? keyLabel(chord.code))
}

private let keyNames: [UInt32: String] = [0:"A",1:"S",2:"D",3:"F",4:"H",5:"G",6:"Z",7:"X",8:"C",9:"V",11:"B",12:"Q",13:"W",14:"E",15:"R",16:"Y",17:"T",18:"1",19:"2",20:"3",21:"4",22:"6",23:"5",24:"=",25:"9",26:"7",27:"-",28:"8",29:"0",30:"]",31:"O",32:"U",33:"[",34:"I",35:"P",36:"Return",37:"L",38:"J",39:"'",40:"K",41:";",42:"\\",43:",",44:"/",45:"N",46:"M",47:".",48:"Tab",49:"Space",50:"`",51:"Delete",53:"Esc",117:"Forward Delete",123:"←",124:"→",125:"↓",126:"↑"]

func keyLabel(_ code: UInt32) -> String {
    return keyNames[code] ?? "Key \(code)"
}
func carbonFlags(_ flags: NSEvent.ModifierFlags) -> UInt32 {
    var result: UInt32 = 0
    if flags.contains(.command) { result |= UInt32(cmdKey) }
    if flags.contains(.control) { result |= UInt32(controlKey) }
    if flags.contains(.option) { result |= UInt32(optionKey) }
    if flags.contains(.shift) { result |= UInt32(shiftKey) }
    return result
}

@MainActor
final class RecordingField: NSTextField {
    var usesKeycaps = false
    override func draw(_ dirtyRect: NSRect) {
        if !usesKeycaps || monitor != nil { super.draw(dirtyRect) }
    }

    private var savedValue = ""
    private var monitor: Any?
    var onBegin: ((@escaping () -> Void) -> Void)?
    var onEnd: (() -> Void)?
    var onChange: ((Chord?) -> Void)?

    func setShortcut(_ value: String) {
        guard savedValue != value || placeholderString == nil else { return }
        savedValue = value
        if monitor == nil {
            stringValue = savedValue
            placeholderString = "Record shortcut"
        }
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        super.mouseDown(with: event)
        startRecording()
    }

    override func becomeFirstResponder() -> Bool {
        // Opening a window can focus the first field automatically. Only an
        // explicit click or Tab should start intercepting assigned shortcuts.
        let tab = NSApp.currentEvent?.type == .keyDown && NSApp.currentEvent?.keyCode == 48
        if usesKeycaps && !tab && NSApp.currentEvent?.type != .leftMouseDown { return false }
        guard super.becomeFirstResponder() else { return false }
        startRecording()
        return true
    }

    private func startRecording() {
        guard monitor == nil, let window, let editor = currentEditor() else { return }
        editor.string = ""
        placeholderString = "Press shortcut…"
        // AppKit sends keystrokes to a shared field editor. Intercept them before
        // menu commands, only while this specific input owns that editor.
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged, .leftMouseDown]) { [weak self] event in
            guard let self else { return event }
            if event.type == .leftMouseDown {
                if event.window !== self.window || !self.bounds.contains(self.convert(event.locationInWindow, from: nil)) {
                    self.finish()
                }
                return event
            }
            guard event.window === self.window, let editor = self.currentEditor(),
                  self.window?.firstResponder === editor else { return event }
            let flags = carbonFlags(event.modifierFlags)
            if event.type == .flagsChanged {
                editor.string = Chord(0, flags).modifierLabel
                return event
            }
            if event.keyCode == 48 && (flags == 0 || flags == UInt32(shiftKey)) {
                return event // Preserve native Tab and Shift-Tab navigation.
            }
            if !event.isARepeat { self.capture(event, flags: flags) }
            return nil
        }
        guard monitor != nil else { finish(); return }
        needsDisplay = true
        NotificationCenter.default.addObserver(self, selector: #selector(windowLostFocus(_:)),
            name: NSWindow.didResignKeyNotification, object: window)
        onBegin? { [weak self] in
            self?.currentEditor()?.string = "Already assigned"
            self?.placeholderString = "Already assigned"
        }
    }

    @objc private func windowLostFocus(_ notification: Notification) { finish() }

    override func textDidEndEditing(_ notification: Notification) {
        super.textDidEndEditing(notification)
        finish()
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow !== window { finish() }
        super.viewWillMove(toWindow: newWindow)
    }

    func finish() {
        guard let token = monitor else { return }
        monitor = nil
        needsDisplay = true
        NSEvent.removeMonitor(token)
        NotificationCenter.default.removeObserver(self, name: NSWindow.didResignKeyNotification, object: nil)
        _ = abortEditing()
        stringValue = savedValue
        placeholderString = "Record shortcut"
        onEnd?()
    }

    private func capture(_ event: NSEvent, flags: UInt32) {
        let code = UInt32(event.keyCode)
        if flags == 0 {
            switch code {
            case 53: finish()
            case 51, 117:
                finish()
                onChange?(nil)
            default: currentEditor()?.string = "Add a modifier"
            }
            return
        }
        let label = keyLabel(code)
        let key = event.charactersIgnoringModifiers ?? label
        finish()
        guard ShortcutConfirmation.allowSave(key: key, modifiers: event.modifierFlags) else { return }
        onChange?(Chord(code, flags, label: label))
    }
}

struct ChordCaps: View {
    let chord: Chord
    var body: some View {
        let labels = chord.modifierLabel.map { String($0) } + [chord.label ?? keyLabel(chord.code)]
        HStack(spacing: 4) {
            ForEach(labels.indices, id: \.self) { index in
                Text(labels[index]).font(.system(size: 13, weight: .medium))
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .padding(.horizontal, 5).frame(minWidth: 24, minHeight: 22)
                    .background(.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 5))
                    .overlay(RoundedRectangle(cornerRadius: 5).stroke(.primary.opacity(0.16)))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(display(chord))
    }
}

// Retain a real NSTextField for keyboard focus, Tab navigation and capture.
@MainActor
struct ShortcutInput: View {
    let model: HotkeyModel
    let chord: Chord?
    let change: (Chord?) -> Void
    @State private var recording = false

    var body: some View {
        ShortcutField(chord: chord, onBegin: { conflict in
            recording = true
            model.beginRecording(onConflict: conflict)
        }, onEnd: {
            recording = false
            model.endRecording()
        }, onChange: change, usesKeycaps: true)
        .frame(width: 156, height: 25)
        .overlay(alignment: .trailing) {
            if !recording {
                Group {
                    if let chord { ChordCaps(chord: chord) }
                    else {
                        Image(systemName: "plus").frame(width: 30, height: 22)
                            .background(.quaternary, in: RoundedRectangle(cornerRadius: 5))
                    }
                }.allowsHitTesting(false).accessibilityHidden(true)
            }
        }
    }
}
