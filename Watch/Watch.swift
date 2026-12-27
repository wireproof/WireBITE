import SwiftUI
import WatchConnectivity

final class Remote: NSObject, ObservableObject, WCSessionDelegate {
    @Published var state = "Open WireBITE on iPhone"
    @Published var details = ""
    @Published var result = ""
    @Published var token = ""
    @Published var updated: Date?
    var busy = false
    override init() { super.init(); WCSession.default.delegate = self; WCSession.default.activate() }
    func session(_ session:WCSession,activationDidCompleteWith activationState:WCSessionActivationState,error:Error?) {
        DispatchQueue.main.async { self.send("status") }
    }
    func send(_ action:String, expected:String = "") {
        let session = WCSession.default
        guard session.activationState == .activated, session.isReachable else {
            state = "Open WireBITE on iPhone"; token = ""; details = ""; return
        }
        if action == "status" && busy { return }
        busy = true
        if action != "status" { result = "Requesting…" }
        session.sendMessage(["action":action,"token":expected],replyHandler:{ info in
            DispatchQueue.main.async {
                self.busy = false
                self.state = info["state"] as? String ?? "Disconnected"
                self.details = info["details"] as? String ?? ""
                self.token = info["token"] as? String ?? ""
                self.updated = (info["time"] as? Double).map(Date.init(timeIntervalSince1970:))
                self.result = info["result"] as? String ?? ""
            }
        },errorHandler:{ _ in
            DispatchQueue.main.async { self.busy = false; self.token = ""; self.state = "Phone unavailable"; self.result = "Unconfirmed · check lunchbox" }
        })
    }
}
@main struct WatchApp: App {
    @StateObject var remote = Remote()
    @State var choice = ""
    @State var token = ""
    @State var showing = false
    @State var summary = ""
    @Environment(\.scenePhase) var phase
    var body: some Scene {
        WindowGroup {
            ScrollView {
                VStack(alignment:.leading,spacing:6) {
                    Text("WireBITE").italic().bold().foregroundStyle(.green)
                    Text(remote.state).font(.headline)
                    Text(remote.details).font(.caption)
                    if let time = remote.updated { Text(time,style:.relative).font(.caption2).foregroundStyle(.secondary) }
                    Text(remote.result).font(.caption).foregroundStyle(.orange)
                    ForEach(["Power","MAX","Start","Stop"],id:\.self) { name in
                        Button(name) {
                            choice = name; token = remote.token; summary = remote.details; showing = true
                        }.tint(name=="Stop" ? Color.red : .green).disabled(remote.token.isEmpty)
                    }
                    Button("Refresh") { remote.send("status") }
                }
            }.confirmationDialog(choice,isPresented:$showing,titleVisibility:.visible) {
                Button("Confirm "+choice) { remote.send(choice.lowercased(),expected:token) }
                Button("Cancel",role:.cancel) {}
            } message: { Text(choice == "MAX" ? "Heat immediately at 248°F" : summary) }
            .task(id:phase) {
                while phase == .active && !Task.isCancelled {
                    remote.send("status")
                    do { try await Task.sleep(for:.seconds(4)) } catch { break }
                }
            }
        }
    }
}
