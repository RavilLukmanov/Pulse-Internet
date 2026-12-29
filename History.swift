import Foundation
import SystemConfiguration
import CoreWLAN

func localPath(_ fallback: [String:String]) -> [String:String] {
    if fallback["interface"]?.hasPrefix("en") == true { return fallback }
    guard let store = SCDynamicStoreCreate(nil, "Pulse" as CFString, nil, nil),
          let keys = SCDynamicStoreCopyKeyList(store, "State:/Network/Service/[^/]+/IPv4" as CFString) as? [String] else { return fallback }
    let choices = keys.compactMap { key -> [String:String]? in
        guard let data = SCDynamicStoreCopyValue(store, key as CFString) as? [String:Any],
              let iface = data["InterfaceName"] as? String, iface.hasPrefix("en"),
              let ip = data["Router"] as? String else { return nil }
        return ["gateway":ip, "interface":iface]
    }
    return choices.count == 1 ? choices[0] : fallback
}

func wifiStatus(_ iface: String?) -> Bool? {
    guard let card = CWWiFiClient.shared().interface(), let iface = iface,
          card.interfaceName == iface else { return nil }
    return card.powerOn()
}

struct Event: Identifiable, Codable {
    var id: String { String(end.timeIntervalSince1970) + (value == nil ? "gap" : "sample") }
    let start: Date
    var end: Date
    let value: Reading?
    let recovery: Bool
    var duration: String {
        let n = max(0, Int(end.timeIntervalSince(start)))
        return n == 0 ? "один замер" : (n < 60 ? "\(n) с" : "\(n/60) мин \(n%60) с")
    }
    var symptom: String {
        recovery ? "Связь восстановлена" : value?.state.rawValue ?? "Нет замеров · сон или пауза"
    }
    var line: String {
        let f = ISO8601DateFormatter()
        f.timeZone = .current
        let span = f.string(from: start) + (start == end ? "" : " → " + f.string(from: end))
        return span + " · " + duration + " · " + symptom
    }
}

struct History: Codable {
    var rows = [Event]()
    static var folder: URL {
        if CommandLine.arguments.contains("--isolated") {
            return FileManager.default.temporaryDirectory.appendingPathComponent("Pulse-Test-" + (UUID(uuidString: ProcessInfo.processInfo.environment["PULSE_TEST_ID"] ?? "") ?? UUID()).uuidString)
        }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("local.pulseinternet.beta")
    }
    static let directory = folder
    static func load(_ dir: URL = directory) throws -> Self {
        let url = dir.appendingPathComponent("events.json")
        guard FileManager.default.fileExists(atPath: url.path) else { return Self() }
        return try JSONDecoder().decode(Self.self, from: Data(contentsOf: url))
    }
    func save(_ dir: URL = directory) throws {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try JSONEncoder().encode(self).write(to: dir.appendingPathComponent("events.json"), options: .atomic)
    }
    mutating func add(_ reading: Reading, _ now: Date, gap: Bool) {
        if let previous = rows.first, gap && now > previous.end {
            rows.insert(Event(start: previous.end, end: now, value: nil, recovery: false), at: 0)
        }
        if !gap && rows.first?.value == reading {
            rows[0].end = now
        } else {
            let restored = rows.first?.value.map { $0.web < 2 && reading.web == 2 } ?? false
            rows.insert(Event(start: now, end: now, value: reading, recovery: restored), at: 0)
        }
        rows = Array(rows.prefix(200))
    }
    var evidence: String {
        rows.prefix(8).map { $0.line + ($0.value.map { "\n" + $0.details } ?? "") }.joined(separator: "\n")
    }
}

func historyTests() throws {
    let dir = History.folder
    precondition(CommandLine.arguments.contains("--isolated"))
    var h = try History.load(dir)
    precondition(h.rows.isEmpty)
    let t = Date(timeIntervalSince1970: 1700000000)
    h.add(samples[1], t, gap: false)
    h.add(samples[1], t + 60, gap: false)
    h.add(samples[0], t + 120, gap: false)
    precondition(h.rows.last?.duration == "1 мин 0 с" && h.rows.count == 2 && h.rows[0].recovery)
    try h.save(dir)
    h = try History.load(dir)
    h.add(samples[3], t + 180, gap: false)
    h.add(samples[0], t + 900, gap: true)
    precondition(h.rows[1].value == nil && !h.rows[0].recovery && h.rows[3].recovery)
    let file = dir.appendingPathComponent("report.txt")
    try h.evidence.write(to: file, atomically: true, encoding: .utf8)
    let text = try String(contentsOf: file, encoding: .utf8)
    precondition(text == h.evidence && text.contains("Нет замеров") && text.contains("восстановлена"))
    for i in 1...250 { h.add(samples[i % 2], t + 900 + Double(i), gap: false) }
    precondition(h.rows.count == 200 && h.evidence.components(separatedBy: "DNS").count == 9)
}
