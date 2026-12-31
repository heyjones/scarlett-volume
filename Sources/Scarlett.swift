// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// Talks to a Scarlett 4th Gen 16i16/18i16/18i20 over the Focusrite Control Protocol.
/// All work happens on a private serial queue. The USB interface is opened on
/// demand and released after a few idle seconds, so Focusrite Control 2 can
/// still be used in between.
final class Scarlett {
    /// An output whose level can be set.
    enum Output: Int, CaseIterable {
        case main, headphones1, headphones2

        /// The headphone output's number, or nil for the main output.
        var headphonesNumber: Int? { self == .main ? nil : rawValue }
        /// The headphone output's name, or nil for the main output.
        var headphonesName: String? { headphonesNumber.map { "Headphones \($0)" } }
    }

    struct State {
        var output: Output
        var volume: Int
        var muted: Bool
        /// Position on a 0...64 scale (64 = 0 dB, 0 = off), like the macOS slider.
        var position: Int
        /// The connected model, e.g. "18i20".
        var model: String?

        /// The position as 0...1, for drawing.
        var level: Double { Double(position) / Double(Scarlett.positions) }
    }

    /// Everything the menu shows.
    struct Snapshot {
        /// One state for each output the connected model has.
        var outputs: [State]
        /// Whether Dim is on, or nil if the model has no Dim setting.
        var dimmed: Bool?
    }

    /// macOS-style scale: 16 coarse steps (4 dB) or 64 fine steps (1 dB) covering
    /// the top 64 dB. The bottom position is the interface's minimum (fully off).
    static let positions = 64
    static let coarseSteps = 16

    private struct Member { let offset: UInt32; let size: UInt32; let notify: UInt32 }
    /// An output's settings. The main output has one volume and one mute; a headphone
    /// output has one of each for left and right, which are always written together.
    private struct Channel { let volumes: [Member]; let mutes: [Member]; let minVolume: Int; let maxVolume: Int }
    private struct Map { let channels: [Output: Channel]; let dim: Member? }
    private typealias Model = (pid: UInt16, name: String)

    /// Supported models by USB product ID, in the order they're looked for.
    private static let models: [Model] = [(0x821d, "18i20"), (0x821c, "18i16"), (0x821b, "16i16")]
    /// Focusrite's USB vendor ID.
    static let vendorID: UInt16 = 0x1235
    /// The USB product IDs of the supported models.
    static let productIDs = Set(models.map(\.pid))

    private let queue = DispatchQueue(label: "scarlett.fcp")
    private var dev: OpaquePointer?
    private var map: Map?
    private var connected: Model?
    private var idleClose: DispatchWorkItem?

    /// The least time between two changes. The interface can put an old value back when
    /// changes come within about 20 ms of each other (measured on an 18i20).
    private static let changeInterval = 0.05
    private var lastChange: TimeInterval = -.infinity

    // Latest-wins slot per output for setPosition, so a dragged slider never builds a backlog.
    private let targetLock = NSLock()
    private var targets: [Output: Int] = [:]

    /// One volume-key press. Coarse steps snap to the 16-step grid, as macOS does.
    func step(_ output: Output, up: Bool, fine: Bool, completion: @escaping (Result<State, Error>) -> Void) {
        run(completion) { dev, map in
            let ch = try self.channel(output, map)
            let pos = self.position(of: try self.read(dev, ch.volumes[0]), ch)
            let next: Int
            if fine {
                next = pos + (up ? 1 : -1)
            } else {
                let g = Scarlett.positions / Scarlett.coarseSteps
                next = up ? (pos / g + 1) * g : (pos % g == 0 ? pos - g : pos - pos % g)
            }
            // A step down above the bottom leaves mute as it is.
            return try self.apply(next, to: output, unmute: up, dev, ch)
        }
    }

    /// Sets an exact level (0...positions), e.g. from the menu slider. Calls made
    /// while one is in flight for the same output collapse into the latest.
    func setPosition(_ position: Int, of output: Output, completion: @escaping (Result<State, Error>) -> Void) {
        targetLock.lock()
        let alreadyQueued = targets[output] != nil
        targets[output] = position
        targetLock.unlock()
        if alreadyQueued { return }
        var taken: Int?  // claimed once, so a retry in run() reuses the same value
        run(completion) { dev, map in
            if taken == nil {
                self.targetLock.lock()
                taken = self.targets.removeValue(forKey: output) ?? position
                self.targetLock.unlock()
            }
            return try self.apply(taken!, to: output, unmute: true, dev, try self.channel(output, map))
        }
    }

