// Listens to MIDI inputs through CoreMIDI: the interface's own and any controller. Several apps can listen to the same input,
// so this never takes notes away from a music app.
import CoreMIDI
import Foundation

struct MidiEvent: Encodable, Equatable {
    enum Kind: String, Encodable { case note, cc, pc, bend, press }
    let k: Kind
    let n: Int      // note, controller or program number
    let v: Int      // 0...127
    let ch: Int     // 1...16
}

final class MidiIn: @unchecked Sendable {
    /// Both are called on the main queue.
    var onEvents: (([MidiEvent]) -> Void)?
    var onSource: ((Bool) -> Void)?

    private let match: String
    private var client = MIDIClientRef()
    private var port = MIDIPortRef()
    private var sources = Set<MIDIEndpointRef>()    // main queue only
    private let lock = NSLock()
    private var pending: [MidiEvent] = []
    private var flushScheduled = false

    /// `match`: listen to every source whose name contains this. Empty means all.
    init(match: String) { self.match = match }

    /// False if macOS's MIDI service isn't available.
    @discardableResult
    func start() -> Bool {
        let st = MIDIClientCreateWithBlock("UltraMix" as CFString, &client) { [weak self] note in
            guard note.pointee.messageID == .msgSetupChanged else { return }
            DispatchQueue.main.async { self?.rescan() }
        }
        guard st == noErr else { return false }
        guard MIDIInputPortCreateWithProtocol(client, "Input" as CFString, ._1_0, &port, { [weak self] list, _ in
            self?.receive(list)
        }) == noErr else { return false }
        rescan()
        return true
    }

    func rescan() {
        var found = Set<MIDIEndpointRef>()
        for i in 0..<MIDIGetNumberOfSources() {
            let src = MIDIGetSource(i)
            guard src != 0, match.isEmpty || name(src).localizedCaseInsensitiveContains(match) else { continue }
            found.insert(src)
            if !sources.contains(src) { MIDIPortConnectSource(port, src, nil) }
        }
        sources = found
        onSource?(!found.isEmpty)
    }

    private func name(_ e: MIDIEndpointRef) -> String {
        var s: Unmanaged<CFString>?
        guard MIDIObjectGetStringProperty(e, kMIDIPropertyDisplayName, &s) == noErr, let s else { return "" }
        return s.takeRetainedValue() as String
    }

    /// Runs on CoreMIDI's own thread.
    private func receive(_ list: UnsafePointer<MIDIEventList>) {
        var events: [MidiEvent] = []
        let wordsOffset = MemoryLayout<MIDIEventPacket>.offset(of: \MIDIEventPacket.words)!
        for packet in list.unsafeSequence() {
            // Read the words in place: a packet in a list can be shorter than the struct.
            let raw = UnsafeRawPointer(packet)
            let count = Int(packet.pointee.wordCount)
            let words = (0..<count).map { raw.load(fromByteOffset: wordsOffset + 4 * $0, as: UInt32.self) }
            events += MidiIn.parse(words)
        }
        guard !events.isEmpty else { return }
        lock.lock()
        pending = Array((pending + events).suffix(64))
        let schedule = !flushScheduled
        flushScheduled = true
        lock.unlock()
        if schedule { DispatchQueue.main.asyncAfter(deadline: .now() + 0.015) { self.flush() } }
    }

    private func flush() {
        lock.lock()
        let events = pending
        pending = []
        flushScheduled = false
        lock.unlock()
        onEvents?(events)
    }

    /// Universal MIDI Packet words to events. Skips note-offs, clock and other system messages.
    static func parse(_ w: [UInt32]) -> [MidiEvent] {
        var out: [MidiEvent] = [], i = 0
        while i < w.count {
            let x = w[i], type = x >> 28
            if type == 2 {                                   // MIDI 1.0 channel voice
                let ch = Int((x >> 16) & 0xF) + 1, a = Int((x >> 8) & 0x7F), b = Int(x & 0x7F)
                switch (x >> 20) & 0xF {
                case 0x9 where b > 0: out.append(MidiEvent(k: .note, n: a, v: b, ch: ch))
                case 0xA: out.append(MidiEvent(k: .press, n: a, v: b, ch: ch))
                case 0xB: out.append(MidiEvent(k: .cc, n: a, v: b, ch: ch))
                case 0xC: out.append(MidiEvent(k: .pc, n: a, v: 0, ch: ch))
                case 0xD: out.append(MidiEvent(k: .press, n: 0, v: a, ch: ch))
                case 0xE: out.append(MidiEvent(k: .bend, n: 0, v: b, ch: ch))
                default: break
                }
            }
            switch type {                                    // message length in words
            case 0, 1, 2, 6, 7: i += 1
            case 3, 4, 8, 9, 10: i += 2
            case 11, 12: i += 3
            default: i += 4
            }
        }
        return out
    }
}
