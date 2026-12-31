# Hotkey

<img src="Artwork/Hotkey.svg" alt="Hotkey logo" width="112">

A free, native macOS shortcut manager. macOS 13 Ventura and later, Intel and Apple Silicon.

## Development milestone

- Menu bar utility with optional launch at login.
- Apps and Custom settings tabs, native system appearance.
- Shortcuts lists assigned apps first. Search also includes hidden helpers. Click a field, record a modified key combination, or clear it with Delete. Valid changes persist automatically. Common shortcut overrides require confirmation.
- Launch, focus and minimize apps (Accessibility is needed for window operations). Spaces and multiple-window behavior still require testing on real Macs.
- Custom website, file/folder, screenshot, window and existing Apple Shortcut actions. In Custom, use the pencil to edit or the trash button to delete an action after confirmation. Pressing Delete in the recorder clears only the key combination and keeps the custom action.
- Open the Keyboard Map from the menu bar or Control + Option + Space. Hover over a shared key to preview its assignments or click to list them. Hold modifiers for exact matches, or select a combination from the menu to pin it. Click a shortcut to edit it or its app name to run it. The initial map uses a simplified US keyboard layout; international layouts and complete function-key coverage are future work.
- Local, versioned JSON at `~/Library/Application Support/Hotkey/shortcuts.json`. No polling, external dependencies or backend.
- Saving a new website action requests the site’s `/favicon.ico` in the background on a cache miss. The request excludes the page path, query, fragment and cookies and does not follow redirects. Thumbnails are cached in `~/Library/Caches/com.shashank.hotkey/WebsiteIcons`. Existing websites without cached icons use a globe. Opening the map and running a shortcut never trigger icon downloads.

## Brand assets

- [Hotkey.svg](Artwork/Hotkey.svg): scalable, transparent app and website logo.
- [Hotkey.png](Artwork/Hotkey.png): 1024 × 1024 transparent, lossless app icon source.
- [MenuBar.svg](Artwork/MenuBar.svg): monochrome `⌘ H` mark for compact placements.
- The macOS menu bar displays the same symbol using native text, adapting to the system appearance. The brand mark is not a registered shortcut.

The packaging script generates the native multi-resolution ICNS from the PNG for Finder, Dock and the application bundle.

## Permissions

On the first manual launch after this update, Launch at login is preselected.
Continue applies the choice and opens Keyboard Map. Closing setup leaves login
registration unchanged and offers setup again on the next manual launch.
Subsequent manual launches open Keyboard Map. Login launches register shortcuts
and stay in the menu bar without opening windows. Change this in Settings → General.

Hotkey offers Accessibility (window controls) and Screen Recording
(screenshot shortcuts) in a single setup window. Each permission opens its native macOS
request when you select Allow. You can skip either permission, revisit Permissions from
the menu bar or Settings, and refresh status after granting access. The setup window
does not reopen automatically on later logins. macOS may require restarting Hotkey
after a permission change. Desktop or other protected-folder access may still be
requested by macOS when a user first uses a file action. No Input Monitoring,
Full Disk Access or microphone access is requested.

## Build and test

### Daily development

On macOS 13+ with Xcode (or compatible Xcode Command Line Tools):

```sh
swift test
bash Scripts/build-macos.sh --dev
open .build/dev/Hotkey.app
```

This builds only your Mac's native architecture in debug mode, reuses SwiftPM's incremental build cache, and creates an ad-hoc signed development app at a stable path. Quit Hotkey from the menu bar before rebuilding. Reopen the app after each build; SwiftUI code changes are not hot-reloaded. The app uses the same local configuration as the release app, so avoid running both simultaneously. Accessibility or other permissions may need to be granted again after rebuilding. For source-level debugging, open Package.swift in Xcode and run the Hotkey scheme.

For performance testing, replace `--dev` with `--profile`. This uses release optimizations for the current Mac and writes to the same app path.

### Release-style builds

```sh
bash Scripts/build-macos.sh --release
```

The script builds both native CPU architectures, combines them for the Universal build, verifies them with lipo and packages three DMGs into dist/. Development builds use ad-hoc signing. Install the app from the image to test menu bar, Launch at Login and permissions using a stable bundle path. Running the Swift package executable directly is not an equivalent installation test.

GitHub Actions runs the tests, packages the debug app, and builds the three development DMGs. Public distribution requires a Developer ID Application certificate and notarization. The script supports HOTKEY_SIGN_IDENTITY and HOTKEY_NOTARY_PROFILE (an already configured notarytool keychain profile). Signing credentials are not stored in Git. CI artifacts are development builds, not public releases.

## Next milestones

- Test launch/focus/minimize, modifier recording, accessibility, permissions, sleep/wake and login on Intel and Apple Silicon.
- Profile startup, idle CPU/memory and trigger latency.
- Improve layout-specific key labels and visual map, application picker, and custom action search.
- Prototype Hyper Key, global trackpad gestures and mouse bindings on actual hardware. Raw multi-touch has OS compatibility and permission risks; no listener is implemented yet.
- Add more system actions, keystroke remapping, scripts and multi-action workflows.
- Developer ID signing and notarized public distribution.
