import Foundation

let root = URL(fileURLWithPath:"../Research/Syncker-1.4.2-45",isDirectory:true)
var total = 0
for (suffix,count) in [("200542Z",17),("201157Z-power",85),("201531Z-buttons",110)] {
    let text = try String(contentsOf:root.appendingPathComponent("2026-12-27-"+suffix+".md"),encoding:.utf8)
    var box = BoxStatus()
    var ownerBox = BoxStatus(ntcDiagnosticOnly: true)
    var packets = 0
    for row in text.components(separatedBy:"\n") {
        let parts = row.components(separatedBy:" | ")
        let raw = parts.count == 3 ? parts[1] : row.components(separatedBy:"Received 2AF0 ").dropFirst().first?.components(separatedBy:" ").first ?? ""
        guard raw.count >= 4, raw.count % 2 == 0, raw.allSatisfy({$0.isHexDigit}) else { continue }
        var bytes = Data()
        var data = raw[...]
        while !data.isEmpty { bytes.append(UInt8(data.prefix(2),radix:16)!);data = data.dropFirst(2) }
        box.receive(bytes)
        ownerBox.receive(bytes)
        packets += 1
    }
    print(suffix,packets,box.percent as Any,box.reported as Any)
    precondition(packets == count && box.fault && box.delay == "00:00")
    if count == 17 { precondition(box.percent == 62 && box.panel == 31 && box.reported == 19) }
    if count == 85 { precondition(box.percent == 65 && box.volts == 1135) }
    if count == 110 { precondition(box.reported == 31 && box.powered == true) }
    precondition(!ownerBox.fault && ownerBox.ntcReports == box.ntcReports && ownerBox.ntcReports > 0)
    precondition(ownerBox.percent == box.percent && ownerBox.reported == box.reported && ownerBox.panel == box.panel)
    precondition(ownerBox.recent.filter { $0 == "NTCERR" }.count <= 1)
    total += packets
}
var b = BoxStatus()
b.receive(Data("HS+BAT=0563\0NTCERR\0HS+BAT=1010\r\nHS+TIME=2361".utf8))
precondition(b.percent == 56 && b.fault && b.delay == nil)
b.receive(Data("HS+BAT=0553".utf8))
precondition(b.percent == 55 && b.fault)
print(total,"packets replayed")
var snapshot = Data("HS31000063000003402".utf8)
snapshot.append(contentsOf:[255,0,1,4,3,5,0])
b.receive(snapshot)
precondition(b.panel == 34 && b.delay == "00:00" && b.powered == true && b.startFlag == false && b.fast == false && b.fault)
b.receive(snapshot.dropLast())
precondition(b.recent[0] == "HS3 · status snapshot" && b.recent[1] != b.recent[0])
print("HS3 binary and truncated response checks passed")
var sdf = BoxStatus(ntcDiagnosticOnly: true)
sdf.receive(Data("NTCERR\0".utf8))
precondition(!sdf.fault && sdf.last == nil && sdf.startFlag == nil)
sdf.receive(Data("HS+START=1\0".utf8))
let stamp = sdf.last
sdf.receive(Data("NTCERR\0NTCERR\0".utf8))
precondition(stamp != nil && stamp == sdf.last && sdf.startFlag == true && sdf.ntcReports == 3)
print("SDFH04 diagnostic isolation passed")
var events = BoxStatus()
events.receive(Data("HS+FAST=1\0HeatStart\0".utf8))
precondition(events.startFlag == nil && events.fast == true && events.lastHeatStart != nil)
events.receive(Data("HS+START=1\0HS+PWR=0\0HS+PWR=1".utf8))
precondition(events.startFlag == nil && events.fast == nil)
func expectFrames(_ action: SDFH04Action, _ lines: [String]?) {
    precondition(action.frames == lines?.map { Data($0.utf8) })
}
expectFrames(.start, ["HS+START=1"])
expectFrames(.stop, ["HS+START=0","HS+INQ"])
expectFrames(.inquire, ["HS+INQ"])
expectFrames(.temperatureC(49), nil)
expectFrames(.temperatureC(121), nil)
expectFrames(.delayMinutes(-1), nil)
expectFrames(.delayMinutes(2881), nil)
for c in 50...120 { expectFrames(.temperatureC(c), ["HS+TEMP=" + String(1000+c).suffix(3)]) }
for m in 0...2880 {
    let digits = String(10000 + (m/60)*100 + m%60).suffix(4)
    expectFrames(.delayMinutes(m), ["HS+TIME=" + digits])
}
for n in 0...1 {
    expectFrames(.fahrenheit(n == 1), ["HS+UNIT=\(n)"])
    expectFrames(.fast(n == 1), n == 1 ? ["HS+FAST=1"] : ["HS+FAST=0","HS+INQ"])
    expectFrames(.power(n == 1), ["HS+PWR=\(n)"])
}
print("Event separation and 2965 offline framing checks passed")
var observedUnits = [Bool]()
let unitLog = try String(contentsOf:root.appendingPathComponent("20261227-205328Z-units.log"),encoding:.utf8)
for line in unitLog.components(separatedBy:"\n") where line.contains("Received 2AF0 485333") {
    var data = Data()
    var raw = line.split(separator:" ")[3]
    while !raw.isEmpty { data.append(UInt8(raw.prefix(2),radix:16)!); raw = raw.dropFirst(2) }
    var current = BoxStatus()
    current.receive(data)
    precondition(current.startFlag == false && current.fast == false && current.delay == "00:00")
    observedUnits.append(current.panelFahrenheit!)
}
precondition(observedUnits == [false,true,false])
print("Hardware unit snapshots passed")

