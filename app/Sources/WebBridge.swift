// Connects the web interface (ui/index.html) to the mixer model. The page sends the whole mixer
// state after an edit and the model sends only the differences to the driver. The app sends the page
// its state, meter levels and MIDI events.
import AppKit
import Combine
import WebKit

/// The mixer as the page stores it. JSON has no infinity, so "off" is -999 dB.
struct UIMixer: Codable, Equatable {
    struct Strip: Codable, Equatable { var db, pan: Double; var mute, solo: Bool }
    struct Master: Codable, Equatable { var db, bal, w: Double; var L, R, swap: Bool }
    struct Mix: Codable, Equatable { var s: [Strip]; var l: [Bool]; var m: Master }
    var pair: Int
    var mix: [Mix]
    var send: [Double]
    var prog: Int
    var fx: [Double]        // volume, duration, feedback, 0...127
    var ret: [Double]       // Out 1/2, Out 3/4

    var isValid: Bool {
        mix.count == 4 && mix.allSatisfy { $0.s.count == 16 && $0.l.count == 8 } && send.count == 16
            && (0..<8).contains(prog) && fx.count == 3 && fx.allSatisfy { (0...127).contains($0) } && ret.count == 2
    }
}

private func fromUI(_ db: Double) -> Double { db <= kMinDB ? -.infinity : min(0, db) }
private func toUI(_ db: Double) -> Double { db.isFinite ? db : -999 }

@MainActor
extension MixerModel {
    var ui: UIMixer {
        UIMixer(pair: pair, mix: mixes.map { m in
            UIMixer.Mix(s: m.strips.map { .init(db: toUI($0.db), pan: $0.pan, mute: $0.mute, solo: $0.solo) }, l: m.links,
                        m: .init(db: toUI(m.master.db), bal: m.master.balance, w: m.master.width,
                                 L: m.master.muteL, R: m.master.muteR, swap: m.master.swap))
        }, send: fxSend.map(toUI), prog: fxProgram, fx: [fxVolume, fxDuration, fxFeedback],
           ret: [toUI(fxReturnDB(pair: 0)), toUI(fxReturnDB(pair: 1))])
    }

    func apply(_ u: UIMixer) {
        guard u.isValid else { return }
        applyUI(pair: u.pair, mixes: u.mix.map { m in
            Mix(strips: m.s.map { Strip(db: fromUI($0.db), pan: max(-1, min(1, $0.pan)), mute: $0.mute, solo: $0.solo) }, links: m.l,
                master: Master(db: fromUI(m.m.db), balance: max(-1, min(1, m.m.bal)), width: max(0, min(1, m.m.w)),
                               muteL: m.m.L, muteR: m.m.R, swap: m.m.swap))
        }, sends: u.send.map(fromUI), returns: u.ret.map(fromUI), program: u.prog,
           volume: u.fx[0], duration: u.fx[1], feedback: u.fx[2])
    }
}

/// Theme settings. The page owns them; the app remembers them and matches its window.
struct Look: Codable, Equatable {
    var theme: String           // auto, dark, light, flat (dark)
    var contrast, color: Bool
    var flatColor: Bool?        // colored meters in Flat dark
    var bg: String              // #rrggbb, the colour at the top of the page

    static var saved: Look? {
        store.data(forKey: "look").flatMap { try? JSONDecoder().decode(Look.self, from: $0) }
    }
    func save() { store.set(try? JSONEncoder().encode(self), forKey: "look") }

    var appearance: NSAppearance? {     // nil follows the Mac
        theme == "auto" ? nil : NSAppearance(named: theme == "light" ? .aqua : .darkAqua)
    }
    var background: NSColor {
        guard bg.count == 7, let v = Int(bg.dropFirst(), radix: 16) else { return pageColor }
        return NSColor(srgbRed: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1)
    }
}

/// Which MIDI message moves which control. The page owns this; the app remembers it.
struct MidiMap: Codable, Equatable {
    var soft: Bool                  // wait until a knob reaches the value on screen
    var items: [String: String]     // control id: message, such as "cc:7:1"

