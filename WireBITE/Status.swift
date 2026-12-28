import Foundation

struct BoxStatus {
    var percent: Int?
    var trend = BatteryTrend()
    var loadMode:Int { powered == false ? -1 : fast == true ? 2 : running ? 1 : 0 }
    var reported: Int?
    var panel: Int?
    var panelFahrenheit: Bool?
    var delay: String?
    var volts: Int?
    // Display preference for the matched SDFH04 only. Never a heating authorization.
    let ntcDiagnosticOnly: Bool
    init(ntcDiagnosticOnly: Bool = false) { self.ntcDiagnosticOnly = ntcDiagnosticOnly }
    private(set) var ntcReports = 0
    var fault: Bool { ntcReports > 0 && !ntcDiagnosticOnly }
    private(set) var lastHeatStart: Date?
    private(set) var heatEventActive = false
    var startFlag: Bool?
    var fast: Bool?
    var powered: Bool?
    var recent = [String]()
    var last: Date?
    mutating func receive(_ data: Data, at now:Date = Date()) {
        defer { trend.modeChanged(loadMode) }
        // HS3 has a binary identifier after the ASCII fields. Never log that identifier.
        let prefix = Array(data.prefix(19))
        if prefix.starts(with: "HS3".utf8) {
            guard data.count == 26, data.last == 0, prefix.dropFirst(3).allSatisfy({ (48...57).contains($0) }),
                  prefix[3...5].allSatisfy({ $0 == 48 || $0 == 49 }) else { return }
            func number(_ range: Range<Int>) -> Int {
                prefix[range].reduce(0) { $0 * 10 + Int($1 - 48) }
            }
            let hour = number(10..<12), minute = number(12..<14)
            guard hour <= 48, minute < 60, hour < 48 || minute == 0 else { return }
            panelFahrenheit = prefix[6] <= 49 ? prefix[6] == 49 : nil
            powered = prefix[3] == 49
            startFlag = prefix[4] == 49
            fast = prefix[5] == 49
            heatEventActive = false
            delay = String(format:"%02d:%02d",hour,minute)
            panel = number(14..<17)
            // Battery percentage comes from BAT, verified against the display.
            last = Date()
            recent.insert("HS3 · status snapshot",at:0)
            recent = Array(recent.prefix(40))
            return
        }
        guard !data.isEmpty, data.count <= 512, let raw = String(data:data,encoding:.ascii) else { return }
        for fragment in raw.split(whereSeparator: { $0 == "\0" || $0.isNewline }) {
            let line = String(fragment)
            if line == "NTCERR" {
                ntcReports += 1
                if ntcDiagnosticOnly && ntcReports > 1 { continue }
            }
            recent.insert(line, at:0)
            if recent.count > 40 { recent.removeLast() }
            if line == "NTCERR" { continue }
            if line == "HeatStart" { heatEventActive = true; lastHeatStart = Date(); last = lastHeatStart; continue }
            let parts = line.split(separator:"=",omittingEmptySubsequences:false)
            guard parts.count == 2, parts[1].utf8.allSatisfy({ (48...57).contains($0) }),
                  let v = Int(parts[1]) else { continue }
            let n = parts[1].count
            switch parts[0] {
            case "HS+UNIT" where n == 1 && v <= 1: panelFahrenheit = v == 1
            case "HS+BAT" where n == 4 && v/10 <= 100: percent = v/10; trend.sample(v/10, mode:loadMode, at:now)
            case "HS+RTEMP" where n == 3: reported = v
            case "HS+TEMP" where n == 3: panel = v
            case "HS+VOLT" where n == 4: volts = v; trend.voltage(v, at:now)
            case "HS+TIME" where n == 4 && v <= 4800 && v%100 < 60:
                delay = String(format:"%02d:%02d",v/100,v%100)
            case "HS+FAST" where n == 1 && v <= 1: fast = v == 1
            case "HS+START" where n == 1 && v <= 1: startFlag = v == 1; if v == 0 { heatEventActive = false }
            case "HS+PWR" where n == 1 && v <= 1: powered = v == 1; if v == 0 { startFlag = nil; fast = nil; heatEventActive = false }
            default: continue
            }
            last = Date()
        }
    }
}

// Offline transaction model for Syncker 1.4.2. No BLE transport or automatic retries.
enum SDFH04Action {
    case inquire, temperatureC(Int), delayMinutes(Int), fahrenheit(Bool)
    case start, stop, fast(Bool), power(Bool)

    var frames: [Data]? {
        let lines: [String]
        switch self {
        case .inquire: lines = ["HS+INQ"]
        case .temperatureC(let c):
            guard (50...120).contains(c) else { return nil }
            lines = [String(format: "HS+TEMP=%03d", c)]
        case .delayMinutes(let m):
            guard (0...2880).contains(m) else { return nil }
            lines = [String(format: "HS+TIME=%02d%02d", m / 60, m % 60)]
        case .fahrenheit(let f): lines = [f ? "HS+UNIT=1" : "HS+UNIT=0"]
        case .start: lines = ["HS+START=1"]
        case .stop: lines = ["HS+START=0", "HS+INQ"]
        case .fast(let on): lines = on ? ["HS+FAST=1"] : ["HS+FAST=0", "HS+INQ"]
        case .power(let on): lines = [on ? "HS+PWR=1" : "HS+PWR=0"]
        }
        return lines.map { Data($0.utf8) }
    }
}

