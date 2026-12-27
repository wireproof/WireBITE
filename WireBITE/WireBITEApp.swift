import CoreBluetooth
import Combine
import UIKit
import WatchConnectivity
import Foundation
struct Candidate: Identifiable {
    let id: UUID
    let identity: LunchboxIdentity
    let signal: Int
    let services: String
}

// CoreBluetooth delivers all callbacks on the main queue.
final class LunchboxFinder: NSObject, ObservableObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    @Published var flashing: SignalEvent?
    @Published var lit = false
    @Published var outcome = ""
    @Published var verified = false
    @Published var statusQuiet = false
    var blocked = false
    var flashID = UUID(), operation = UUID(), sessionID = UUID()
    var pending: SDFH04Action?
    var checking = false
    var snapshotTime = Date.distantPast
    override init() {
        super.init()
        if WCSession.isSupported() { WCSession.default.delegate = self; WCSession.default.activate() }
    }
    @Published private(set) var box = BoxStatus()
    @Published private(set) var selected: String?
    @Published private(set) var live = false
    @Published var inquiryStatus = ""
    @Published var canRefresh = false
    var known = Set<UUID>()
    var advertised = [UUID:Data]()
    var sessionDeviceID: Data?
    func approved(_ id:UUID) -> Bool {
        guard let bytes = advertised[id] else { return false }
        return UserDefaults.standard.data(forKey:"approved."+id.uuidString) == bytes
    }
    var inquiry: CBCharacteristic?
    var checkUnit = false
    var verifyingUnit = false
    var requested: Date?
    func refresh() {
        guard live, canRefresh, let p = link, p.state == .connected,
              let q = inquiry, q.service?.uuid == service, q.uuid == CBUUID(string:"2AF1"),
              known.contains(p.identifier), requested == nil else { return }
        let time = Date()
        requested = time
        canRefresh = false
        inquiryStatus = "Requesting status…"
        p.writeValue(Data("HS+INQ".utf8),for:q,type:.withResponse)
        DispatchQueue.main.asyncAfter(deadline:.now()+5) { [weak self] in
            guard let self, self.requested == time else { return }
            if self.inquiryStatus == "Requesting status…" { self.inquiryStatus = "Status unavailable"; self.statusQuiet = true }
            self.checkUnit = false; self.verifyingUnit = false
            self.requested = nil
            self.canRefresh = self.live && self.inquiry != nil
        }
    }
    func peripheral(_ p:CBPeripheral,didWriteValueFor ch:CBCharacteristic,error:Error?) {
        if link === p && ch === inquiry && error != nil { inquiryStatus = "Write failed"; fail("Bluetooth write failed · check lunchbox") }
    }
    var nearby: [UUID:CBPeripheral] = [:]
    var link: CBPeripheral?
    private let service = CBUUID(string:"18F0")
    private let channel = CBUUID(string:"2AF0")

    func connect(_ candidate: Candidate, confirmed: Data? = nil) {
        guard link == nil, let p = nearby[candidate.id], radio?.state == .poweredOn else { return }
        if let confirmed {
            guard confirmed == advertised[candidate.id] else { return }
            known.insert(candidate.id)
        }
        sessionDeviceID = known.contains(candidate.id) ? advertised[candidate.id] : nil
        stop()
        box = BoxStatus(ntcDiagnosticOnly: known.contains(p.identifier))
        blocked = false
        selected = candidate.identity.name
        link = p
        p.delegate = self
        status = "Connecting…"
        radio?.connect(p)
        timer = Timer.scheduledTimer(withTimeInterval: 15, repeats:false) { [weak self] _ in
            self?.disconnect("Connection timed out")
        }
    }
    func disconnect(_ message: String = "Disconnected") {
        timer?.invalidate()
        timer = nil
        let p = link
        link = nil
        requested = nil
        checkUnit = false
        verifyingUnit = false
        canRefresh = false
        inquiry = nil
        inquiryStatus = ""
        p?.delegate = nil
        if let p, radio?.state == .poweredOn { radio?.cancelPeripheralConnection(p) }
        live = false
        statusQuiet = false; verified = false; pending = nil; sessionID = UUID(); operation = UUID()
        flashID = UUID(); flashing = nil; lit = false; outcome = ""; blocked = false
        if message != "Disconnected" { flash(.failure) }
        selected = nil
        status = message
    }
    func centralManager(_ c:CBCentralManager, didConnect p:CBPeripheral) {
        guard link === p else { return }
        status = "Checking lunchbox services…"
        p.discoverServices([service])
    }
    func centralManager(_ c:CBCentralManager, didFailToConnect p:CBPeripheral, error:Error?) {
        if link === p { disconnect("Couldn’t connect. Scan again.") }
    }
    func centralManager(_ c:CBCentralManager, didDisconnectPeripheral p:CBPeripheral, error:Error?) {
        if link === p { disconnect("Connection lost. Scan again.") }
    }
    func peripheral(_ p:CBPeripheral, didDiscoverServices error:Error?) {
        guard link === p else { return }
        guard error == nil, let s = p.services?.first(where: { $0.uuid == service }) else {
            disconnect("No supported lunchbox service"); return
        }
        p.discoverCharacteristics([channel,CBUUID(string:"2AF1")],for:s)
    }
    func peripheral(_ p:CBPeripheral, didDiscoverCharacteristicsFor s:CBService, error:Error?) {
        guard link === p, s.uuid == service else { return }
        guard error == nil, let ch = s.characteristics?.first(where: { $0.uuid == channel && $0.properties.contains(.notify) }) else {
            disconnect("Status notifications unavailable"); return
        }
        if known.contains(p.identifier) {
            inquiry = s.characteristics?.first { $0.uuid == CBUUID(string:"2AF1") && $0.properties.contains(.write) }
        }
        p.setNotifyValue(true,for:ch)
    }
    func peripheral(_ p:CBPeripheral, didUpdateNotificationStateFor ch:CBCharacteristic,error:Error?) {
        guard link === p, ch.uuid == channel else { return }
        guard error == nil, ch.isNotifying else { disconnect("Subscription failed"); return }
        timer?.invalidate()
        UserDefaults.standard.set(p.identifier.uuidString,forKey:"lastLunchbox")
        live = true
        canRefresh = inquiry != nil
        status = "Listening for status"
        if canRefresh {
            checkUnit = UserDefaults.standard.object(forKey:"preferHardwareF") as? Bool ?? true
            refresh()
        }
    }
    func peripheral(_ p:CBPeripheral, didUpdateValueFor ch:CBCharacteristic,error:Error?) {
        guard link === p, ch.service?.uuid == service, ch.uuid == channel else { return }
        guard error == nil, let data = ch.value else { fail("Bluetooth read failed"); return }
        let event = SignalEvent.classify(data,matched:box.ntcDiagnosticOnly)
        if event == .failure { fail("Lunchbox error · check Bluetooth messages") } else { flash(event) }
        let previous = box.last
        if sessionDeviceID != nil, data.starts(with:"HS3".utf8),
           !LunchboxIdentity.matches(data,id:sessionDeviceID) {
            disconnect("Lunchbox identity mismatch"); return
        }
        box.receive(data)
        if data.starts(with:"HS3".utf8), box.last != previous { snapshot(data) }
        guard let token = requested, data.starts(with:"HS3".utf8), box.last != previous else { return }
        if verifyingUnit {
            inquiryStatus = box.panelFahrenheit == true ? "°F confirmed" : "°F unconfirmed"
            verifyingUnit = false
            return
        }
        inquiryStatus = "Status refreshed"
        let enabled = checkUnit
        checkUnit = false
        guard enabled, !blocked, known.contains(p.identifier), box.canPreferFahrenheit(data,id:sessionDeviceID),
              UIApplication.shared.applicationState == .active, let q = inquiry, p.state == .connected else { return }
        verifyingUnit = true
        inquiryStatus = "°F unconfirmed"
        p.writeValue(Data("HS+UNIT=1".utf8),for:q,type:.withResponse)
        DispatchQueue.main.asyncAfter(deadline:.now()+2) { [weak self] in
            guard let self, self.requested == token, self.link === p, self.live,
                  self.inquiry === q, p.state == .connected else { return }
            p.writeValue(Data("HS+INQ".utf8),for:q,type:.withResponse)
        }
    }

    @Published private(set) var results: [UUID: Candidate] = [:]
    @Published private(set) var status = "Ready to find your lunchbox"
    @Published private(set) var active = false
    var radio: CBCentralManager?
    var timer: Timer?

    var autoTarget: UUID?
    var resumeAttempted = false

    func resumeLast(_ saved: String) {
        guard !resumeAttempted else { return }
        resumeAttempted = true
        guard !active, link == nil, let id = UUID(uuidString:saved) else { return }
        autoTarget = id
        start()
    }

    func start() {
        guard !active, link == nil else { return }
        known.removeAll(); advertised.removeAll()
        nearby.removeAll()
        results.removeAll()
        active = true
        status = "Waiting for Bluetooth…"
        if let radio { centralManagerDidUpdateState(radio) }
        else { radio = CBCentralManager(delegate: self, queue: .main) }
    }

    func stop(_ message: String? = nil) {
        autoTarget = nil
        timer?.invalidate()
        timer = nil
        if radio?.isScanning == true { radio?.stopScan() }
        active = false
        status = message ?? (results.isEmpty ? "No lunchbox names detected" : "Scan complete")
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        if central.state != .poweredOn && link != nil { disconnect("Bluetooth unavailable") }
        guard active else { return }
        switch central.state {
        case .poweredOn:
            guard !central.isScanning else { return }
            status = ""
            central.scanForPeripherals(withServices: nil, options:[CBCentralManagerScanOptionAllowDuplicatesKey:true])
            timer = Timer.scheduledTimer(withTimeInterval: 20, repeats: false) { [weak self] _ in self?.stop() }
        case .unauthorized: stop("Allow Bluetooth access in Settings")
        case .poweredOff: stop("Turn on Bluetooth and scan again")
        case .unsupported: stop("Bluetooth LE unavailable")
        case .unknown: break
        default: stop("Bluetooth interrupted. Scan again.")
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        guard active, let identity = LunchboxIdentity(
            advertised: advertisementData[CBAdvertisementDataLocalNameKey] as? String,
            cached: peripheral.name) else { return }
        if identity.name == "SK-LunchBox-02",
           let manufacturer = advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data,
           let bytes = LunchboxIdentity.advertisedID(manufacturer) {
            advertised[peripheral.identifier] = bytes
            if approved(peripheral.identifier) { known.insert(peripheral.identifier) }
            else { known.remove(peripheral.identifier) }
        }
        nearby[peripheral.identifier] = peripheral
        let ids = advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] ?? []
        results[peripheral.identifier] = Candidate(id: peripheral.identifier, identity: identity,
            signal: RSSI.intValue, services: ids.map(\.uuidString).joined(separator: ", "))
        if LunchboxIdentity.shouldResume(autoTarget, peripheral.identifier, verified:known.contains(peripheral.identifier)),
           let candidate = results[peripheral.identifier] {
            connect(candidate)
        }
    }
}
