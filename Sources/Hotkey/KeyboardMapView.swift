import SwiftUI
import AppKit
import Bindings

@MainActor
struct KeyboardMapView: View {
    @ObservedObject var model: HotkeyModel
    @State private var selection: UInt32?
    @State private var pinned: UInt32 = 0
    @State private var held: UInt32 = 0
    @Environment(\.colorScheme) private var scheme

    private var modifiers: UInt32 { held == 0 ? pinned : held }
    private var active: [BindingEntry] {
        model.library.entries.filter { $0.chord != nil && model.unavailable[$0.id] == nil }
    }
    private var visible: [BindingEntry] {
        active.filter { modifiers == 0 || $0.chord?.modifiers == modifiers }
    }
    private let rows: [[UInt32]] = [
        [50,18,19,20,21,23,22,26,28,25,29,27,24,51],
        [48,12,13,14,15,17,16,32,34,31,35,33,30,42],
        [57,0,1,2,3,5,4,38,40,37,41,39,36],
        [56,6,7,8,9,11,45,46,43,47,44,60],
        [59,58,55,49,54,61,123,126,125,124]
    ]
    private let masks: [UInt32: UInt32] = [59:4096,58:2048,61:2048,55:256,54:256,56:512,60:512]
    private let symbols: [UInt32: String] = [51:"⌫",48:"⇥",57:"⇪",36:"↩",49:"space"]
    private let widths: [UInt32: CGFloat] = [
        51:2, 48:1.5, 42:1.5, 57:1.75, 36:2.25, 56:2.25, 60:2.75,
        59:1.25, 58:1.25, 55:1.5, 49:5, 54:1.5, 61:1.5,
        123:0.75, 126:0.75, 125:0.75, 124:0.75
    ]

