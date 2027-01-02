// Checks the page, the bridge, the model, presets and MIDI on a real Mac, without the interface.
// It uses its own settings and a temporary presets folder, and never opens the audio device.
import AppKit
import CoreMIDI
import WebKit

@MainActor
final class SelfTest {
    private let app: AppDelegate
    private var failures = 0
    init(_ app: AppDelegate) { self.app = app }

    func run() { Task { await steps() } }

    private func check(_ ok: Bool, _ what: String) {
        print(ok ? "ok    \(what)" : "::error title=Self-test::\(what)")
        if !ok { failures += 1 }
    }
    private func js(_ code: String) async -> Any? {
        await withCheckedContinuation { c in
            app.bridge.web.evaluateJavaScript("(()=>{\(code)})()") { r, e in
                if let e { print("::error title=Self-test JavaScript::\(e)"); self.failures += 1 }
                nonisolated(unsafe) let v = r
                c.resume(returning: v)
            }
        }
    }
    private func wait(_ s: Double) async { try? await Task.sleep(nanoseconds: UInt64(s * 1e9)) }
    private func until(_ seconds: Double, _ cond: () -> Bool) async -> Bool {
        for _ in 0..<Int(seconds * 20) { if cond() { return true }; await wait(0.05) }
        return cond()
    }

    private func steps() async {
        let model = app.model!, bridge = app.bridge!
        guard await until(30, { bridge.pageReady }) else { check(false, "the page did not load"); finish(); return }
        check(true, "page loaded")
        await wait(0.5)
        let text = await js("return document.getElementById('status').textContent") as? String
        check(text == "Not connected", "without hardware the status is 'Not connected' (got \(text ?? "nil"))")
        check(model.mixes.allSatisfy { $0 == Mix() }, "opening the page changes nothing in the mixer")
        let size = await js("const d=document.documentElement;return [innerWidth,innerHeight,d.scrollWidth,d.scrollHeight].join(' ')") as? String ?? ""
        let n = size.split(separator: " ").compactMap { Int($0) }
        check(n.count == 4 && n[2] <= n[0] && n[3] <= n[1], "the mixer fits the default window (window and page: \(size))")

        // Page to model
        _ = await js("document.getElementById('mute0').click();const k=(i,key)=>document.getElementById(i).dispatchEvent(new KeyboardEvent('keydown',{key,bubbles:true}));k('fd1','End');k('fx1','End');document.getElementById('link2').click();document.getElementById('prog5').click()")
        await wait(0.3)
        check(model.mixes[0].strips[0].mute, "MUTE reaches the model")
        check(model.mixes[0].strips[1].db == 0, "a fader reaches the model (got \(model.mixes[0].strips[1].db))")
        check(model.fxSend[1] == 0, "an FX knob reaches the model")
        check(model.mixes[0].links[1] && model.mixes[0].strips[2].pan == -1 && model.mixes[0].strips[3].pan == 1, "a stereo link reaches the model")
        check(model.fxProgram == 5, "the effect reaches the model")

        // Presets, through the page
        let saved = model.mixes
        _ = await js("document.getElementById('pname').value='Self-test';document.getElementById('dform').requestSubmit()")
        await wait(0.4)
        check(model.presetNames == ["Self-test"], "a preset is saved (got \(model.presetNames))")
        _ = await js("document.getElementById('mute0').click()")
        await wait(0.3)
        check(model.mixes != saved, "editing after saving changes the mix")
        _ = await js("const p=document.getElementById('preset');p.value='p:Self-test';p.dispatchEvent(new Event('change'))")
        await wait(0.5)
        check(model.mixes == saved, "loading the preset restores the mix")
        let pressed = await js("return document.getElementById('mute0').getAttribute('aria-pressed')") as? String
        check(pressed == "true", "the page shows the loaded preset")
        _ = await js("document.getElementById('undo').click()")
        await wait(0.3)
        check(model.mixes != saved, "undo brings back the mix from before loading")

        // Themes
        _ = await js("const t=document.getElementById('theme');t.value='light';t.dispatchEvent(new Event('change'))")
        await wait(0.3)
        check(Look.saved?.theme == "light" && app.window.appearance?.name == .aqua, "the window follows the light theme")
        _ = await js("const t=document.getElementById('theme');t.value='dark';t.dispatchEvent(new Event('change'))")
        await wait(0.3)
        check(app.window.appearance?.name == .darkAqua && app.window.backgroundColor == Look.saved?.background, "the window follows the dark theme")

        // Meters
        _ = await js("ftu.meters([...Array(16).fill(0),0.5,1])")
        let peak = await js("return document.getElementById('pk16').textContent") as? String
        check(peak == "pk 0.0", "meters show levels (got \(peak ?? "nil"))")

        await midi()
        await picture()
        finish()
    }