    func toggleMute(_ output: Output, completion: @escaping (Result<State, Error>) -> Void) {
        run(completion) { dev, map in
            let ch = try self.channel(output, map)
            try self.write(dev, ch.mutes, try self.read(dev, ch.mutes[0]) == 0 ? 1 : 0)
            return try self.state(of: output, dev, ch)
        }
    }

    /// Turns the interface's own Dim on or off. Reports whether it's now on, and the main output.
    func toggleDim(completion: @escaping (Result<(dimmed: Bool, main: State), Error>) -> Void) {
        run(completion) { dev, map in
            guard let dim = map.dim else { throw FCPError("This Scarlett has no Dim setting") }
            let on = try self.read(dev, dim) == 0
            try self.write(dev, [dim], on ? 1 : 0)
            return (on, try self.state(of: .main, dev, try self.channel(.main, map)))
        }
    }

    func readAll(completion: @escaping (Result<Snapshot, Error>) -> Void) {
        run(completion) { dev, map in
            let states = try Output.allCases.compactMap { output in
                try map.channels[output].map { try self.state(of: output, dev, $0) }
            }
            return Snapshot(outputs: states, dimmed: try map.dim.map { try self.read(dev, $0) != 0 })
        }
    }

    private func channel(_ output: Output, _ map: Map) throws -> Channel {
        guard let ch = map.channels[output] else {
            throw FCPError("This Scarlett has no \(output.headphonesName ?? "main") volume setting")
        }
        return ch
    }

    private func state(of output: Output, _ dev: OpaquePointer, _ ch: Channel) throws -> State {
        let vol = try read(dev, ch.volumes[0])
        return State(output: output, volume: vol, muted: try read(dev, ch.mutes[0]) != 0,
                     position: position(of: vol, ch), model: connected?.name)
    }

    /// Writes a position, with the one mute rule shared by the keys and the slider:
    /// `unmute` clears mute anywhere above the bottom and, like macOS, the bottom mutes.
    /// The bottom doesn't mute headphones, which have no Mute button on the front panel:
    /// their knob would then turn up without any sound. Their minimum is silent anyway.
    private func apply(_ position: Int, to output: Output, unmute: Bool,
                       _ dev: OpaquePointer, _ ch: Channel) throws -> State {
        let pos = min(max(position, 0), Scarlett.positions)
        let vol = volume(at: pos, ch)
        try write(dev, ch.volumes, vol)
        var muted = try read(dev, ch.mutes[0]) != 0
        let wantMuted = (output == .main && pos == 0) || (muted && !unmute)
        if wantMuted != muted {
            try write(dev, ch.mutes, wantMuted ? 1 : 0)
            muted = wantMuted
        }
        return State(output: output, volume: vol, muted: muted, position: pos, model: connected?.name)
    }

    private func position(of volume: Int, _ ch: Channel) -> Int {
        min(max(volume - (ch.maxVolume - Scarlett.positions), 0), Scarlett.positions)
    }

    private func volume(at position: Int, _ ch: Channel) -> Int {
        position == 0 ? ch.minVolume : ch.maxVolume - Scarlett.positions + position
    }

    // MARK: - Internals

    private func run<T>(_ completion: @escaping (Result<T, Error>) -> Void,
                        _ body: @escaping (OpaquePointer, Map) throws -> T) {
        let queued = Trace.nowMs()
        queue.async {
            let started = Trace.nowMs()
            let result: Result<T, Error>
            do {
                let (dev, map) = try self.openIfNeeded()
                self.settle()  // before reading too, as a change may build on what it reads
                do {
                    result = .success(try body(dev, map))
                } catch {
                    // The device may have been unplugged or reset: reopen and retry once.
                    self.closeNow()
                    let (dev2, map2) = try self.openIfNeeded()
                    result = .success(try body(dev2, map2))
                }
            } catch {
                self.closeNow()
                result = .failure(error)
            }
            self.scheduleClose()
            Trace.log(String(format: "usb op waited=%.1fms ran=%.1fms %@", started - queued, Trace.nowMs() - started,
                             "\(result)"))
            DispatchQueue.main.async { completion(result) }
        }
    }

    private func openIfNeeded() throws -> (OpaquePointer, Map) {
        if let dev, let map { return (dev, map) }
        let t0 = Trace.nowMs()
        defer { Trace.log(String(format: "usb open took %.1fms", Trace.nowMs() - t0)) }
        var lastError = "Scarlett 4th Gen (\(Scarlett.models.map(\.name).joined(separator: "/"))) not found"
        for model in Scarlett.models {
            if let d = fcp_open(model.pid) {
                dev = d
                if map == nil || connected?.pid != model.pid { map = try loadMap(d) }  // a different model may be plugged in
                connected = model
                return (d, map!)
            }
            let msg = String(cString: fcp_last_error())
            if !msg.contains("not found") { lastError = msg }
        }
        throw FCPError(lastError)
    }

