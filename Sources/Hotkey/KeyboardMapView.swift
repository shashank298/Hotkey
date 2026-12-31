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
    private let rows: [[UInt32]] = [
        [50,18,19,20,21,23,22,26,28,25,29,27,24,51],
        [48,12,13,14,15,17,16,32,34,31,35,33,30,42],
        [57,0,1,2,3,5,4,38,40,37,41,39,36],
        [56,6,7,8,9,11,45,46,43,47,44,60],
        [63,59,58,55,49,54,61,123,126,124]
    ]
    private let masks: [UInt32: UInt32] = [59:4096,58:2048,61:2048,55:256,54:256,56:512,60:512]
    private let symbols: [UInt32: String] = [63:"fn",51:"⌫",48:"⇥",57:"⇪",36:"↩",49:"space"]
    private let widths: [UInt32: CGFloat] = [
        51:2, 48:1.5, 42:1.5, 57:1.75, 36:2.25, 56:2.25, 60:2.75,
        63:1, 59:1, 58:1, 55:1.25, 49:5.5, 54:1.25, 61:1,
        123:1, 126:1, 125:1, 124:1
    ]

    @State private var hover: UInt32?
    @State private var preview: UInt32?

    var body: some View {
        let map = ShortcutMap(model.library, unavailable: model.unavailable, modifiers: modifiers)
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Keyboard Map").font(.title2.weight(.semibold))
                    Text("Hold or click modifiers to filter").font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                Menu {
                    Button("All shortcuts") { pinned = 0; selection = nil }
                    ForEach(map.combinations, id: \.self) { mask in
                        Button(Chord(0, mask).modifierLabel) { pinned = mask; selection = nil }
                    }
                } label: {
                    Text(modifiers == 0 ? "All shortcuts" : Chord(0, modifiers).modifierLabel)
                }.frame(width: 148)
            }
            keyboard(map)
                .zIndex(1)
            details(map)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(6)
        .background(ModifierMonitor(onChange: { if held != $0 { held = $0 } }))
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
            held = 0
            hover = nil
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in
            held = 0
            hover = nil
            preview = nil
        }
        .onChange(of: modifiers) { _ in hover = nil; preview = nil }
        .task(id: hover) {
            preview = nil
            guard let code = hover else { return }
            do { try await Task.sleep(nanoseconds: 320_000_000) } catch { return }
            if hover == code { preview = code }
        }
    }

    private func keyboard(_ map: ShortcutMap) -> some View {
        GeometryReader { geo in
            let gap: CGFloat = geo.size.width < 600 ? 4 : 6
            let unit = (geo.size.width - 20 + gap) / 15
            let height = (geo.size.height - 20 - gap * 4) / 5
            VStack(spacing: gap) {
                ForEach(rows.indices, id: \.self) { index in
                    HStack(spacing: gap) {
                        ForEach(rows[index], id: \.self) { code in
                            Group {
                                if code == 126 {
                                    VStack(spacing: 2) {
                                        mappedKey(126, map).frame(height: (height - 2) / 2)
                                        mappedKey(125, map).frame(height: (height - 2) / 2)
                                    }
                                } else {
                                    mappedKey(code, map)
                                }
                            }
                            .frame(width: max(1, unit * (widths[code] ?? 1) - gap),
                                   height: max(1, height))
                        }
                    }
                }
            }.padding(10)
        }
        // Only the results scroll. Changing filters must never move the keys.
        .frame(height: 266)
        .background(Color.black.opacity(scheme == .dark ? 0.27 : 0.07), in: RoundedRectangle(cornerRadius: 15))
        .overlay(RoundedRectangle(cornerRadius: 15).stroke(.primary.opacity(0.11)))
        .overlayPreferenceValue(PreviewAnchor.self) { anchor in
            GeometryReader { proxy in
                if let anchor, let preview, let entries = map.groups[preview], entries.count > 1 {
                    let rect = proxy[anchor]
                    let above = rect.midY > proxy.size.height * 0.55
                    let x = min(max(0, rect.midX - 157), max(0, proxy.size.width - 314))
                    previewCard(preview, entries)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(height: 0, alignment: above ? .bottom : .top)
                        .offset(x: x, y: above ? rect.minY - 6 : rect.maxY + 6)
                }
            }.allowsHitTesting(false)
        }
    }

    private func previewCard(_ code: UInt32, _ entries: [BindingEntry]) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("Shortcuts on " + keyLabel(code)).font(.headline)
            ForEach(Array(entries.prefix(4))) { entry in
                HStack {
                    MapIcon(entry: entry).frame(width: 18, height: 18)
                    Text(entry.name).lineLimit(1)
                    Spacer(minLength: 2)
                    if let chord = entry.chord { ChordCaps(chord: chord) }
                }
            }
            if entries.count > 4 { Text("Click to see all \(entries.count)").font(.caption) }
        }
        .padding(12).frame(width: 314)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(.primary.opacity(0.16)))
        .shadow(color: .black.opacity(0.28), radius: 10, y: 4)
    }

    private func mappedKey(_ code: UInt32, _ map: ShortcutMap) -> some View {
        key(code, matches: map.groups[code] ?? [])
            .anchorPreference(key: PreviewAnchor.self, value: .bounds) {
                preview == code ? $0 : nil
            }
    }

    private func key(_ code: UInt32, matches: [BindingEntry]) -> some View {
        let mask = masks[code]
        let title = mask.map { Chord(0, $0).modifierLabel } ?? symbols[code] ?? keyLabel(code)
        let activeModifier = (modifiers & (mask ?? 0)) != 0
        return Button {
            hover = nil
            preview = nil
            if let mask { pinned ^= mask; selection = nil }
            else { selection = selection == code ? nil : code }
        } label: {
            ZStack(alignment: .bottomTrailing) {
                Text(title).font(.system(size: 11, weight: .medium))
                    .lineLimit(1).minimumScaleFactor(0.65)
                    .padding(.horizontal, 4).padding(.top, 2)
                    .frame(maxWidth: .infinity, maxHeight: .infinity,
                           alignment: mask != nil || symbols[code] != nil ? .center : .topLeading)
                if !matches.isEmpty {
                    let size: CGFloat = code == 125 || code == 126 ? 11 : (matches.count == 1 ? 19 : 15)
                    HStack(spacing: -5) {
                        ForEach(Array(matches.prefix(2))) { entry in
                            MapIcon(entry: entry)
                                .frame(width: size, height: size)
                                .overlay {
                                    switch entry.target {
                                    case .application, .website:
                                        RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                                            .stroke(Color.accentColor.opacity(0.75), lineWidth: 1)
                                    default:
                                        EmptyView()
                                    }
                                }
                        }
                    }.padding(3)
                    if matches.count > 2 {
                        Text("+\(matches.count - 2)").font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.white).padding(.horizontal, 2)
                            .background(Color.accentColor, in: Capsule())
                            .padding(1).frame(maxHeight: .infinity, alignment: .top)
                    }
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
        }
        .buttonStyle(KeycapStyle(activeModifier: activeModifier))
        .disabled(code == 57 || code == 63)
        .onHover { inside in
            if inside && matches.count > 1 { hover = code }
            else if hover == code { hover = nil; preview = nil }
        }
        .accessibilityLabel(([title] + matches.map(\.name)).joined(separator: ", "))
    }

    @ViewBuilder private func details(_ map: ShortcutMap) -> some View {
        let list = map.rows(for: selection)
        let heading = selection.map { "Shortcuts on " + keyLabel($0) } ?? "Assigned"
        HStack {
            Text(heading).font(.title3.weight(.semibold))
            Spacer()
            if selection != nil || pinned != 0 {
                Button("Show all") { pinned = 0; selection = nil }.buttonStyle(.link)
            }
        }
        ScrollView {
            if list.isEmpty {
                HStack {
                    Text(map.combinations.isEmpty ? "Add your first shortcut to see it here." :
                         "No shortcuts match this selection.").foregroundStyle(.secondary)
                    Spacer()
                    Button("Open Shortcuts") { model.showSettings() }
                }.padding(12).background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(list) { entry in
                        HStack(spacing: 10) {
                            Button { model.execute(entry) } label: {
                                HStack(spacing: 10) {
                                    MapIcon(entry: entry).frame(width: 24, height: 24)
                                    Text(entry.name).lineLimit(1)
                                }
                            }.buttonStyle(.plain).help("Run " + entry.name)
                            Spacer()
                            ShortcutInput(model: model, chord: entry.chord) { model.assign(entry: entry, chord: $0) }
                        }.shortcutRow()
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }
}

private struct PreviewAnchor: PreferenceKey {
    static var defaultValue: Anchor<CGRect>? { nil }
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        if let next = nextValue() { value = next }
    }
}

private struct KeycapStyle: ButtonStyle {
    let activeModifier: Bool
    @Environment(\.colorScheme) private var scheme

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
        let base = scheme == .dark ? Color.white.opacity(0.09) : Color.white.opacity(0.93)
        let tint = Color.accentColor
        return configuration.label
            .foregroundStyle(Color.primary)
            .background(LinearGradient(colors: [base, base.opacity(0.72)], startPoint: .top, endPoint: .bottom), in: shape)
            .overlay(shape.fill(tint.opacity(activeModifier ? 0.24 : 0)).allowsHitTesting(false))
            .overlay(shape.strokeBorder(Color.primary.opacity(0.10), lineWidth: 1))
            .shadow(color: .black.opacity(0.16), radius: 0.6, y: 1.5)
    }
}

struct MapIcon: View {
    let entry: BindingEntry
    var body: some View {
        if case .application(let id) = entry.target {
            AppRowIcon(bundleID: id).id(id)
        } else if case .website(let url) = entry.target {
            WebsiteIcon(url: url).id(url)
        } else {
            Image(systemName: symbol(entry.target)).foregroundStyle(Color.accentColor)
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
                guard let self, event.window === self.window, self.window?.isKeyWindow == true,
                      !(self.window?.firstResponder is NSTextView) else { return event }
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
