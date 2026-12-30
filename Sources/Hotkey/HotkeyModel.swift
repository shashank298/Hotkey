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
    private var recording = false
    private var scanningApps = false
    private var settingsWindow: NSWindow?
    private var mapWindow: NSWindow?
    private var permissionsWindow: NSWindow?
    private let shortcutsSetupKey = "didShowShortcutsV1"
    private let permissionSetupKey = "didPresentPermissionSetupV1"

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
        register(library)
    }

    func refreshApps() {
        // Called on opening settings, never during login.
        guard !scanningApps else { return }
        scanningApps = true
        Task {
            apps = await Task.detached(priority: .userInitiated) { InstalledApps.list() }.value
            scanningApps = false
        }
    }

    func beginRecording() {
        guard !recording else { return }
        recording = true
        hotkeys.clear()
    }
    func endRecording() {
        guard recording else { return }
        recording = false
        register(library)
    }

    func assign(app: InstalledApp, chord: Chord?) {
        var next = library
        if let index = next.entries.firstIndex(where: { $0.target == .application(app.id) }) {
            if let chord { next.entries[index].chord = chord }
            else { next.entries.remove(at: index) }
        } else if let chord {
            next.entries.append(BindingEntry(name: app.name, target: .application(app.id), chord: chord))
        } else { return }
        apply(next, checking: chord)
    }

    func assign(entry: BindingEntry, chord: Chord?) {
        var next = library
        guard let index = next.entries.firstIndex(where: { $0.id == entry.id }) else { return }
        if chord == nil, case .application = entry.target { next.entries.remove(at: index) }
        else { next.entries[index].chord = chord }
        apply(next, checking: chord)
    }
    func add(_ entry: BindingEntry) -> Bool {
        var next = library
        next.entries.append(entry)
        return apply(next, checking: entry.chord)
    }
    func remove(_ entry: BindingEntry) {
        var next = library
        next.entries.removeAll { $0.id == entry.id }
        apply(next, checking: nil)
    }

    @discardableResult private func apply(_ next: Library, checking chord: Chord?) -> Bool {
        guard writable, let store else { message = "Configuration is unavailable; no changes were saved."; return false }
        do {
            try next.validated()
            recording = false
            register(next)
            if let chord, let entry = next.entries.first(where: { $0.chord == chord }),
               let error = unavailable[entry.id] { throw Failure(error) }
            try store.save(next)
            library = next
            message = nil
            return true
        } catch {
            register(library)
            message = error.localizedDescription
            return false
        }
    }

    private func register(_ config: Library) {
        hotkeys.clear()
        unavailable = [:]
        guard !recording else { return }
        do { try hotkeys.register(.mapShortcut) { [weak self] in self?.showMap() } }
        catch { message = "Keyboard Map shortcut unavailable. Open it from the menu bar." }
        for entry in config.entries {
            guard let chord = entry.chord else { continue }
            do {
                try hotkeys.register(chord) { [weak self] in self?.execute(entry) }
            } catch { unavailable[entry.id] = error.localizedDescription }
        }
    }

    func execute(_ entry: BindingEntry) {
        mapWindow?.close()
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

    func showSettings() {
        refreshApps()
        refreshPermissions()
        if settingsWindow == nil {
            settingsWindow = makeWindow(title: "Hotkey",
                                        size: NSSize(width: 860, height: 560),
                                        minimumSize: NSSize(width: 720, height: 460),
                                        rootView: PreferencesView(model: self))
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    func showMap() {
        if mapWindow == nil {
            mapWindow = makeWindow(title: "Keyboard Map",
                                   size: NSSize(width: 800, height: 460),
                                   minimumSize: NSSize(width: 720, height: 420),
                                   rootView: KeyboardMapView(model: self))
        }
        NSApp.activate(ignoringOtherApps: true)
        mapWindow?.makeKeyAndOrderFront(nil)
    }

    func presentFirstLaunch() {
        // Earlier builds showed permissions alone. Give existing testers
        // one introduction to Shortcuts without repeating permission requests.
        if !UserDefaults.standard.bool(forKey: shortcutsSetupKey) {
            showSettings()
            UserDefaults.standard.set(true, forKey: shortcutsSetupKey)
        }
        // Open setup in front so dismissing it leaves Shortcuts visible.
        guard !UserDefaults.standard.bool(forKey: permissionSetupKey) else { return }
        refreshPermissions()
        if !accessibility || !screenRecording {
            showPermissions()
        }
        UserDefaults.standard.set(true, forKey: permissionSetupKey)
    }

    func showPermissions() {
        refreshPermissions()
        if permissionsWindow == nil {
            permissionsWindow = makeWindow(title: "Hotkey Permissions",
                                           size: NSSize(width: 520, height: 340),
                                           minimumSize: NSSize(width: 500, height: 320),
                                           rootView: PermissionSetupView(model: self))
        }
        NSApp.activate(ignoringOtherApps: true)
        permissionsWindow?.makeKeyAndOrderFront(nil)
    }

    func finishPermissionSetup() {
        permissionsWindow?.close()
    }

    func refreshPermissions() {
        loginStatus = SMAppService.mainApp.status
        accessibility = AXIsProcessTrusted()
        screenRecording = CGPreflightScreenCaptureAccess()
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
