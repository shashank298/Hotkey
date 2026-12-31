import AppKit
import ApplicationServices
import Bindings
import CoreGraphics
import ServiceManagement
import SwiftUI

@MainActor
final class HotkeyModel: ObservableObject {
    @Published private(set) var library = Library()
    @Published private(set) var apps: [InstalledApp] = []
    @Published var message: String?
    @Published private(set) var unavailable: [UUID: String] = [:]
    @Published private(set) var loginStatus = SMAppService.mainApp.status
    @Published private(set) var accessibility = AXIsProcessTrusted()
    @Published private(set) var screenRecording = CGPreflightScreenCaptureAccess()

    private let hotkeys = Hotkeys()
    private var store: ConfigurationStore?
    private var writable = false
    private var lastScan: Date?
    private var scanningApps = false
    private var settingsWindow: NSWindow?
    @Published var pane: Pane = .map
    private var permissionsWindow: NSWindow?
    private let setupKey = "completedLoginSetupV1"
    @Published private(set) var settingUp = false

    init() {
        do {
            let directory = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                        appropriateFor: nil, create: true)
            let store = ConfigurationStore(url: directory.appendingPathComponent("Hotkey/shortcuts.json"))
            self.store = store
            library = try store.load()
            writable = true
        } catch {
            message = "Configuration could not be loaded. The existing file has been preserved. \(error.localizedDescription)"
        }
        registerInitialShortcuts()
    }

    func refreshApps(force: Bool = false) {
        // Called on opening settings, never during login.
        guard !scanningApps else { return }
        if !force, let lastScan, Date().timeIntervalSince(lastScan) < 60 { return }
        scanningApps = true
        Task {
            let result = await Task.detached(priority: .userInitiated) { InstalledApps.list() }.value
            lastScan = Date()
            if apps != result { apps = result }
            scanningApps = false
        }
    }

    func beginRecording(onConflict: @escaping () -> Void) {
        hotkeys.onRecordingConflict = onConflict
    }
    func endRecording() {
        hotkeys.onRecordingConflict = nil
    }

    func assign(app: InstalledApp, chord: Chord?) {
        var next = library
        if let index = next.entries.firstIndex(where: { $0.target == .application(app.id) }) {
            if let chord { next.entries[index].chord = chord }
            else { next.entries.remove(at: index) }
        } else if let chord {
            next.entries.append(BindingEntry(name: app.name, target: .application(app.id), chord: chord))
        } else { return }
        apply(next, edited: next.entries.first { $0.target == .application(app.id) }?.id)
    }

    func assign(entry: BindingEntry, chord: Chord?) {
        var next = library
        guard let index = next.entries.firstIndex(where: { $0.id == entry.id }) else { return }
        if chord == nil, case .application = entry.target { next.entries.remove(at: index) }
        else { next.entries[index].chord = chord }
        apply(next, edited: entry.id)
    }
    func saveAction(_ entry: BindingEntry, replacing original: BindingEntry?) -> Bool {
        var next = library
        if let original {
            do { try next.changeCustomAction(original, to: entry) }
            catch { message = error.localizedDescription; return false }
        } else {
            next.entries.append(entry)
        }
        guard apply(next, edited: original?.id) else { return false }
        if case .website(let url) = entry.target {
            if let original, case .website(let previous) = original.target,
               Library.faviconURL(for: previous) == Library.faviconURL(for: url) { return true }
            Task(priority: .utility) {
                if await WebsiteIcons.shared.fetchIfMissing(url) {
                    NotificationCenter.default.post(name: .websiteIconSaved, object: url)
                }
            }
        }
        return true
    }
    func remove(_ entry: BindingEntry) {
        var next = library
        do { try next.changeCustomAction(entry, to: nil) }
        catch { message = error.localizedDescription; return }
        apply(next)
    }

    @discardableResult private func apply(_ next: Library, edited: UUID? = nil) -> Bool {
        guard writable, let store else { message = "Configuration is unavailable; no changes were saved."; return false }
        var staged: [Chord] = []
        do {
            _ = try next.validated()
            // Retry an unavailable shortcut only when the user edits that binding.
            var previous = library
            if let edited, unavailable[edited] != nil,
               next.entries.contains(where: { $0.id == edited && $0.chord != nil }) {
                previous.entries.removeAll { $0.id == edited }
            } else if next == library {
                return true
            }
            let delta = RegistrationDelta(previous: previous, next: next)
            // Keep previous registrations live until both registration and saving succeed.
            for entry in delta.added {
                guard let key = entry.chord else { continue }
                try hotkeys.register(key) { [weak self] in self?.execute(entry) }
                staged.append(key)
            }
            try store.save(next)
            for entry in delta.updated {
                if let key = entry.chord {
                    hotkeys.update(key) { [weak self] in self?.execute(entry) }
                }
            }
            for key in delta.removed { hotkeys.unregister(key) }
            if !unavailable.isEmpty {
                let retained = unavailable.filter { !delta.changedIDs.contains($0.key) }
                if retained != unavailable { unavailable = retained }
            }
            library = next
            if message != nil { message = nil }
            return true
        } catch {
            for key in staged { hotkeys.unregister(key) }
            message = error.localizedDescription
            return false
        }
    }

    private func registerInitialShortcuts() {
        do { try hotkeys.register(.mapShortcut) { [weak self] in self?.showMap() } }
        catch { message = "Keyboard Map shortcut unavailable. Open it from the menu bar." }
        var failures: [UUID: String] = [:]
        for entry in library.entries {
            guard let chord = entry.chord else { continue }
            do {
                try hotkeys.register(chord) { [weak self] in self?.execute(entry) }
            } catch { failures[entry.id] = error.localizedDescription }
        }
        if !failures.isEmpty { unavailable = failures }
    }

    func execute(_ entry: BindingEntry) {
        if pane == .map { settingsWindow?.orderOut(nil) }
        Task {
            do { try await Actions.execute(entry.target) }
            catch { message = error.localizedDescription }
        }
    }
    // Let AppKit own the window's dimensions. Hosting controllers otherwise
    // derive window constraints from their SwiftUI content, which can collapse
    // flexible layouts (such as NavigationSplitView) to their fitting size.
    private func makeWindow<Content: View>(
        title: String, size: NSSize, minimumSize: NSSize, rootView: Content
    ) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: false)
        window.title = title
        window.isReleasedWhenClosed = false

        let hosting = NSHostingController(rootView: rootView)
        hosting.sizingOptions = []
        window.contentViewController = hosting
        // Set sizes after attaching the hosting controller.
        window.contentMinSize = minimumSize
        window.setContentSize(size)
        window.center()
        return window
    }

    func showSettings() { present(.shortcuts) }
    func showMap() { present(.map) }

    private func present(_ destination: Pane) {
        if pane != destination { pane = destination }
        if destination == .shortcuts { refreshApps() }
        refreshPermissions()
        if settingsWindow == nil {
            settingsWindow = makeWindow(title: "Hotkey",
                                        size: NSSize(width: 1000, height: 660),
                                        minimumSize: NSSize(width: 800, height: 510),
                                        rootView: PreferencesView(model: self))
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    func launch(atLogin: Bool) {
        // The model has already registered saved shortcuts, including at login.
        switch LaunchMode(atLogin: atLogin, completedSetup: UserDefaults.standard.bool(forKey: setupKey)) {
        case .background: return
        case .keyboardMap: showMap()
        case .setup:
            settingUp = true
            showPermissions()
        }
    }

    func showPermissions() {
        refreshPermissions()
        if permissionsWindow == nil {
            permissionsWindow = makeWindow(title: "Hotkey Permissions",
                                           size: NSSize(width: 530, height: 440),
                                           minimumSize: NSSize(width: 500, height: 380),
                                           rootView: PermissionSetupView(model: self))
        }
        NSApp.activate(ignoringOtherApps: true)
        permissionsWindow?.makeKeyAndOrderFront(nil)
    }

    func finishPermissionSetup(launchAtLogin: Bool) {
        let initial = settingUp
        if initial {
            refreshPermissions()
            if launchAtLogin && loginStatus == .notRegistered {
                setLogin(true)
            } else if !launchAtLogin && loginStatus == .enabled {
                setLogin(false)
            }
            if launchAtLogin && loginStatus == .requiresApproval {
                message = "Approve Hotkey in System Settings → General → Login Items."
            }
            UserDefaults.standard.set(true, forKey: setupKey)
            settingUp = false
        }
        permissionsWindow?.close()
        if initial { showMap() }
    }

    func refreshPermissions() {
        let status = SMAppService.mainApp.status
        let trusted = AXIsProcessTrusted()
        let capture = CGPreflightScreenCaptureAccess()
        if loginStatus != status { loginStatus = status }
        if accessibility != trusted { accessibility = trusted }
        if screenRecording != capture { screenRecording = capture }
    }
    func setLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
        } catch { message = error.localizedDescription }
        refreshPermissions()
    }
    func requestAccessibility() {
        guard !AXIsProcessTrusted() else { refreshPermissions(); return }
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        refreshPermissions()
    }

    func requestScreenRecording() {
        guard !CGPreflightScreenCaptureAccess() else { refreshPermissions(); return }
        _ = CGRequestScreenCaptureAccess()
        refreshPermissions()
    }
}
