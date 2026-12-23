import SwiftUI
import AppKit
import Bindings

@MainActor
struct KeyboardMapView: View {
    @ObservedObject var model: HotkeyModel
    @State private var selection: UInt32? = nil
    @State private var modifiers: UInt32 = 0
    private let rows: [[UInt32]] = [
        [18,19,20,21,23,22,26,28,25,29,27,24],
        [12,13,14,15,17,16,32,34,31,35,33,30],
        [0,1,2,3,5,4,38,40,37,41,39],
        [6,7,8,9,11,45,46,43,47,44],
        [48,49,51,36,123,126,125,124]
    ]
    private var entries: [BindingEntry] {
        model.library.entries.filter { entry in
            guard let chord = entry.chord, model.unavailable[entry.id] == nil else { return false }
            return modifiers == 0 || chord.modifiers == modifiers
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("Keyboard Map").font(.headline)
                Spacer()
                Text(modifiers == 0 ? "All combinations" : Chord(0, modifiers).modifierLabel)
                Text("\(entries.count) shortcuts").foregroundStyle(.secondary)
            }
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                HStack(spacing: 4) {
                    ForEach(row, id: \.self) { code in
                        let matches = entries.filter { $0.chord?.code == code }
                        Button { selection = code } label: {
                            VStack(spacing: 3) {
                                HStack(spacing: 1) {
                                    Text(keyLabel(code)).font(.caption2)
                                    Spacer(minLength: 0)
                                    if matches.count > 1 { Text("+\(matches.count - 1)").font(.caption2) }
                                }
                                if let entry = matches.first {
                                    if case .application(let id) = entry.target,
                                       let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
                                        Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 21, height: 21)
                                    } else { Image(systemName: symbol(entry.target)).font(.system(size: 17)) }
                                } else { Spacer(minLength: 0) }
                            }.padding(5).frame(maxWidth: .infinity).frame(height: 50)
                            .foregroundStyle(matches.isEmpty ? .secondary : .primary)
                            .background(.quaternary, in: RoundedRectangle(cornerRadius: 5))
                            .overlay(RoundedRectangle(cornerRadius: 5).stroke(selection == code ? Color.accentColor : Color.clear, lineWidth: 2))
                        }.buttonStyle(.plain).help(matches.map(\.name).joined(separator: ", "))
                    }
                }
            }
            HStack {
                ForEach([UInt32(4096), 2048, 512, 256], id: \.self) { mask in
                    Button { modifiers ^= mask } label: { Text(Chord(0, mask).modifierLabel).frame(minWidth: 25) }
                        .buttonStyle(.borderedProminent).tint(modifiers & mask != 0 ? .accentColor : .gray)
                }
                Button("All") { modifiers = 0 }
                Spacer()
                Text("Hold modifiers to filter").font(.caption).foregroundStyle(.secondary)
            }
            if let selection {
                ScrollView {
                    VStack(alignment: .leading, spacing: 5) {
                        ForEach(entries.filter { $0.chord?.code == selection }) { entry in
                            HStack {
                                Text(entry.name)
                                Spacer()
                                Text(entry.chord.map(display) ?? "").foregroundStyle(.secondary)
                                Button("Run") { model.execute(entry) }
                            }
                        }
                    }
                }.frame(maxHeight: 100)
            }
        }.padding(16)
         .background(ModifierMonitor(onChange: { modifiers = $0 }))
    }
}

// Only receives local events in the visible map window.
private struct ModifierMonitor: NSViewRepresentable {
    var onChange: (UInt32) -> Void
    func makeNSView(context: Context) -> MonitorView { MonitorView() }
    func updateNSView(_ view: MonitorView, context: Context) { view.callback = onChange }
    final class MonitorView: NSView {
        var token: Any?
        var callback: ((UInt32) -> Void)?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let token { NSEvent.removeMonitor(token); self.token = nil }
            guard window != nil else { return }
            token = NSEvent.addLocalMonitorForEvents(matching: [.flagsChanged, .keyDown]) { [weak self] event in
                guard let self, event.window === self.window, self.window?.isVisible == true else { return event }
                if event.type == .flagsChanged { self.callback?(carbonFlags(event.modifierFlags)) }
                if event.type == .keyDown, event.keyCode == 53, carbonFlags(event.modifierFlags) == 0 {
                    self.window?.close()
                    return nil
                }
                return event
            }
        }
        deinit { if let token { NSEvent.removeMonitor(token) } }
    }
}
