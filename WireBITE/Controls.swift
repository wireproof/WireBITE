import Foundation
import CoreBluetooth
import WatchConnectivity
import UIKit

extension LunchboxFinder: WCSessionDelegate {
    func session(_ session:WCSession,activationDidCompleteWith activationState:WCSessionActivationState,error:Error?) {}
    func sessionDidBecomeInactive(_ session:WCSession) {}
    func sessionDidDeactivate(_ session:WCSession) { session.activate() }
    func session(_ session:WCSession, didReceiveMessage message:[String:Any],replyHandler:@escaping ([String:Any])->Void) {
        DispatchQueue.main.async {
            let key = message["action"] as? String ?? ""
            let active = UIApplication.shared.applicationState == .active
            if key == "status", active, self.live, self.canRefresh, self.pending == nil,
               Date().timeIntervalSince(self.snapshotTime) > 20, !self.blocked { self.refresh() }
            if key != "status", active {
                self.perform(key,expected:message["token"] as? String ?? "")
            }
            let ready = self.live && active
            replyHandler(["state":ready ? (self.selected ?? "Connected") : "Open and connect on iPhone",
                          "token":ready ? self.controlToken : "",
                          "details":ready ? self.summary : "",
                          "result":ready ? (self.blocked ? "Warning · "+self.outcome : self.outcome) : "",
                          "time":self.box.last?.timeIntervalSince1970 ?? Date().timeIntervalSince1970])
        }
    }
    var summary:String {
        let battery = box.percent.map { "\($0)%" } ?? "—"
        let temp = box.reported.map { String(format:"%.0f°F",Double($0)*1.8+32) } ?? "—"
        let target = box.panel.map { String(format:"%.0f°F",Double($0)*1.8+32) } ?? "—"
        return "\(battery) · Sensor \(temp) · Power \(box.powered == true ? "on" : "off") · Panel \(target) · Delay \(box.delay ?? "—")"
    }
    var controlToken:String {
        guard live, verified, let id = link?.identifier, known.contains(id), inquiry != nil else { return "" }
        return [sessionID.uuidString,String(box.panel ?? -1),box.delay ?? "-",String(describing:box.powered),String(describing:box.startFlag),String(describing:box.fast)].joined(separator:"/")
    }
    func flash(_ event:SignalEvent) {
        guard event != .quiet else { return }
        if event == .receive && flashing == .failure { return }
        if event == .failure { blocked = true }
        if flashing == event { return }
        flashing = event
        let id = UUID(); flashID = id
        Task { @MainActor in
            for phase in 0..<6 {
                guard self.flashID == id else { return }
                self.lit = phase.isMultiple(of:2)
                try? await Task.sleep(nanoseconds:166_666_667)
            }
            guard self.flashID == id else { return }
            self.flashing = nil; self.lit = false
        }
    }
    func fail(_ reason:String) {
        pending = nil; outcome = reason; flash(.failure)
    }
    func perform(_ key:String,expected:String) {
        guard !expected.isEmpty, expected == controlToken, UIApplication.shared.applicationState == .active,
              let p = link, p.state == .connected, let q = inquiry else {
            outcome = "Status changed · reconnect or review again"; return
        }
        let stopping = key == "off" || key == "stop" || (key == "power" && box.powered == true)
        guard stopping || (!statusQuiet && !blocked && pending == nil && !verifyingUnit && !checkUnit && Date().timeIntervalSince(snapshotTime) < 30) else {
            outcome = blocked ? "Check lunchbox and reconnect" : "Refresh status and confirm again"
            if !blocked && canRefresh && pending == nil { refresh() }
            return
        }
        var command = box.action(key)
        if box.idle, key.hasPrefix("temp/"), let c = Int(key.dropFirst(5)) { command = .temperatureC(c) }
        if box.idle, key.hasPrefix("time/"), let m = Int(key.dropFirst(5)) { command = .delayMinutes(m) }
        guard let action = command, let bytes = action.frames?.first else {
            outcome = "Check power, target and delay before starting"; return
        }
        let id = UUID()
        pending = action; operation = id; checking = false
        requested = nil; verifyingUnit = false; checkUnit = false; canRefresh = false
        inquiryStatus = ""; outcome = ""
        p.writeValue(bytes,for:q,type:.withResponse)
        DispatchQueue.main.asyncAfter(deadline:.now()+1.2) { [weak self] in
            guard let self, self.operation == id, self.link === p, self.pending != nil, p.state == .connected else { return }
            self.checking = true
            p.writeValue(Data("HS+INQ".utf8),for:q,type:.withResponse)
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+6) { [weak self] in
            guard let self, self.operation == id, self.link === p else { return }
            self.canRefresh = self.live
            if self.pending != nil { self.fail("Unconfirmed · check lunchbox controls") }
        }
    }
    func snapshot(_ data:Data) {
        guard let id = sessionDeviceID, let peer = link?.identifier, LunchboxIdentity.matches(data,id:id) else {
            verified = false; if inquiry != nil { fail("Unexpected device response") }; return
        }
        if !approved(peer) { UserDefaults.standard.set(id,forKey:"approved."+peer.uuidString) }
        statusQuiet = false; verified = true; snapshotTime = Date()
        if let action = pending, checking {
            pending = nil; canRefresh = true
            if box.matches(action) { outcome = "Confirmed by lunchbox" }
            else { fail("Change unconfirmed · check lunchbox") }
        }
    }
}
