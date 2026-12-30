import AppKit
import SwiftUI
import Bindings
import ServiceManagement

private enum Pane: String, CaseIterable, Identifiable {
    case shortcuts = "Shortcuts", map = "Keyboard Map", settings = "Settings", about = "About"
    var id: Self { self }
    var icon: String {
        switch self {
        case .shortcuts: return "command"
        case .map: return "keyboard"
        case .settings: return "gearshape"
        case .about: return "info.circle"
        }
    }
}
@MainActor
struct PreferencesView: View {
    @ObservedObject var model: HotkeyModel
    @State private var pane: Pane? = .shortcuts
    @State private var columns: NavigationSplitViewVisibility = .all

    var body: some View {
        NavigationSplitView(columnVisibility: $columns) {
            List(Pane.allCases, selection: $pane) { pane in
                Label(pane.rawValue, systemImage: pane.icon).tag(pane)
            }
            .listStyle(.sidebar)
            .navigationTitle("Hotkey")
            .navigationSplitViewColumnWidth(min: 150, ideal: 170)
            .modifier(RemoveDefaultSidebarToggle())
        } detail: {
            VStack(alignment: .leading, spacing: 12) {
                switch pane ?? .shortcuts {
                case .shortcuts: ShortcutsView(model: model)
                case .map: KeyboardMapView(model: model)
                case .settings: SettingsView(model: model)
                case .about:
                    Form {
                        HStack(spacing: 12) {
                            Image(nsImage: NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath))
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .frame(width: 64, height: 64)
                                .accessibilityHidden(true)
                            Text("Hotkey").font(.title)
                        }
                        Text("Free, native shortcuts for your Mac.")
                        Text("Version " + (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1.0"))
                        Link("Project on GitHub", destination: URL(string: "https://github.com/shashank298/Hotkey")!)
                    }.formStyle(.grouped)
                }
                if let message = model.message {
                    HStack {
                        Image(systemName: "exclamationmark.circle")
                        Text(message).font(.caption)
                        Spacer()
                        Button("Dismiss") { model.message = nil }
                    }.padding(8).background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
                }
            }
            .padding(16)
        }
        // Keep the control in the window toolbar even when the sidebar is hidden.
        .toolbar {
            if #available(macOS 14.0, *) {
                ToolbarItem(placement: .navigation) {
                    Button {
                        withAnimation {
                            columns = columns == .detailOnly ? .all : .detailOnly
                        }
                    } label: {
                        Image(systemName: "sidebar.left")
                    }
                    .help(columns == .detailOnly ? "Show Sidebar" : "Hide Sidebar")
                    .accessibilityLabel(columns == .detailOnly ? "Show Sidebar" : "Hide Sidebar")
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.refreshPermissions()
        }
    }
}

private struct RemoveDefaultSidebarToggle: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 14.0, *) {
            content.toolbar(removing: .sidebarToggle)
        } else {
            // Ventura provides its own toggle and cannot remove it via SwiftUI.
            content
        }
    }
}