    static var saved: MidiMap? {
        store.data(forKey: "midiMap").flatMap { try? JSONDecoder().decode(MidiMap.self, from: $0) }
    }
    func save() { store.set(try? JSONEncoder().encode(self), forKey: "midiMap") }
}

/// Everything the page shows apart from meters and MIDI.
private struct PageState: Encodable, Equatable {
    var ui: UIMixer
    var connected: Bool
    var released: Int?          // nil: driver missing, 0: interface missing, >0: borrowed by a test tool
    var clock: Int
    var locked: Bool
    var rate: Double
    var buffer: Int
    var always, macvol: Bool
    var presets: [String]
    var preset: String?
    var edited: Bool
    var force = false
    var error, done: String?
    var undo = false

    enum Keys: String, CodingKey { case ui, connected, released, clock, locked, rate, buffer, always, macvol, presets, preset, edited, force, error, done, undo }
    func encode(to e: Encoder) throws {
        var c = e.container(keyedBy: Keys.self)
        try c.encode(ui, forKey: .ui); try c.encode(connected, forKey: .connected)
        try c.encode(released, forKey: .released)           // the page needs the null
        try c.encode(clock, forKey: .clock); try c.encode(locked, forKey: .locked)
        try c.encode(rate, forKey: .rate); try c.encode(buffer, forKey: .buffer)
        try c.encode(always, forKey: .always); try c.encode(macvol, forKey: .macvol)
        try c.encode(presets, forKey: .presets); try c.encode(preset, forKey: .preset)
        try c.encode(edited, forKey: .edited); try c.encode(force, forKey: .force)
        try c.encode(error, forKey: .error); try c.encode(done, forKey: .done); try c.encode(undo, forKey: .undo)
    }
}

/// Lets a click in an inactive window act right away, as in other mixers.
final class MixerWebView: WKWebView {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor
final class WebBridge: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
    let model: MixerModel
    let web: MixerWebView
    let midi: MidiIn
    private(set) var pageReady = false
    var onLook: ((Look) -> Void)?
    private var sent: PageState?
    private var bag = Set<AnyCancellable>()

    init(model: MixerModel) {
        self.model = model
        midi = MidiIn(match: selfTest ? "UltraMix self-test" : "")       // every input, so any controller works
        let cfg = WKWebViewConfiguration()
        web = MixerWebView(frame: .zero, configuration: cfg)
        super.init()
        cfg.userContentController.add(self, name: "ftu")
        web.navigationDelegate = self
        web.underPageBackgroundColor = Look.saved?.background ?? pageColor
        giveSettingsToPage()
        web.isInspectable = true            // Safari > Develop: try out CSS on the running app
        web.allowsMagnification = false

        model.objectWillChange.debounce(for: .milliseconds(30), scheduler: DispatchQueue.main)
            .sink { [weak self] in self?.sendState() }.store(in: &bag)
        model.meterStore.objectWillChange.throttle(for: .milliseconds(38), scheduler: DispatchQueue.main, latest: true)
            .sink { [weak self] in self?.sendMeters() }.store(in: &bag)
        midi.onEvents = { [weak self] e in MainActor.assumeIsolated { self?.call("midi", e) } }
        midi.onSource = { [weak self] f in MainActor.assumeIsolated { self?.call("midiSource", f) } }
        midi.start()

        let page = Bundle.main.resourceURL!.appendingPathComponent("ui/index.html")
        web.loadFileURL(page, allowingReadAccessTo: page.deletingLastPathComponent())
    }

    /// The page reads these before it draws, so it never opens in the wrong theme.
    private func giveSettingsToPage() {
        let scripts = web.configuration.userContentController
        scripts.removeAllUserScripts()
        func give<T: Encodable>(_ name: String, _ value: T?) {
            guard let value, let d = try? JSONEncoder().encode(value) else { return }
            scripts.addUserScript(WKUserScript(source: "window.\(name)=\(String(decoding: d, as: UTF8.self))",
                                               injectionTime: .atDocumentStart, forMainFrameOnly: true))
        }
        give("ftuLook", Look.saved)
        give("ftuMap", MidiMap.saved)
    }

