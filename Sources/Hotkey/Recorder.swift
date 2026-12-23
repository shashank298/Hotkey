import SwiftUI
import AppKit
import Carbon
import Bindings

@MainActor
struct ShortcutField: NSViewRepresentable {
    var chord: Chord?
    var onBegin: () -> Void
    var onEnd: () -> Void
    var onChange: (Chord?) -> Void

    func makeNSView(context: Context) -> RecordingField {
        let view = RecordingField()
        view.font = .systemFont(ofSize: NSFont.systemFontSize)
        view.alignment = .center
        view.isEditable = false
        view.isSelectable = false
        view.isBordered = true
        view.isBezeled = true
        view.bezelStyle = .roundedBezel
        return view
    }
    func updateNSView(_ view: RecordingField, context: Context) {
        view.onBegin = onBegin
        view.onEnd = onEnd
        view.onChange = onChange
        if !view.recording { view.stringValue = chord.map(display) ?? ""; view.placeholderString = "Record shortcut" }
    }
    static func dismantleNSView(_ view: RecordingField, coordinator: ()) { view.finish() }
}

func display(_ chord: Chord) -> String {
    chord.modifierLabel + " " + (chord.label ?? keyLabel(chord.code))
}

func keyLabel(_ code: UInt32) -> String {
    let keys: [UInt32: String] = [0:"A",1:"S",2:"D",3:"F",4:"H",5:"G",6:"Z",7:"X",8:"C",9:"V",11:"B",12:"Q",13:"W",14:"E",15:"R",16:"Y",17:"T",18:"1",19:"2",20:"3",21:"4",22:"6",23:"5",24:"=",25:"9",26:"7",27:"-",28:"8",29:"0",30:"]",31:"O",32:"U",33:"[",34:"I",35:"P",36:"Return",37:"L",38:"J",39:"'",40:"K",41:";",42:"\\",43:",",44:"/",45:"N",46:"M",47:".",48:"Tab",49:"Space",50:"`",51:"Delete",53:"Esc",117:"Forward Delete",123:"←",124:"→",125:"↓",126:"↑"]
    return keys[code] ?? "Key \(code)"
}
func carbonFlags(_ flags: NSEvent.ModifierFlags) -> UInt32 {
    var result: UInt32 = 0
    if flags.contains(.command) { result |= UInt32(cmdKey) }
    if flags.contains(.control) { result |= UInt32(controlKey) }
    if flags.contains(.option) { result |= UInt32(optionKey) }
    if flags.contains(.shift) { result |= UInt32(shiftKey) }
    return result
}

final class RecordingField: NSTextField {
    var recording = false
    var onBegin: (() -> Void)?
    var onEnd: (() -> Void)?
    var onChange: ((Chord?) -> Void)?
    override var acceptsFirstResponder: Bool { true }
    override func mouseDown(with event: NSEvent) { window?.makeFirstResponder(self) }
    override func becomeFirstResponder() -> Bool {
        guard !recording else { return true }
        recording = true
        stringValue = ""
        placeholderString = "Press keys"
        onBegin?()
        return true
    }
    override func resignFirstResponder() -> Bool { finish(); return true }
    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil { finish() }
        super.viewWillMove(toWindow: newWindow)
    }
    func finish() {
        guard recording else { return }
        recording = false
        onEnd?()
    }
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard recording, window?.firstResponder === self else { return super.performKeyEquivalent(with: event) }
        keyDown(with: event)
        return true
    }
    override func keyDown(with event: NSEvent) {
        guard recording, !event.isARepeat else { return }
        let flags = carbonFlags(event.modifierFlags)
        let code = UInt32(event.keyCode)
        if flags == 0 && code == 53 {
            window?.makeFirstResponder(nil)
            return
        }
        if flags == 0 && (code == 51 || code == 117) {
            finish()
            onChange?(nil)
            window?.makeFirstResponder(nil)
            return
        }
        guard flags != 0 else { NSSound.beep(); return }
        let label = keyLabel(code)
        let character = event.charactersIgnoringModifiers ?? label
        guard ShortcutConfirmation.allowSave(key: character, modifiers: event.modifierFlags) else {
            window?.makeFirstResponder(nil)
            return
        }
        finish()
        onChange?(Chord(code, flags, label: label))
        window?.makeFirstResponder(nil)
    }
}
