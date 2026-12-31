import ApplicationServices
import AppKit
import Bindings
import CoreGraphics
import Foundation

struct InstalledApp: Identifiable, Equatable {
    let id: String
    let name: String
    let url: URL
    let hiddenByDefault: Bool
}

enum InstalledApps {
    static func list() -> [InstalledApp] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let roots = [URL(fileURLWithPath: "/Applications"),
                     URL(fileURLWithPath: "/System/Applications"),
                     URL(fileURLWithPath: "/System/Library/CoreServices"),
                     home.appendingPathComponent("Applications")]
        var apps = [String: InstalledApp]()
        for root in roots {
            guard let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.isDirectoryKey],
                                                             options: [.skipsHiddenFiles]) else { continue }
            for case let url as URL in files {
                guard url.pathExtension.lowercased() == "app" else { continue }
                files.skipDescendants()
                guard let bundle = Bundle(url: url), let id = bundle.bundleIdentifier,
                      id != Bundle.main.bundleIdentifier, apps[id] == nil else { continue }
                let name = FileManager.default.displayName(atPath: url.path)
                let helper = (bundle.object(forInfoDictionaryKey: "LSBackgroundOnly") as? Bool == true)
                    || (bundle.object(forInfoDictionaryKey: "LSUIElement") as? Bool == true)
                    || (url.path.hasPrefix("/System/Library/CoreServices/") && id != "com.apple.finder"
                        && !url.path.hasPrefix("/System/Library/CoreServices/Applications/"))
                apps[id] = InstalledApp(id: id, name: name, url: url, hiddenByDefault: helper)
            }
        }
        return apps.values.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}

@MainActor
enum Actions {
    static func execute(_ target: Target) async throws {
        switch target {
        case .application(let id):
            try await toggleApplication(id)
        case .website(let url):
            guard NSWorkspace.shared.open(url) else { throw Failure("Could not open the website.") }
        case .item(let bookmark):
            var stale = false
            let url = try URL(resolvingBookmarkData: bookmark, options: [.withoutUI], relativeTo: nil, bookmarkDataIsStale: &stale)
            guard NSWorkspace.shared.open(url) else { throw Failure("Could not open the file or folder.") }
        case .shortcut(let name):
            try await process("/usr/bin/shortcuts", ["run", name])
        case .screenshot(let destination):
            guard CGPreflightScreenCaptureAccess() else {
                throw Failure("Allow Screen Recording from Hotkey’s Permissions menu, then try again.")
            }
            var arguments = ["-x", "-m"]
            if destination == .clipboard { arguments.append("-c") }
            else {
                let desktop = try FileManager.default.url(for: .desktopDirectory, in: .userDomainMask, appropriateFor: nil, create: false)
                arguments.append(desktop.appendingPathComponent("Hotkey-\(UUID()).png").path)
            }
            try await process("/usr/sbin/screencapture", arguments)
        case .window(let action):
            try arrangeWindow(action)
        }
    }

    private static func toggleApplication(_ id: String) async throws {
        if let running = NSRunningApplication.runningApplications(withBundleIdentifier: id).first {
            if running.isActive && !running.isHidden {
                guard AXIsProcessTrusted() else { throw Failure("Allow Accessibility in Settings to minimize application windows.") }
                let windows = windowsFor(running)
                guard !windows.isEmpty else { return }
                var changed = false
                for window in windows {
                    if AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanTrue) == .success { changed = true }
                }
                if !changed { throw Failure("This application has no windows that can be minimized.") }
            } else {
                if running.isHidden { running.unhide() }
                let windows = AXIsProcessTrusted() ? windowsFor(running) : []
                if !windows.isEmpty {
                    var restored = true
                    // Restore only if all windows were minimized.
                    if windows.allSatisfy({ isMinimized($0) }), let first = windows.first {
                        restored = AXUIElementSetAttributeValue(first, kAXMinimizedAttribute as CFString, kCFBooleanFalse) == .success
                        if restored { AXUIElementPerformAction(first, kAXRaiseAction as CFString) }
                    }
                    if restored && running.activate(options: [.activateIgnoringOtherApps]) { return }
                }
                // Reopen closed windows, or let Launch Services handle inaccessible apps.
                if let url = running.bundleURL {
                    _ = try await NSWorkspace.shared.openApplication(at: url, configuration: .init())
                } else {
                    running.activate(options: [.activateIgnoringOtherApps])
                }
            }
        } else {
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else {
                throw Failure("This application is no longer installed.")
            }
            _ = try await NSWorkspace.shared.openApplication(at: url, configuration: .init())
        }
    }

    private static func windowsFor(_ app: NSRunningApplication) -> [AXUIElement] {
        var value: CFTypeRef?
        AXUIElementCopyAttributeValue(AXUIElementCreateApplication(app.processIdentifier), kAXWindowsAttribute as CFString, &value)
        return value as? [AXUIElement] ?? []
    }
    private static func isMinimized(_ window: AXUIElement) -> Bool {
        var value: CFTypeRef?
        AXUIElementCopyAttributeValue(window, kAXMinimizedAttribute as CFString, &value)
        return (value as? Bool) == true
    }

    private static func arrangeWindow(_ action: WindowAction) throws {
        guard AXIsProcessTrusted() else { throw Failure("Allow Accessibility in Settings to manage windows.") }
        guard let app = NSWorkspace.shared.frontmostApplication, let screen = NSScreen.main,
              let originScreen = NSScreen.screens.first else { throw Failure("No active application or display.") }
        var raw: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(AXUIElementCreateApplication(app.processIdentifier),
                                                     kAXFocusedWindowAttribute as CFString, &raw)
        guard result == .success, let raw, CFGetTypeID(raw) == AXUIElementGetTypeID() else {
            throw Failure("No focused window.")
        }
        let window = raw as! AXUIElement
        var rect = screen.visibleFrame
        if action != .maximize {
            rect.size.width /= 2
            if action == .rightHalf { rect.origin.x += rect.width }
        }
        var point = CGPoint(x: rect.minX, y: originScreen.frame.maxY - rect.maxY)
        var size = rect.size
        guard let position = AXValueCreate(.cgPoint, &point), let dimensions = AXValueCreate(.cgSize, &size),
              AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, dimensions) == .success,
              AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, position) == .success else {
            throw Failure("This window could not be resized.")
        }
    }

    static func process(_ executable: String, _ arguments: [String]) async throws {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: executable)
        task.arguments = arguments
        let status: Int32 = try await withCheckedThrowingContinuation { continuation in
            task.terminationHandler = { process in continuation.resume(returning: process.terminationStatus) }
            do { try task.run() } catch { continuation.resume(throwing: error) }
        }
        guard status == 0 else { throw Failure("Action failed (exit \(status)). Check its permissions and configuration.") }
    }
}