    var body: some View {
        let entries = visible
        let groups = Dictionary(grouping: entries, by: { $0.chord?.code ?? UInt32.max })
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Keyboard Map").font(.title2.weight(.semibold))
                Spacer()
                Menu {
                    Button("All combinations") { pinned = 0; selection = nil }
                    ForEach(Array(Set(active.compactMap { $0.chord?.modifiers })).sorted(), id: \.self) { mask in
                        Button(Chord(0, mask).modifierLabel) { pinned = mask; selection = nil }
                    }
                } label: {
                    Text(modifiers == 0 ? "All combinations" : Chord(0, modifiers).modifierLabel)
                }.fixedSize()
            }
            GeometryReader { geo in
                let gap: CGFloat = geo.size.width < 600 ? 4 : 6
                let unit = (geo.size.width - 20 + gap) / 15
                let height = (geo.size.height - 20 - gap * 4) / 5
                VStack(spacing: gap) {
                    ForEach(rows.indices, id: \.self) { index in
                        HStack(spacing: gap) {
                            ForEach(rows[index], id: \.self) { code in
                                key(code, matches: groups[code] ?? [])
                                    .frame(width: max(1, unit * (widths[code] ?? 1) - gap),
                                           height: max(1, height))
                            }
                        }
                    }
                }.padding(10)
            }
            .frame(minHeight: 220, idealHeight: 274, maxHeight: 320)
            .background(Color.black.opacity(scheme == .dark ? 0.24 : 0.07), in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(.primary.opacity(0.08)))
            details(entries)
        }
        .padding(12)
        .background(ModifierMonitor(onChange: { held = $0 }))
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in held = 0 }
    }

    private func key(_ code: UInt32, matches: [BindingEntry]) -> some View {
        let mask = masks[code]
        let title = mask.map { Chord(0, $0).modifierLabel } ?? symbols[code] ?? keyLabel(code)
        let selected = mask.map { modifiers & $0 != 0 } ?? (selection == code)
        return Button {
            if let mask { pinned ^= mask }
            else { selection = selection == code ? nil : code }
        } label: {
            ZStack {
                if let entry = matches.first {
                    MapIcon(entry: entry).frame(width: 19, height: 19).offset(y: 5)
                    HStack(spacing: 0) {
                        Text(title)
                        Spacer(minLength: 0)
                        if matches.count > 1 { Text("+\(matches.count - 1)") }
                    }.font(.system(size: 9, weight: .semibold)).lineLimit(1)
                        .padding(.horizontal, 4).padding(.top, 2)
                        .frame(maxHeight: .infinity, alignment: .top)
                } else {
                    Text(title).font(.system(size: code == 49 ? 11 : 14, weight: .medium))
                        .opacity(selected ? 1 : 0.72)
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
        }
        .buttonStyle(KeycapStyle(selected: selected, assigned: !matches.isEmpty))
        .disabled(code == 57)
        .help(matches.isEmpty ? title : matches.map(\.name).joined(separator: ", "))
        .accessibilityLabel(([title] + matches.map(\.name)).joined(separator: ", "))
    }

    @ViewBuilder private func details(_ entries: [BindingEntry]) -> some View {
        let list = entries.filter { selection == nil || $0.chord?.code == selection }
        let prefix = Chord(0, modifiers).modifierLabel
        let heading = selection.map { prefix + keyLabel($0) } ?? (modifiers == 0 ? "All shortcuts" : prefix)
        HStack {
            Text(heading).font(.headline)
            Spacer()
            if selection != nil || modifiers != 0 {
                Button("Show all") { pinned = 0; selection = nil }.buttonStyle(.link)
            } else {
                Text("Hold or click modifier keys to filter").font(.caption).foregroundStyle(.secondary)
            }
        }
        if list.isEmpty {
            HStack(spacing: 10) {
                Image(systemName: "keyboard").font(.title2).foregroundStyle(Color.accentColor)
                Text(selection != nil ? "No shortcut here. Assign one in Shortcuts." :
                     active.isEmpty ? "Assign a shortcut in Apps or Custom to see it on the keyboard." :
                     "No matches. Try a different modifier combination.")
                    .foregroundStyle(.secondary)
            }.padding(12).frame(maxWidth: .infinity, alignment: .leading)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
            Spacer(minLength: 0)
        } else {
            ScrollView {
                LazyVStack(spacing: 6) {
                    ForEach(list) { entry in
                        HStack(spacing: 10) {
                            MapIcon(entry: entry).frame(width: 22, height: 22)
                            Text(entry.name).lineLimit(1)
                            Spacer()
                            Text(entry.chord.map(display) ?? "").font(.body.weight(.medium))
                                .padding(.horizontal, 7).padding(.vertical, 3)
                                .background(.quaternary, in: RoundedRectangle(cornerRadius: 5))
                            Button("Run") { model.execute(entry) }
                        }.padding(.horizontal, 8).padding(.vertical, 4)
                    }
                }
            }.frame(minHeight: 40)
        }
    }
}

private struct KeycapStyle: ButtonStyle {
    let selected: Bool
    let assigned: Bool
    @Environment(\.colorScheme) private var scheme
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
        let base = scheme == .dark ? Color.white.opacity(0.09) : Color.white.opacity(0.93)
        let tint = Color.accentColor
        return configuration.label
            .foregroundStyle(Color.primary)
            .background(base, in: shape)
            .overlay(shape.fill(tint.opacity(selected ? 0.24 : assigned ? 0.13 : hovering ? 0.07 : 0)))
            .overlay(shape.strokeBorder(selected || hovering ? tint : Color.primary.opacity(0.10),
                                        lineWidth: selected ? 2 : 1))
            .shadow(color: .black.opacity(0.16), radius: 0.6, y: configuration.isPressed ? 0 : 1.5)
            .offset(y: configuration.isPressed ? 1 : 0)
            .onHover { hovering = $0 }
    }
}

private struct MapIcon: View {
    let entry: BindingEntry
    @State private var icon: NSImage?

    var body: some View {
        Group {
            if let icon { Image(nsImage: icon).resizable() }
            else { Image(systemName: symbol(entry.target)).foregroundStyle(Color.accentColor) }
        }
        .task(id: entry.target) {
            icon = nil
            guard case .application(let id) = entry.target,
                  let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return }
            icon = NSWorkspace.shared.icon(forFile: url.path)
        }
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