// Serialize uncached lookups off the main actor. A fast scroll can cancel
// queued requests before they touch the filesystem.
private actor AppIconCache {
    static let shared = AppIconCache()
    private let images = NSCache<NSString, CGImage>()

    private init() {
        images.countLimit = 128
        images.totalCostLimit = 4 * 1024 * 1024
    }

    func icon(for path: String) -> CGImage? {
        guard !Task.isCancelled else { return nil }
        let key = path as NSString
        if let cached = images.object(forKey: key) { return cached }
        let icon = NSWorkspace.shared.icon(forFile: path)
        let pixels = 52
        let bounds = CGRect(x: 0, y: 0, width: pixels, height: pixels)
        var rect = bounds
        guard let source = icon.cgImage(forProposedRect: &rect, context: nil, hints: nil),
              !Task.isCancelled,
              let context = CGContext(data: nil, width: pixels, height: pixels,
                                      bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.interpolationQuality = .high
        context.draw(source, in: bounds)
        guard let thumbnail = context.makeImage() else { return nil }
        images.setObject(thumbnail, forKey: key, cost: thumbnail.bytesPerRow * thumbnail.height)
        return thumbnail
    }
}

private struct AppRowIcon: View {
    let path: String
    @State private var thumbnail: CGImage?

    var body: some View {
        Group {
            if let thumbnail {
                Image(decorative: thumbnail, scale: 2).resizable()
            } else {
                Color.clear
            }
        }
        .frame(width: 26, height: 26)
        .accessibilityHidden(true)
        .task(id: path) {
            let result = await AppIconCache.shared.icon(for: path)
            guard !Task.isCancelled else { return }
            thumbnail = result
        }
    }
}

private struct ShortcutsView: View {
    @ObservedObject var model: HotkeyModel
    @State private var custom = false
    @State private var search = ""
    @State private var adding = false

    private var matchingApps: [InstalledApp] {
        if search.isEmpty { return model.apps }
        return model.apps.filter { $0.name.localizedCaseInsensitiveContains(search) }
    }
    private var customEntries: [BindingEntry] {
        model.library.entries.filter {
            if case .application = $0.target { return false }
            return search.isEmpty || $0.name.localizedCaseInsensitiveContains(search)
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Shortcuts").font(.title2.weight(.semibold))
            HStack {
                Picker("", selection: $custom) { Text("Apps").tag(false); Text("Custom").tag(true) }
                    .pickerStyle(.segmented).labelsHidden().frame(width: 150)
                Spacer()
                TextField(custom ? "Search shortcuts" : "Search apps", text: $search).textFieldStyle(.roundedBorder).frame(maxWidth: 210)
                if custom { Button { adding = true } label: { Label("Add", systemImage: "plus") } }
            }
            List {
                if custom {
                    ForEach(customEntries) { entry in
                        HStack {
                            Image(systemName: symbol(entry.target)).frame(width: 26)
                            Text(entry.name)
                            Spacer()
                            ShortcutField(chord: entry.chord, onBegin: model.beginRecording,
                                          onEnd: model.endRecording, onChange: { model.assign(entry: entry, chord: $0) })
                                .frame(width: 145, height: 24)
                            warning(entry)
                        }
                        .contextMenu { Button("Remove", role: .destructive) { model.remove(entry) } }
                    }
                    if customEntries.isEmpty { Text("Add an action to create a shortcut.").foregroundStyle(.secondary) }
                } else {
                    let installedIDs = Set(model.apps.map(\.id))
                    let bindings = model.library.entries.reduce(into: [String: BindingEntry]()) { result, entry in
                        if case .application(let id) = entry.target { result[id] = entry }
                    }
                    ForEach(matchingApps) { app in
                        let entry = bindings[app.id]
                        HStack {
                            AppRowIcon(path: app.url.path)
                            Text(app.name).lineLimit(1)
                            Spacer()
                            ShortcutField(chord: entry?.chord, onBegin: model.beginRecording,
                                          onEnd: model.endRecording, onChange: { model.assign(app: app, chord: $0) })
                                .frame(width: 145, height: 24)
                            if let entry { warning(entry) }
                        }
                    }
                    ForEach(model.library.entries.filter { entry in
                        guard case .application(let id) = entry.target else { return false }
                        return !installedIDs.contains(id) &&
                            (search.isEmpty || entry.name.localizedCaseInsensitiveContains(search))
                    }) { entry in
                        HStack {
                            Image(systemName: "app.dashed")
                            Text(entry.name + " (not installed)").foregroundStyle(.secondary)
                            Spacer()
                            ShortcutField(chord: entry.chord, onBegin: model.beginRecording,
                                          onEnd: model.endRecording, onChange: { model.assign(entry: entry, chord: $0) })
                                .frame(width: 145, height: 24)
                        }
                    }
                }
            }.listStyle(.inset(alternatesRowBackgrounds: false))
            Text("Click to record. Press Delete to clear.").font(.caption).foregroundStyle(.secondary)
        }
        .sheet(isPresented: $adding) { AddActionView(model: model) }
        .onChange(of: custom) { _ in search = "" }
    }
    @ViewBuilder private func warning(_ entry: BindingEntry) -> some View {
        if let warning = model.unavailable[entry.id] {
            Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange).help(warning)
        }
    }
}
func symbol(_ target: Target) -> String {
    switch target {
    case .application: return "app"
    case .website: return "globe"
    case .item: return "folder"
    case .shortcut: return "square.stack"
    case .screenshot: return "camera"
    case .window: return "macwindow"
    }
}