    /// Looks up the volume, mute and Dim settings in the map the device publishes about itself,
    /// so the addresses stay correct across firmware updates.
    private func loadMap(_ d: OpaquePointer) throws -> Map {
        guard let cstr = fcp_devmap_json(d) else { throw FCPError(String(cString: fcp_last_error())) }
        defer { free(cstr) }
        let data = Data(bytes: cstr, count: strlen(cstr))
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let structs = root["structs"] as? [String: Any],
              let app = structs["APP_SPACE"] as? [String: Any],
              let members = app["members"] as? [String: Any],
              let vol = members["masterVolume"] as? [String: Any],
              let mute = members["muteSwitch"] as? [String: Any]
        else { throw FCPError("Device map has no masterVolume/muteSwitch") }

        /// A setting, or one element of an array setting.
        func member(_ m: [String: Any], at index: Int? = nil) throws -> Member {
            guard let off = m["offset"] as? Int, let size = m["size"] as? Int else {
                throw FCPError("Malformed device map entry")
            }
            var offset = off, length = size
            if let index {
                guard let count = (m["array-shape"] as? [Int])?.first, count > 0, 0..<count ~= index else {
                    throw FCPError("Malformed device map entry")
                }
                length = size / count
                offset += index * length
            }
            return Member(offset: UInt32(offset), size: UInt32(length), notify: UInt32(m["notify-device"] as? Int ?? 0))
        }
        func channel(volume: [String: Any], mute: [String: Any], at indexes: [Int?]) throws -> Channel {
            let range = volume["range"] as? [String: Any]
            return Channel(volumes: try indexes.map { try member(volume, at: $0) },
                           mutes: try indexes.map { try member(mute, at: $0) },
                           minVolume: range?["min"] as? Int ?? -127, maxVolume: range?["max"] as? Int ?? 0)
        }

        var channels: [Output: Channel] = [.main: try channel(volume: vol, mute: mute, at: [nil])]
        // The map also says which elements of the per-output settings are the headphones.
        if let enums = root["enums"] as? [String: Any],
           let indexes = (enums["eDEV_VOLUME_OFFSETS"] as? [String: Any])?["enumerators"] as? [String: Int],
           let outputVol = members["outputVol"] as? [String: Any],
           let outputMute = members["outputMute"] as? [String: Any] {
            for output in Output.allCases where output != .main {
                guard let left = indexes["VOLUME_HEADPHONE_\(output.rawValue)L"],
                      let right = indexes["VOLUME_HEADPHONE_\(output.rawValue)R"] else { continue }
                channels[output] = try channel(volume: outputVol, mute: outputMute, at: [left, right])
            }
        }
        return Map(channels: channels, dim: try (members["dimSwitch"] as? [String: Any]).map { try member($0) })
    }

    private func read(_ d: OpaquePointer, _ m: Member) throws -> Int {
        var v: Int32 = 0
        guard fcp_data_read(d, m.offset, m.size, 1, &v) == 0 else { throw FCPError(String(cString: fcp_last_error())) }
        return Int(v)
    }

    /// Writes the same value to each setting, then tells the interface to apply them.
    private func write(_ d: OpaquePointer, _ settings: [Member], _ value: Int) throws {
        settle()
        defer { lastChange = ProcessInfo.processInfo.systemUptime }
        for m in settings where fcp_data_write(d, m.offset, m.size, Int32(value)) != 0 {
            throw FCPError(String(cString: fcp_last_error()))
        }
        for event in Set(settings.map(\.notify)) where event != 0 && fcp_data_notify(d, event) != 0 {
            throw FCPError(String(cString: fcp_last_error()))
        }
    }

    /// Waits until the interface is ready for another change.
    private func settle() {
        let wait = lastChange + Scarlett.changeInterval - ProcessInfo.processInfo.systemUptime
        if wait > 0 { Thread.sleep(forTimeInterval: wait) }
    }

    private func scheduleClose() {
        idleClose?.cancel()
        let item = DispatchWorkItem { [weak self] in self?.closeNow() }
        idleClose = item
        queue.asyncAfter(deadline: .now() + 3, execute: item)
    }

    private func closeNow() {
        if let dev { fcp_close(dev) }
        dev = nil
    }
}

struct FCPError: LocalizedError {
    let message: String
    init(_ m: String) { message = m }
    var errorDescription: String? { message }
}
