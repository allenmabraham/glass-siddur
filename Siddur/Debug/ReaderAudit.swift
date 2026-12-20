#if DEBUG
import SwiftUI

/// Development aid (Debug builds only): when launched with SIDDUR_AUDIT_DIR set, opens a
/// long service, jumps back and forth between prayers and zooms, and writes where the
/// page actually landed to `<dir>/audit.log`, ending with `AUDIT-DONE`.
extension SnapshotDriver {
    static var auditDirectory: String? { ProcessInfo.processInfo.environment["SIDDUR_AUDIT_DIR"] }

    func runAudit(controls: RootView.Controls) async {
        guard let directory = Self.auditDirectory else { return }
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        let path = directory + "/audit.log"
        FileManager.default.createFile(atPath: path, contents: nil)
        var lines: [String] = []
        func log(_ line: String) {
            print("AUDIT \(line)")
            lines.append(line)
            try? lines.joined(separator: "\n").write(toFile: path, atomically: true, encoding: .utf8)
        }

        let settings = ReadingSettings.shared
        let env = ProcessInfo.processInfo.environment
        settings.nusach = .ashkenaz
        settings.fontScale = Double(env["SIDDUR_AUDIT_SCALE"] ?? "") ?? 1.0
        if let mode = env["SIDDUR_AUDIT_LANGUAGE"].flatMap(LanguageMode.init(rawValue:)) {
            settings.setLanguageMode(mode, open: DeviceContext.shared.isOpen)
        }
        let root = SiddurLibrary.root(for: .ashkenaz)
        let service = root.descendant(titled: (env["SIDDUR_AUDIT_PATH"] ?? "Weekday/Shacharit").split(separator: "/").map(String.init))!
        let leaves = service.leaves
        try? await Task.sleep(for: .seconds(1.5))
        controls.tab.wrappedValue = .today
        controls.todayPath.wrappedValue = [.reader(.ashkenaz, service.id)]
        try? await Task.sleep(for: .seconds(5))

        func title(_ id: String?) -> String {
            guard let id, let i = leaves.firstIndex(where: { $0.id == id }) else { return "nil" }
            return "\(i):\(leaves[i].title)"
        }
        func where_() -> (ReadingAnchor?, ReaderLayout?) {
            (reader?.currentAnchor(), reader)
        }

        // Forward and backward, near and far, then every prayer in a shuffled order.
        let count = leaves.count
        var indices = [3, 10, count - 1, 0, count / 2, 8, count - 10, 20, 5, count / 3, 2, count * 3 / 4, 1]
        var generator = SeededGenerator(seed: 27)
        indices += Array(0..<count).shuffled(using: &generator).prefix(Int(env["SIDDUR_AUDIT_JUMPS"] ?? "") ?? 40)
        var misses = 0
        for (n, index) in indices.enumerated() where index >= 0 && index < count {
            let target = leaves[index].id
            jumpTarget = nil
            try? await Task.sleep(for: .milliseconds(50))
            jumpTarget = target
            try? await Task.sleep(for: .milliseconds(1200))
            let (anchor, layout) = where_()
            let offset = layout?.offset(of: target)
            let ok = anchor?.id == target && (offset.map { abs($0) < 2 } ?? false)
            // The last prayers cannot reach the top of the screen: the page ends first.
            let atEnd = !ok && index >= count - 4 && (offset.map { $0 > 0 } ?? false)
            if !ok && !atEnd { misses += 1 }
            log("jump \(n) \(ok ? "OK  " : atEnd ? "END " : "MISS") target=\(title(target)) landed=\(title(anchor?.id)) frac=\(String(format: "%.3f", anchor?.fraction ?? -1)) targetOffset=\(offset.map { String(format: "%.1f", $0) } ?? "unrealized")")
        }
        log("JUMPS misses=\(misses) of \(indices.count)")

        // Pinch: the same stream of scale changes a MagnifyGesture produces.
        func pinch(from start: Double, to end: Double, label: String) async {
            let (before, _) = where_()
            let steps = 24
            for step in 0...steps {
                settings.setFontScale(start + (end - start) * Double(step) / Double(steps))
                try? await Task.sleep(for: .milliseconds(30))
            }
            try? await Task.sleep(for: .milliseconds(1000))
            let (after, _) = where_()
            let ok = before?.id == after?.id && abs((before?.fraction ?? 0) - (after?.fraction ?? 0)) < 0.08
            log("zoom \(label) \(ok ? "OK  " : "MISS") before=\(title(before?.id))@\(String(format: "%.3f", before?.fraction ?? -1)) after=\(title(after?.id))@\(String(format: "%.3f", after?.fraction ?? -1))")
        }
        for name in ["Tallit", "Korbanot", "Pesukei Dezimra", "Amidah"] {
            guard let leaf = leaves.first(where: { $0.title.localizedCaseInsensitiveContains(name) }) else { continue }
            settings.setFontScale(1.0)
            jumpTarget = nil
            try? await Task.sleep(for: .milliseconds(50))
            jumpTarget = leaf.id
            try? await Task.sleep(for: .milliseconds(1200))
            midScroll?(leaf.id, 0.5)
            try? await Task.sleep(for: .milliseconds(600))
            await pinch(from: 1.0, to: 0.6, label: "out@\(leaf.title)")
            await pinch(from: 0.6, to: 1.0, label: "back@\(leaf.title)")
            await pinch(from: 1.0, to: 2.2, label: "in@\(leaf.title)")
            await pinch(from: 2.2, to: 1.0, label: "back@\(leaf.title)")
        }
        settings.setFontScale(1.0)
        log("AUDIT-DONE")
    }
}

/// Deterministic shuffles, so two audit runs jump in the same order.
struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return state
    }
}
#endif
