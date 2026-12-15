//
//  QuickTimeBridge.swift
//  LyricBar
//
//  A minimal Apple Events bridge to QuickTime Player: front document's
//  current time and duration, polled for the external-subtitle mode.
//  Same shape as MusicBridge — serial off-main execution, cached scripts,
//  no private APIs. Requires the user's Automation permission for
//  QuickTime Player (macOS asks on the first poll).
//

import AppKit

struct QuickTimeSnapshot: Equatable {
    var hasDocument: Bool
    var position: Double
    var duration: Double
}

final class QuickTimeBridge {

    static let bundleID = "com.apple.QuickTimePlayerX"

    /// All Apple Events run off the main thread, serially.
    private let queue = DispatchQueue(label: "app.lyricbar.qtbridge", qos: .userInitiated)
    private var compiledScript: NSAppleScript?

    var isRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundleID).isEmpty
    }

    /// Position/duration of the front document as a list (locale-proof —
    /// no decimal-separator string round-trips).
    private static let snapshotSource = """
    tell application "QuickTime Player"
        if (count of documents) is 0 then return {"none", 0.0, 0.0}
        tell front document
            try
                return {"qt", current time as real, duration as real}
            on error
                return {"none", 0.0, 0.0}
            end try
        end tell
    end tell
    """

    /// Nil when QuickTime isn't running or the script fails (e.g. permission
    /// denied) — the controller keeps its last known position.
    func snapshot(_ completion: @escaping (QuickTimeSnapshot?) -> Void) {
        guard isRunning else {
            completion(nil)
            return
        }
        queue.async { [weak self] in
            guard let self else { return }
            let reply: NSAppleEventDescriptor?
            do {
                reply = try self.execute(cached: "qt-snapshot", source: Self.snapshotSource)
            } catch {
                DispatchQueue.main.async { completion(nil) }
                return
            }
            let snapshot = QuickTimeBridge.parse(reply)
            DispatchQueue.main.async { completion(snapshot) }
        }
    }

    private static func parse(_ d: NSAppleEventDescriptor?) -> QuickTimeSnapshot? {
        guard let d, d.numberOfItems >= 3, d.atIndex(1)?.stringValue == "qt" else { return nil }
        let position = d.atIndex(2)?.doubleValue ?? 0
        let duration = d.atIndex(3)?.doubleValue ?? 0
        return QuickTimeSnapshot(hasDocument: true, position: max(0, position), duration: max(0, duration))
    }

    private func execute(cached key: String, source: String) throws -> NSAppleEventDescriptor {
        let script: NSAppleScript
        if let existing = compiledScript {
            script = existing
        } else {
            guard let fresh = NSAppleScript(source: source) else {
                throw BridgeError.scriptFailure("could not create script \(key)")
            }
            var compileError: NSDictionary?
            fresh.compileAndReturnError(&compileError)
            if let compileError {
                throw BridgeError.scriptFailure("compile \(key): \(compileError)")
            }
            compiledScript = fresh
            script = fresh
        }

        var errorInfo: NSDictionary?
        let reply = script.executeAndReturnError(&errorInfo)
        if let errorInfo {
            throw BridgeError.scriptFailure("\(errorInfo)")
        }
        return reply
    }
}
