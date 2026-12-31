import AppKit
import SwiftUI
import Bindings
import ServiceManagement

enum Pane: String, CaseIterable, Identifiable {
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
    @State private var columns: NavigationSplitViewVisibility = .all

    var body: some View {
        NavigationSplitView(columnVisibility: $columns) {
            VStack(spacing: 4) {
                sidebarItem(.map)
                sidebarItem(.shortcuts)
                Spacer()
                sidebarItem(.settings)
                sidebarItem(.about)
            }
            .padding(10)
            .navigationTitle("Hotkey")
            .navigationSplitViewColumnWidth(min: 200, ideal: 214, max: 244)
            .modifier(RemoveDefaultSidebarToggle())
        } detail: {
            VStack(alignment: .leading, spacing: 12) {
                switch model.pane {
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
            if #available(macOS 14.5, *) {
                ToolbarItem(placement: .navigation) {
                    Button {
                        withAnimation {
                            columns = columns == .detailOnly ? .all : .detailOnly
                        }
                    } label: {
                        Image(systemName: "sidebar.left")
                            .frame(width: 28, height: 28)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(columns == .detailOnly ? "Show Sidebar" : "Hide Sidebar")
                    .accessibilityLabel(columns == .detailOnly ? "Show Sidebar" : "Hide Sidebar")
                }
                .withoutSidebarBackground()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.refreshPermissions()
        }
    }

    private func sidebarItem(_ pane: Pane) -> some View {
        Button { model.pane = pane } label: {
            HStack(spacing: 9) {
                Image(systemName: pane.icon).frame(width: 20)
                Text(pane.rawValue).lineLimit(1).layoutPriority(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10).frame(height: 34)
            .background(model.pane == pane ? Color.accentColor.opacity(0.28) : Color.clear,
                        in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(model.pane == pane ? .isSelected : [])
    }
}

private extension ToolbarContent {
    @ToolbarContentBuilder
    func withoutSidebarBackground() -> some ToolbarContent {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            self.sharedBackgroundVisibility(.hidden)
        } else {
            self
        }
        #else
        self
        #endif
    }
}

private struct RemoveDefaultSidebarToggle: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 14.5, *) {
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

    func icon(for bundleID: String, path: String? = nil) -> CGImage? {
        guard !Task.isCancelled else { return nil }
        let key = bundleID as NSString
        if let cached = images.object(forKey: key) { return cached }
        guard let file = path ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)?.path else { return nil }
        let icon = NSWorkspace.shared.icon(forFile: file)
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

struct AppRowIcon: View {
    let bundleID: String
    var path: String? = nil
    @State private var thumbnail: CGImage?

    var body: some View {
        Group {
            if let thumbnail {
                Image(decorative: thumbnail, scale: 2).resizable()
            } else {
                Image(systemName: "app").foregroundStyle(.secondary)
            }
        }
        .accessibilityHidden(true)
        .task(id: bundleID) {
            thumbnail = nil
            let result = await AppIconCache.shared.icon(for: bundleID, path: path)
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
    @State private var editing: BindingEntry?
    @State private var deleting: BindingEntry?

    private func matches(_ name: String) -> Bool {
        search.isEmpty || name.localizedCaseInsensitiveContains(search)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Shortcuts").font(.title2.weight(.semibold))
                Spacer()
                TextField(custom ? "Search shortcuts" : "Search apps", text: $search)
                    .textFieldStyle(.roundedBorder).frame(maxWidth: 210)
            }
            HStack {
                Picker("Category", selection: $custom) { Text("Apps").tag(false); Text("Custom").tag(true) }
                    .pickerStyle(.segmented).labelsHidden().frame(width: 150)
                Spacer()
                if custom { Button { adding = true } label: { Label("Add", systemImage: "plus") } }
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if custom { customSection } else { appSections }
                }.padding(.horizontal, 3)
            }
        }
        .onAppear { model.refreshApps() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if !custom { model.refreshApps() }
        }
        .sheet(isPresented: $adding) { ActionEditor(model: model) }
        .sheet(item: $editing) { entry in ActionEditor(model: model, original: entry) }
        .alert(item: $deleting) { entry in
            Alert(title: Text("Delete “\(entry.name)”?"),
                  message: Text("This removes the action and its shortcut from Hotkey. The original file or workflow stays untouched."),
                  primaryButton: .destructive(Text("Delete")) { model.remove(entry) },
                  secondaryButton: .cancel())
        }
        .onChange(of: custom) { _ in search = "" }
    }

    @ViewBuilder private var customSection: some View {
        let entries = model.library.entries.filter {
            if case .application = $0.target { return false }
            return matches($0.name)
        }
        if entries.isEmpty {
            Text(search.isEmpty ? "Add an action to create a shortcut." : "No matching shortcuts.")
                .foregroundStyle(.secondary)
        }
        ForEach(entries) { entry in
            entryRow(entry)
                .contextMenu {
                    Button("Edit Action…") { editing = entry }
                    if entry.chord != nil {
                        Button("Clear Shortcut") { model.assign(entry: entry, chord: nil) }
                    }
                    Divider()
                    Button("Delete Action…", role: .destructive) { deleting = entry }
                }
        }
    }

    @ViewBuilder private var appSections: some View {
        let installed = Set(model.apps.map(\.id))
        let assigned = model.library.entries.filter {
            if case .application = $0.target { return true }
            return false
        }
        let ids = Set(assigned.compactMap { entry -> String? in
            if case .application(let id) = entry.target { return id }
            return nil
        })
        let visible = assigned.filter { matches($0.name) }
        let other = model.apps.filter {
            !ids.contains($0.id) && (!search.isEmpty || !$0.hiddenByDefault) && matches($0.name)
        }
        if !visible.isEmpty {
            Text("Assigned").font(.headline).padding(.bottom, 8)
            ForEach(visible) { entry in
                if case .application(let id) = entry.target {
                    entryRow(entry, missing: !installed.isEmpty && !installed.contains(id))
                }
            }
        }
        if !other.isEmpty {
            Text(visible.isEmpty ? "Applications" : "Other Applications")
                .font(.headline).padding(.top, visible.isEmpty ? 0 : 20).padding(.bottom, 8)
            ForEach(other) { app in
                HStack(spacing: 10) {
                    AppRowIcon(bundleID: app.id, path: app.url.path).frame(width: 24, height: 24)
                    Text(app.name).lineLimit(1)
                    Spacer()
                    ShortcutInput(model: model, chord: nil) { model.assign(app: app, chord: $0) }
                }.shortcutRow()
            }
        } else if visible.isEmpty && !search.isEmpty {
            Text("No matching apps.").foregroundStyle(.secondary)
        }
    }

    private func entryRow(_ entry: BindingEntry, missing: Bool = false) -> some View {
        HStack(spacing: 10) {
            MapIcon(entry: entry).frame(width: 24, height: 24)
            Text(entry.name + (missing ? " (not installed)" : "")).lineLimit(1)
            Spacer()
            if let warning = model.unavailable[entry.id] {
                Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange).help(warning)
            }
            HStack(spacing: 0) {
                ShortcutInput(model: model, chord: entry.chord) { model.assign(entry: entry, chord: $0) }
                if custom {
                    Button { editing = entry } label: {
                        Image(systemName: "pencil").frame(width: 22, height: 24).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).help("Edit action").accessibilityLabel("Edit " + entry.name)
                    Button(role: .destructive) { deleting = entry } label: {
                        Image(systemName: "trash").frame(width: 22, height: 24).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).help("Delete action").accessibilityLabel("Delete " + entry.name)
                }
            }
        }.shortcutRow()
    }
}

extension View {
    func shortcutRow() -> some View {
        padding(.horizontal, 12).frame(minHeight: 43)
            .background(.primary.opacity(0.045))
            .overlay(alignment: .bottom) { Divider().padding(.leading, 46) }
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
private struct ActionEditor: View {
    let original: BindingEntry?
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

    init(model: HotkeyModel, original: BindingEntry? = nil) {
        self.model = model
        self.original = original
        guard let original else { return }
        _chord = State(initialValue: original.chord)
        switch original.target {
        case .website(let site):
            _url = State(initialValue: site.absoluteString)
            _name = State(initialValue: original.name == site.host ? "" : original.name)
        case .item:
            _choice = State(initialValue: .file)
        case .screenshot(let destination):
            _choice = State(initialValue: destination == .desktop ? .save : .copy)
        case .shortcut(let title):
            _choice = State(initialValue: .appleShortcut)
            _workflow = State(initialValue: title)
        case .window(let action):
            _choice = State(initialValue: .window)
            _windowAction = State(initialValue: action)
        case .application: break
        }
    }

    private var existingFile: BindingEntry? {
        guard let original, case .item = original.target else { return nil }
        return original
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(original == nil ? "Add Action" : "Edit Action").font(.title3.weight(.semibold))
            Form {
                Picker("Action", selection: $choice) { ForEach(ActionChoice.allCases) { Text($0.rawValue).tag($0) } }
                switch choice {
                case .website:
                    TextField("URL", text: $url, prompt: Text("https://example.com"))
                    TextField("Name (optional)", text: $name)
                    Text("Hotkey may request an icon when you save a new site.")
                        .font(.caption).foregroundStyle(.secondary)
                case .file:
                    HStack {
                        Text(selected?.lastPathComponent ?? existingFile?.name ?? "Select a file or folder")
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
                Button(original == nil ? "Add" : "Save") { save() }
                    .disabled(original == nil && chord == nil)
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
    private func save() {
        do {
            let target: Target
            let title: String
            switch choice {
            case .website:
                guard let valid = Library.website(url) else { throw Failure("Enter a valid HTTP or HTTPS URL.") }
                target = .website(valid)
                let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
                title = trimmed.isEmpty ? (valid.host ?? url) : trimmed
            case .file:
                if let selected {
                    target = .item(try selected.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil))
                    title = selected.lastPathComponent
                } else if let existingFile {
                    target = existingFile.target
                    title = existingFile.name
                } else { throw Failure("Choose a file or folder.") }
            case .appleShortcut:
                guard !workflow.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw Failure("Enter an existing Apple Shortcut name.") }
                target = .shortcut(workflow)
                title = workflow
            case .save: target = .screenshot(.desktop); title = choice.rawValue
            case .copy: target = .screenshot(.clipboard); title = choice.rawValue
            case .window: target = .window(windowAction); title = windowAction.rawValue
            }
            let entry = BindingEntry(id: original?.id ?? UUID(), name: title, target: target, chord: chord)
            if model.saveAction(entry, replacing: original) { dismiss() }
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
