// UltraMix: one window with the web interface, plus the menus.
import AppKit

/// `--selftest [picture.png]` checks the app without hardware and quits.
let selfTest = CommandLine.arguments.contains("--selftest")
let store: UserDefaults = selfTest ? UserDefaults(suiteName: "io.github.umilan.ultra-mixer.selftest")! : .standard
let pageColor = NSColor(srgbRed: 20 / 255, green: 23 / 255, blue: 28 / 255, alpha: 1)     // top of the dark page

@main
enum Main {
    @MainActor static let delegate = AppDelegate()
    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        app.delegate = delegate
        app.run()
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private(set) var model: MixerModel!
    private(set) var bridge: WebBridge!
    private(set) var window: NSWindow!
    private var awake: NSObjectProtocol?

    func applicationDidFinishLaunching(_ n: Notification) {
        if selfTest { store.removePersistentDomain(forName: "io.github.umilan.ultra-mixer.selftest") }
        // Without this macOS slows the app down behind other windows, and MIDI control would lag
        awake = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "MIDI control")
        model = MixerModel()
        bridge = WebBridge(model: model)
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1280, height: 820),
                          // macOS shrinks titled windows to the screen, and build machines have small ones
                          styleMask: selfTest ? .borderless : [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = "UltraMix"
        window.titlebarAppearsTransparent = true
        let match: (Look?) -> Void = { [weak window = self.window] look in
            window?.appearance = look == nil ? NSAppearance(named: .darkAqua) : look?.appearance
            window?.backgroundColor = look?.background ?? pageColor
        }
        match(Look.saved)
        bridge.onLook = match
        window.contentMinSize = NSSize(width: 700, height: 480)
        window.tabbingMode = .disallowed            // one mixer, one window
        window.isReleasedWhenClosed = false
        window.contentView = bridge.web
        window.center()
        if !selfTest { window.setFrameAutosaveName("mixer") }
        NSApp.mainMenu = makeMenu()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        if selfTest { SelfTest(self).run() }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ a: NSApplication) -> Bool { true }
    func applicationSupportsSecureRestorableState(_ a: NSApplication) -> Bool { true }

    // MARK: menus

    private func makeMenu() -> NSMenu {
        let main = NSMenu()
        func menu(_ title: String, _ items: [NSMenuItem]) {
            let m = NSMenu(title: title)
            for x in items { m.addItem(x) }
            let i = NSMenuItem(); i.submenu = m; main.addItem(i)
        }
        func item(_ t: String, _ a: Selector, _ key: String = "", _ mods: NSEvent.ModifierFlags = .command, target: AnyObject? = nil) -> NSMenuItem {
            let i = NSMenuItem(title: t, action: a, keyEquivalent: key); i.keyEquivalentModifierMask = mods; i.target = target; return i
        }
        menu("UltraMix", [
            item("About UltraMix", #selector(about), target: self), .separator(),
            item("Hide UltraMix", #selector(NSApplication.hide(_:)), "h"),
            item("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]),
            item("Show All", #selector(NSApplication.unhideAllApplications(_:))), .separator(),
            item("Quit UltraMix", #selector(NSApplication.terminate(_:)), "q")])
        menu("File", [
            item("Import Preset…", #selector(importPreset), "o", target: self),
            item("Export Preset…", #selector(exportPreset), "e", target: self),
            item("Show Presets Folder", #selector(showPresets), target: self), .separator(),
            item("Close", #selector(NSWindow.performClose(_:)), "w")])
        menu("Edit", [      // for typing a preset name
            item("Cut", #selector(NSText.cut(_:)), "x"), item("Copy", #selector(NSText.copy(_:)), "c"),
            item("Paste", #selector(NSText.paste(_:)), "v"), item("Select All", #selector(NSText.selectAll(_:)), "a")])
        menu("Window", [
            item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"),
            item("Zoom", #selector(NSWindow.performZoom(_:))),
            item("Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control])])
        return main
    }

    @objc private func about() {
        let text = "Mixer for the M-Audio Fast Track Ultra. Works with the open-ftu driver.\nUses code from open-ftu by altucor. GPL-3.0, no warranty.\ngithub.com/umilan/fast-track-ultra"
        NSApp.orderFrontStandardAboutPanel(options: [.credits: NSAttributedString(string: text, attributes: [
            .font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.labelColor])])
    }

    @objc private func importPreset() {
        let p = NSOpenPanel()
        p.canChooseDirectories = false
        p.message = "Choose a mixer preset (.ftupreset, or a file saved with ftu-ctl mix save)"
        guard p.runModal() == .OK, let url = p.url else { return }
        model.importPreset(from: url)
        bridge.sendState(force: true, done: "Loaded “\(url.deletingPathExtension().lastPathComponent)”")
    }

    @objc private func exportPreset() {
        let p = NSSavePanel()
        p.nameFieldStringValue = (model.currentPreset ?? "Mixer") + "." + kPresetExt
        guard p.runModal() == .OK, let url = p.url else { return }
        model.exportPreset(to: url)
        bridge.sendState(done: "Preset exported")
    }

    @objc private func showPresets() {
        try? FileManager.default.createDirectory(at: PresetLibrary.folder, withIntermediateDirectories: true)
        NSWorkspace.shared.open(PresetLibrary.folder)
    }
}