extension BoxStatus {
    func canPreferFahrenheit(_ snapshot: Data) -> Bool {
        ntcDiagnosticOnly && powered == true && startFlag == false && fast == false &&
        delay == "00:00" && panelFahrenheit == false && snapshot.count == 26 &&
        snapshot.starts(with:"HS31000".utf8) &&
        snapshot.dropFirst(19).elementsEqual([0xD6,0x03,0xBF,0x4F,0xBC,0x4B,0])
    }
}

enum SignalEvent: Equatable {
    case receive, failure, quiet
    static func classify(_ data:Data, matched:Bool) -> Self {
        if data.starts(with:"HS3".utf8) {
            var parsed = BoxStatus()
            parsed.receive(data)
            return parsed.last == nil ? .failure : .receive
        }
        guard let raw = String(data:data,encoding:.ascii), !raw.isEmpty else { return .failure }
        var result = SignalEvent.quiet
        for part in raw.split(whereSeparator:{ $0.isNewline || $0 == "\0" }) {
            let line = part.uppercased().trimmingCharacters(in:.whitespaces)
            if matched && line == "NTCERR" { continue }
            if ["ERR","FAIL","FAULT","NACK","DENIED","INVALID","WARN","OVERHEAT","ALARM","PROTECT"].contains(where:line.contains) || line == "NG" || line == "NAK" || line.range(of:"^E[0-9]+$",options:.regularExpression) != nil { return .failure }
            result = .receive
        }
        return result
    }
}

extension BoxStatus {
    var idle:Bool { !heatEventActive && powered == true && fast == false && startFlag == false }
    var validTarget:Bool { panel.map { (50...120).contains($0) } == true }
    func action(_ key:String) -> SDFH04Action? {
        switch key {
        case "off": return .power(false)
        case "stop": return fast == true ? .fast(false) : .stop
        case "power": return powered.map { .power(!$0) }
        case "max" where idle && delay == "00:00": return .fast(true)
        case "start" where idle && validTarget && delay != nil: return .start
        default: return nil
        }
    }
    func matches(_ action:SDFH04Action) -> Bool {
        switch action {
        case .temperatureC(let c): return panel == c
        case .delayMinutes(let m): return delay == String(format:"%02d:%02d",m/60,m%60)
        case .fahrenheit(let f): return panelFahrenheit == f
        case .power(let on): return powered == on
        case .start: return startFlag == true
        case .fast(true): return fast == true
        case .stop,.fast(false): return startFlag == false && fast == false
        case .inquire: return false
        }
    }
}

extension BoxStatus {
    var running:Bool { heatEventActive || fast == true || startFlag == true }
    var delayMinutes:Int? {
        guard let delay else { return nil }
        let parts = delay.split(separator:":").compactMap { Int($0) }
        guard parts.count == 2 else { return nil }
        return parts[0]*60 + parts[1]
    }
}

// No discrete charging bit has been verified. Use only recent, corroborated rises.
// Estimate from observed discharge in the same mode, ignoring plug transients.
struct BatteryTrend {
    private var mode = -2
    private var previousVoltage:Int?
    private var voltageRise = Date.distantPast
    private var lastRise = Date.distantPast
    private var previous:Int?
    private var lastChange = Date.distantPast
    private var drops:[(Date,Int)] = []
    private var likelyUntil = Date.distantPast

    mutating func modeChanged(_ next:Int) {
        guard mode != next else { return }
        self = BatteryTrend()
        mode = next
    }
    mutating func voltage(_ value:Int, at time:Date) {
        defer { previousVoltage = value }
        guard let old = previousVoltage else { return }
        if abs(value-old) >= 10 {
            drops.removeAll()
            lastRise = .distantPast
            likelyUntil = .distantPast
            voltageRise = value > old ? time : .distantPast
        }
    }
    mutating func sample(_ value:Int, mode:Int, at time:Date) {
        modeChanged(mode)
        guard previous != value else { return }
        defer { previous = value; lastChange = time }
        guard let old = previous else { return }
        let interval = time.timeIntervalSince(lastChange)
        if value > old {
            drops.removeAll()
            if mode == 0 && (time.timeIntervalSince(voltageRise) < 45 || time.timeIntervalSince(lastRise) < 600) {
                likelyUntil = time.addingTimeInterval(600)
            }
            lastRise = time
            return
        }
        likelyUntil = .distantPast
        lastRise = .distantPast
        voltageRise = .distantPast
        if interval < 10 || interval > 900 || old-value != 1 { drops.removeAll() }
        drops.append((time,value))
        if drops.count > 9 { drops.removeFirst() }
    }
    func charging(at time:Date) -> Bool { time < likelyUntil && mode == 0 }
    func minutes(at time:Date) -> Int? {
        guard mode >= 0, drops.count >= 3, let first = drops.first, let last = drops.last,
              time.timeIntervalSince(last.0) < 900 else { return nil }
        let seconds = last.0.timeIntervalSince(first.0)
        guard seconds >= 60, first.1 > last.1 else { return nil }
        let left = seconds * Double(last.1) / Double(first.1-last.1) - max(0,time.timeIntervalSince(last.0))
        guard left > 0 || last.1 == 0 else { return nil }
        return Int(ceil(left/60))
    }
}

extension BoxStatus {
    var timerArmed:Bool {
        powered == true && startFlag == true && fast == false && !heatEventActive && (delayMinutes ?? 0)>0
    }
    var normalHeat:Bool {
        powered == true && fast == false && (heatEventActive || (startFlag == true && delayMinutes == 0))
    }
    var heaterLabel:String {
        if powered == false { return "Off" }
        if normalHeat || (powered == true && fast == true) { return "On" }
        if timerArmed { return "Timer" }
        if idle { return "Off" }
        return "—"
    }
}