private enum ActionChoice: String, CaseIterable, Identifiable {
    case website = "Open website", file = "Open file or folder", save = "Save screenshot", copy = "Copy screenshot",
         appleShortcut = "Run Apple Shortcut", window = "Window action"
    var id: Self { self }
}
private struct AddActionView: View {
    @ObservedObject var model: HotkeyModel
    @Environment(\.dismiss) private var dismiss
    @State private var choice: ActionChoice = .website
    @State private var url = ""
    @State private var name = ""
    @State private var selected: URL?
    @State private var workflow = ""
    @State private var windowAction = WindowAction.leftHalf
    @State private var chord: Chord?
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Add Action").font(.title3.weight(.semibold))
            Form {
                Picker("Action", selection: $choice) { ForEach(ActionChoice.allCases) { Text($0.rawValue).tag($0) } }
                switch choice {
                case .website:
                    TextField("URL", text: $url, prompt: Text("https://example.com"))
                    TextField("Name (optional)", text: $name)
                case .file:
                    HStack {
                        Text(selected?.lastPathComponent ?? "Select a file or folder")
                        Spacer()
                        Button("Choose…") { chooseFile() }
                    }
                case .appleShortcut:
                    TextField("Shortcut name", text: $workflow)
                case .window:
                    Picker("Window action", selection: $windowAction) {
                        ForEach(WindowAction.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                case .save, .copy:
                    EmptyView()
                }
                LabeledContent("Shortcut") {
                    ShortcutField(chord: chord, onBegin: model.beginRecording,
                                  onEnd: model.endRecording, onChange: { chord = $0 })
                        .frame(width: 150, height: 24)
                }
            }
            if let error { Text(error).font(.caption).foregroundStyle(.red) }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Add") { add() }.disabled(chord == nil)
            }
        }.padding(20).frame(width: 420)
    }
    private func chooseFile() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK { selected = panel.url }
    }
    private func add() {
        guard let chord else { return }
        do {
            let target: Target
            let title: String
            switch choice {
            case .website:
                guard let valid = Library.website(url) else { throw Failure("Enter a valid HTTP or HTTPS URL.") }
                target = .website(valid)
                title = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? (valid.host ?? url) : name
            case .file:
                guard let selected else { throw Failure("Choose a file or folder.") }
                target = .item(try selected.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil))
                title = selected.lastPathComponent
            case .appleShortcut:
                guard !workflow.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw Failure("Enter an existing Apple Shortcut name.") }
                target = .shortcut(workflow)
                title = workflow
            case .save: target = .screenshot(.desktop); title = choice.rawValue
            case .copy: target = .screenshot(.clipboard); title = choice.rawValue
            case .window: target = .window(windowAction); title = windowAction.rawValue
            }
            if model.add(BindingEntry(name: title, target: target, chord: chord)) { dismiss() }
            else { error = model.message }
        } catch { self.error = error.localizedDescription }
    }
}

private struct SettingsView: View {
    @ObservedObject var model: HotkeyModel
    var body: some View {
        Form {
            Section("General") {
                Toggle("Launch at login", isOn: Binding(get: { model.loginStatus == .enabled },
                                                         set: { model.setLogin($0) }))
                if model.loginStatus == .requiresApproval {
                    Button("Approve in System Settings") { SMAppService.openSystemSettingsLoginItems() }
                }
                LabeledContent("Open Keyboard Map", value: "⌃⌥ Space")
            }
            Section("Permissions") {
                PermissionRows(model: model)
                Button("Refresh permissions") { model.refreshPermissions() }
            }
        }.formStyle(.grouped)
    }
}


@MainActor
private struct PermissionRows: View {
    @ObservedObject var model: HotkeyModel

    var body: some View {
        LabeledContent {
            if model.accessibility {
                Label("Granted", systemImage: "checkmark.circle").foregroundStyle(.secondary)
            } else {
                Button("Allow…") { model.requestAccessibility() }
            }
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text("Accessibility")
                Text("Minimize, restore and move app windows.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        LabeledContent {
            if model.screenRecording {
                Label("Granted", systemImage: "checkmark.circle").foregroundStyle(.secondary)
            } else {
                Button("Allow…") { model.requestScreenRecording() }
            }
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text("Screen Recording")
                Text("Only needed for screenshot shortcuts.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        if !model.accessibility || !model.screenRecording {
            Text("If you have already declined a request, enable Hotkey in System Settings → Privacy & Security. macOS may require you to quit and reopen Hotkey.")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

@MainActor
struct PermissionSetupView: View {
    @ObservedObject var model: HotkeyModel
    @State private var launchAtLogin = true

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(model.settingUp ? "Set up Hotkey" : "Permissions").font(.title2.weight(.semibold))
            Text("Allow the features you want to use. You can change these permissions later.")
                .foregroundStyle(.secondary)
            Form {
                if model.settingUp {
                    Section {
                        if model.loginStatus == .requiresApproval {
                            Button("Approve launch at login in System Settings") {
                                SMAppService.openSystemSettingsLoginItems()
                            }
                        } else {
                            Toggle(isOn: $launchAtLogin) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("Launch at login")
                                    Text("Start quietly in the menu bar so your shortcuts work after a restart.")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
                PermissionRows(model: model)
            }.formStyle(.grouped)
            HStack {
                Button("Refresh") { model.refreshPermissions() }
                Spacer()
                Button(model.settingUp ? "Continue" : "Done") {
                    model.finishPermissionSetup(launchAtLogin: launchAtLogin)
                }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.refreshPermissions()
        }
    }
}