var idleFrame = Data("HS31000069000003402".utf8)
idleFrame.append(contentsOf:[214,3,191,79,188,75,0])
func eligible(_ bytes: Data, known: Bool = true) -> Bool {
    var sample = BoxStatus(ntcDiagnosticOnly: known)
    sample.receive(bytes)
    return sample.canPreferFahrenheit(bytes)
}
precondition(eligible(idleFrame) && !eligible(idleFrame,known:false))
for index in [3,4,5,6,13,19,25] {
    var changed = idleFrame
    changed[index] ^= 1
    precondition(!eligible(changed))
}
print("Hardware preference guards passed")
for (line,event) in [("OK",SignalEvent.receive),("NTCERR",.quiet),("NTCERR\0ERROR",.failure),("HS+ERR=1",.failure),("HS+BAT=0603",.receive),("FAULT",.failure),("E03",.failure),("HS3",.failure)] {
    precondition(SignalEvent.classify(Data(line.utf8),matched:true) == event)
}
precondition(SignalEvent.classify(Data("NTCERR".utf8),matched:false) == .failure)
var controls = BoxStatus(ntcDiagnosticOnly:true)
controls.receive(idleFrame)
precondition(controls.action("start") == nil && controls.action("max") != nil)
controls.receive(Data("HS+TEMP=085\0HS+TIME=0006".utf8))
precondition(controls.action("start") != nil && controls.action("max") == nil && controls.matches(.delayMinutes(6)))
controls.receive(Data("HS+FAST=1".utf8))
precondition(controls.action("start") == nil && controls.action("stop")?.frames == SDFH04Action.fast(false).frames)
print("Signal classification and control gates passed")

var remoteState = BoxStatus()
remoteState.receive(Data("HS+TIME=0006".utf8))
precondition(remoteState.delayMinutes == 6 && !remoteState.running)
remoteState.receive(Data("HS+START=1".utf8))
precondition(remoteState.running)
remoteState.receive(Data("HS+START=0\0HS+FAST=1".utf8))
precondition(remoteState.running)
remoteState.receive(Data("HS+FAST=0\0HS+TIME=4800".utf8))
precondition(!remoteState.running && remoteState.delayMinutes == 2880)
print("Inline delay and Start/Stop states passed")
remoteState.receive(Data("HeatStart\0".utf8))
precondition(remoteState.running && !remoteState.idle)
remoteState.receive(Data("HS+START=0".utf8))
precondition(!remoteState.running)
let clock = Date(timeIntervalSince1970:100000)
var estimate = BatteryTrend()
for (i,v) in [65,64,63,62,61,60,59,58,57,56].enumerated() {
    estimate.sample(v,mode:0,at:clock.addingTimeInterval(Double(i)))
}
precondition(estimate.minutes(at:clock.addingTimeInterval(10)) == nil)
estimate.voltage(1100,at:clock.addingTimeInterval(20))
estimate.voltage(1135,at:clock.addingTimeInterval(55))
estimate.sample(57,mode:0,at:clock.addingTimeInterval(60))
precondition(estimate.charging(at:clock.addingTimeInterval(61)))
precondition(!estimate.charging(at:clock.addingTimeInterval(700)))
for (i,v) in [56,55,54].enumerated() {
    estimate.sample(v,mode:0,at:clock.addingTimeInterval(Double(120+i*60)))
}
precondition(!estimate.charging(at:clock.addingTimeInterval(240)))
precondition(estimate.minutes(at:clock.addingTimeInterval(240)) == 54)
precondition(estimate.minutes(at:clock.addingTimeInterval(1200)) == nil)
estimate.modeChanged(2)
precondition(estimate.minutes(at:clock.addingTimeInterval(240)) == nil)
var powerReplay = BoxStatus()
let powerLog = try String(contentsOf:root.appendingPathComponent("2026-12-27-201157Z-power.md"),encoding:.utf8)
let iso = ISO8601DateFormatter()
var didCharge = false
for row in powerLog.components(separatedBy:"\n") where row.contains("Received 2AF0") {
    let fields = row.split(separator:" ")
    let time = iso.date(from:String(fields[0]))!
    var raw = fields[3], packet = Data()
    while !raw.isEmpty {packet.append(UInt8(raw.prefix(2),radix:16)!);raw = raw.dropFirst(2)}
    powerReplay.receive(packet,at:time)
    precondition(powerReplay.trend.minutes(at:time) == nil)
    if powerReplay.trend.charging(at:time) {
        precondition(time >= iso.date(from:"2026-12-27T20:14:15Z")!)
        didCharge = true
    }
}
precondition(didCharge)
print("Power transition replay, estimate, expiry and mode reset passed")
var heater = BoxStatus()
precondition(heater.heaterLabel == "—")
heater.receive(idleFrame)
heater.receive(Data("HS+TEMP=085\0HS+TIME=0006".utf8))
precondition(heater.heaterLabel == "Off" && !heater.normalHeat && !heater.timerArmed)
heater.receive(Data("HS+START=1".utf8))
precondition(heater.timerArmed && !heater.normalHeat && heater.heaterLabel == "Timer")
heater.receive(Data("HS+TIME=0000\0HeatStart".utf8))
precondition(!heater.timerArmed && heater.normalHeat && heater.heaterLabel == "On")
heater.receive(Data("HS+FAST=1".utf8))
precondition(!heater.normalHeat && heater.heaterLabel == "On")
for state in [0,1] {
    heater.receive(Data("HS+PWR=\(state)".utf8))
    precondition(heater.action("off")?.frames == [Data("HS+PWR=0".utf8)])
}
print("Heat, armed delay and off-only command tests passed")