    private func midi() async {
        check(MidiIn.parse([0x2099_2664, 0x2089_2600, 0x10F8_0000, 0x20B9_0440])
            == [MidiEvent(k: .note, n: 38, v: 100, ch: 10), MidiEvent(k: .cc, n: 4, v: 64, ch: 10)], "MIDI messages are read correctly")
        var client = MIDIClientRef(), source = MIDIEndpointRef()
        guard MIDIClientCreate("UltraMix test" as CFString, nil, nil, &client) == noErr,
              MIDISourceCreateWithProtocol(client, "UltraMix self-test" as CFString, ._1_0, &source) == noErr else {
            print("skip  live MIDI: this Mac has no MIDI service"); return
        }
        await wait(1)
        app.bridge.midi.rescan()
        await wait(0.3)
        _ = await js("document.getElementById('midilog').showPopover()")
        var list = MIDIEventList()
        withUnsafeMutablePointer(to: &list) { l in
            var word: UInt32 = 0x2099_2664      // channel 10, note 38, velocity 100
            let p = MIDIEventListInit(l, ._1_0)
            _ = MIDIEventListAdd(l, MemoryLayout<MIDIEventList>.size, p, 0, 1, &word)
            MIDIReceivedEventList(source, l)
        }
        await wait(0.5)
        let row = await js("return document.getElementById('mrows').textContent") as? String ?? ""
        check(row.contains("Snare") && row.contains("100"), "a MIDI note shows up in the list (got '\(row)')")
        _ = await js("document.getElementById('midilog').hidePopover()")

        // Map the Master fader, then move it from outside
        func cc(_ value: UInt32) {
            var list = MIDIEventList(), word = 0x20B0_0700 | value      // channel 1, controller 7
            let p = MIDIEventListInit(&list, ._1_0)
            _ = MIDIEventListAdd(&list, MemoryLayout<MIDIEventList>.size, p, 0, 1, &word)
            MIDIReceivedEventList(source, &list)
        }
        _ = await js("document.getElementById('mapstart').click();document.querySelector('.spot[data-id=mf]').click()")
        cc(127)
        await wait(0.5)
        check(MidiMap.saved?.items == ["mf": "cc:7:1"], "a mapping is learned and saved (got \(String(describing: MidiMap.saved?.items)))")
        _ = await js("document.getElementById('mapdone').click();document.getElementById('conn').checked=true")
        cc(0)
        await wait(0.5)
        check(app.model.mix.master.db == -.infinity, "a mapped controller moves the Master fader (got \(app.model.mix.master.db))")
        MIDIClientDispose(client)
    }

    private func picture() async {
        guard let i = CommandLine.arguments.firstIndex(of: "--selftest"), i + 1 < CommandLine.arguments.count else { return }
        _ = await js("ftu.state({ui:\(uiJSON()),connected:true,released:0,clock:0,locked:false,rate:48000,buffer:5,always:true,macvol:true,presets:['Self-test'],preset:null,edited:false,force:true});ftu.meters([.3,.4,0,0,0,0,0,0,.5,.45,0,0,0,0,0,0,.5,.45])")
        await wait(0.3)
        let image: NSImage? = await withCheckedContinuation { c in
            app.bridge.web.takeSnapshot(with: nil) { i, _ in c.resume(returning: i) }
        }
        if let t = image?.tiffRepresentation, let png = NSBitmapImageRep(data: t)?.representation(using: .png, properties: [:]) {
            try? png.write(to: URL(fileURLWithPath: CommandLine.arguments[i + 1]))
        }
    }
    private func uiJSON() -> String { String(decoding: (try? JSONEncoder().encode(app.model.ui)) ?? Data(), as: UTF8.self) }

    private func finish() {
        print(failures == 0 ? "Self-test passed" : "Self-test: \(failures) failed")
        fflush(stdout)
        exit(failures == 0 ? 0 : 1)
    }
}