    private func take(_ look: Look?) {
        guard let look else { return }
        look.save()
        giveSettingsToPage()
        web.underPageBackgroundColor = look.background
        onLook?(look)
    }

    // MARK: app -> page

    private func call<T: Encodable>(_ f: String, _ arg: T) {
        guard pageReady, let d = try? JSONEncoder().encode(arg) else { return }
        web.evaluateJavaScript("ftu.\(f)(\(String(decoding: d, as: UTF8.self)))", completionHandler: nil)
    }

    private func state() -> PageState {
        PageState(ui: model.ui, connected: model.connected, released: model.releasedSeconds, clock: model.clockSource,
                  locked: model.spdifLocked, rate: model.sampleRate, buffer: model.usbBufferMs, always: model.keepAlive,
                  macvol: model.useSystemVolume, presets: model.presetNames, preset: model.currentPreset, edited: model.presetModified)
    }

    /// Sends the state if the page doesn't have it yet. `force`: the page must take the mixer part
    /// even if it was edited a moment ago (after loading a preset).
    func sendState(force: Bool = false, done: String? = nil, undo: Bool = false) {
        guard pageReady else { return }
        var s = state()
        if let e = model.presetError { s.error = e; model.presetError = nil }
        let plain = state()
        guard force || done != nil || s.error != nil || plain != sent else { return }
        sent = plain
        s.force = force; s.done = s.error == nil ? done : nil; s.undo = undo
        call("state", s)
    }

    private var lastLevels: [Double] = []
    private func sendMeters() {
        let m = model.meterStore
        let l = (m.levels + m.out).map { ($0 * 1e5).rounded() / 1e5 }
        if l == lastLevels && l.allSatisfy({ $0 == 0 }) { return }
        lastLevels = l
        call("meters", l)
    }

    // MARK: page -> app

    private struct Message: Decodable { let t: String; let ui: UIMixer?; let k: String?; let v: Double?; let name: String?; let look: Look?; let map: MidiMap? }

    func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame, let text = message.body as? String,
              let m = try? JSONDecoder().decode(Message.self, from: Data(text.utf8)) else { return }
        switch m.t {
        case "ready":
            pageReady = true
            take(m.look)
            model.refreshPresets()
            sendState(force: true)
            midi.rescan()
        case "look": take(m.look)
        case "map": m.map?.save(); giveSettingsToPage()
        case "ui":
            guard let u = m.ui else { return }
            model.apply(u)
            sent = state()                  // the page already shows this; don't echo it
        case "set": set(m.k ?? "", m.v ?? 0)
        case "save":
            model.savePreset(named: m.name ?? "")
            sendState(done: "Saved “\(model.currentPreset ?? "")”")
        case "load":
            model.loadPreset(named: m.name ?? "")
            sendState(force: true, done: "Loaded “\(m.name ?? "")”", undo: true)
        case "delete":
            model.deletePreset(named: m.name ?? "")
            sendState()
        default: break
        }
    }

    private func set(_ k: String, _ v: Double) {
        switch k {
        case "clock": model.setClock(Int(v))
        case "rate": if [44100, 48000, 88200, 96000].contains(v) { model.setRate(v) }
        case "buffer": if (4...12).contains(v) { model.setUsbBuffer(Int(v)) }
        case "always": model.keepAlive = v != 0
        case "macvol": model.setUseSystemVolume(v != 0)
        default: break
        }
        // If the driver refuses a change, show its real value again.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            self?.model.refreshSettings(); self?.sent = nil; self?.sendState()
        }
    }

    // The page is local. Nothing else may load in this view.
    func webView(_ w: WKWebView, decidePolicyFor a: WKNavigationAction, decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
        decisionHandler(a.request.url?.isFileURL == true ? .allow : .cancel)
    }
    func webViewWebContentProcessDidTerminate(_ w: WKWebView) { pageReady = false; w.reload() }
}
