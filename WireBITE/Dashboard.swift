import SwiftUI

@main
struct WireBITEApp: App {
    @StateObject private var finder = LunchboxFinder()
    @Environment(\.scenePhase) private var phase
    @AppStorage("fahrenheit") private var fahrenheit = true
    @State private var target = 85
    @State private var minutes = 0
    @AppStorage("preferHardwareF") private var preferHardwareF = true
    @AppStorage("lastLunchbox") private var saved = ""
    @State private var enrollment: Candidate?
    @State private var enrollmentID: Data?
    @State private var choice: UUID?
    private let lime = Color(red:0.63,green:0.94,blue:0.24)
    private var box: BoxStatus { finder.box }
    private func temp(_ number:Int?) -> String {
        guard let number else { return "—" }
        return fahrenheit ? String(format:"%.0f°F", Double(number)*1.8+32) : String(number)+"°C"
    }
    @State private var command = ""
    @State private var approval = ""
    @AppStorage("lastTargetC") private var remembered = 85
    @State private var prompt = ""
    private var signal: some View {
        let color:Color = finder.flashing != nil ? (finder.lit ? (finder.flashing == .failure ? .red : .blue) : .gray) : (finder.live ? lime : .gray)
        return Image(systemName:"antenna.radiowaves.left.and.right").font(.system(size:18,weight:.semibold))
            .foregroundStyle(color).frame(width:44,height:44).background(lime.opacity(0.06),in:RoundedRectangle(cornerRadius:11))
            .accessibilityLabel(finder.flashing == .failure ? "Error" : finder.live ? "Connected" : "Disconnected")
    }
    private var targetValue:Int {
        if ready, box.validTarget, box.fast != true, let c = box.panel { return c }
        return min(120,max(50,remembered))
    }
    private func review(_ key:String) {
        guard !finder.controlToken.isEmpty else {
            finder.outcome = "Connect your lunchbox first, then choose the control again"; return
        }
        if finder.canRefresh && Date().timeIntervalSince(finder.snapshotTime) > 20 && key != "stop" { finder.refresh() }
        command = key; approval = finder.controlToken
        switch key {
        case "Target": target = targetValue
        case "Delay": minutes = box.delayMinutes ?? 0
        case "max": prompt = "MAX now? "+temp(120)
        case "start": prompt = "Start "+temp(box.panel)+"?\nDelay "+(box.delay ?? "—")
        case "stop": prompt = "Stop heating?"
        case "power": prompt = box.powered == true ? "Power off?" : "Power on?"
        default: command = ""
        }
    }
    private func confirm() {
        let key = command
        command = ""
        guard ready, !key.isEmpty, approval == finder.controlToken else { return }
        let action = key == "Target" ? "temp/\(target)" : key == "Delay" ? "time/\(minutes)" : key
        finder.perform(action,expected:approval)
    }
    private var gear: some View {
        Button { open("Settings") } label: {
            Label("Settings",systemImage:"gearshape.fill").labelStyle(.iconOnly).foregroundStyle(.white)
        }.tint(.white)
    }
    var body: some Scene {
        WindowGroup {
            NavigationStack {
                GeometryReader { screen in
                let landscape = screen.size.width > screen.size.height
                let expanded = !landscape && screen.size.width >= 500
                let short = landscape && screen.size.height < 500
                VStack(spacing:short ? 6 : 12) {
                        if !expanded { header(compact: !landscape) }
                        connection
                        if box.fault && finder.live {
                            Label("NTCERR received. Keep heating off.",systemImage:"exclamationmark.triangle.fill").foregroundStyle(.orange)
                        }
                        TimelineView(.periodic(from:.now,by:15)) { tick in tiles(at:tick.date) }
                        if (finder.blocked || finder.outcome.contains("…") || (!finder.outcome.isEmpty && finder.outcome != "Confirmed by lunchbox")) {
                            Text(finder.outcome).font(.footnote).lineLimit(2).minimumScaleFactor(0.8).foregroundStyle(finder.blocked ? Color.orange : muted)
                        }
                }
                .padding(.horizontal,expanded || landscape ? 20 : 12).padding(.vertical,short ? 4 : 12)
                .frame(maxWidth:.infinity,maxHeight:.infinity)
                .background(Color(red:0.025,green:0.035,blue:0.031).ignoresSafeArea())
                .ignoresSafeArea(.container,edges:landscape ? .horizontal : [])
                .statusBarHidden(landscape)
                .toolbar(expanded ? .visible : .hidden,for:.navigationBar)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    if expanded {
                        if #available(iOS 27.1, *) {
                            ToolbarItem(placement:.topBarLeading) { brand.fixedSize(horizontal:true,vertical:false) }
                                .sharedBackgroundVisibility(.hidden).axisBehavior(.horizontalOnly)
                            ToolbarItem(placement:.principal) { heaterControl }
                                .sharedBackgroundVisibility(.hidden).axisBehavior(.horizontalOnly)
                            ToolbarItem(placement:.topBarTrailing) { bluetoothButton }
                                .sharedBackgroundVisibility(.hidden).axisBehavior(.horizontalOnly)
                        } else {
                            ToolbarItem(placement:.topBarLeading) { brand.fixedSize(horizontal:true,vertical:false) }
                            ToolbarItem(placement:.principal) { heaterControl }
                            ToolbarItem(placement:.topBarTrailing) { bluetoothButton }
                        }
                    }
                    if #available(iOS 27.1, *) {
                        ToolbarItem(placement:.navigationBarTrailing) { gear }.axisBehavior(.horizontalOnly)
                    } else {
                        ToolbarItem(placement:.navigationBarTrailing) { gear }
                    }
                }
                .toolbarBackground(.hidden,for:.navigationBar)
                }
            }.tint(lime).preferredColorScheme(.dark)
            .sheet(isPresented:$presenting,onDismiss:{
                if finder.active { finder.stop() }

            }) { drawer }
            .onChange(of:finder.selected) { _, name in
                if name != nil || pane != "Bluetooth" { command = ""; presenting = false }
            }
            .task(id:finder.live) {
                while finder.live && !Task.isCancelled {
                    do { try await Task.sleep(for:.seconds(20)) } catch { break }
                    if phase == .active && finder.canRefresh && !finder.blocked && finder.pending == nil &&
                        Date().timeIntervalSince(finder.snapshotTime) >= 20 { finder.refresh() }
                }
            }
            .onOpenURL { url in
                if url.scheme == "wirebite", let key = url.host, ["power","max","start","stop"].contains(key) { review(key) }
            }
            .onChange(of:finder.controlToken) { _, new in
                if approval != new { command = "" }
                if ready, box.fast != true, box.validTarget, let c = box.panel { remembered = c }
            }
            .onChange(of:finder.box.running) { _, _ in command = "" }
            .onAppear { if phase == .active { finder.resumeLast(saved) } }
            .onChange(of:phase) { _, next in
                if next == .active { finder.resumeLast(saved) }
                if next == .background { finder.resumeAttempted = false; command = ""; if finder.active { finder.stop() } }
                if next == .active && finder.canRefresh { finder.refresh() }
            }
        }
    }
    @State private var presenting = false
    @State private var pane = ""

    private let muted = Color(red:0.62,green:0.68,blue:0.64)
    private let red = Color(red:1,green:0.30,blue:0.31)
    private var ready:Bool { finder.live && !finder.controlToken.isEmpty }
    private func open(_ page:String) {
        command = ""; pane = page; presenting = true
    }
    private var heaterControl:some View {
        TimelineView(.periodic(from:.now,by:5)) { tick in
            let fresh = ready && (!finder.statusQuiet || box.powered == false) && tick.date.timeIntervalSince(finder.snapshotTime) < 45
            let label = !fresh || finder.blocked ? "—" : box.heaterLabel
            Button {
                command = ""
                finder.perform("off",expected:finder.controlToken)
            } label: {
                HStack(spacing:5) {
                    Image(systemName:"power")
                    Rectangle().fill(.white.opacity(0.4)).frame(width:1,height:14)
                    Image(systemName:"flame.fill")
                        .foregroundStyle(label == "On" ? Color.yellow : .white.opacity(0.65))
                    Text(label).frame(width:40)

                }
                .font(.system(size:14,weight:.bold)).foregroundStyle(.white)
                .lineLimit(1).minimumScaleFactor(0.75)
                .frame(width:116,height:32)
                .background(Color(red:0.76,green:0.12,blue:0.16),in:Capsule())
                .frame(minHeight:44).contentShape(Rectangle())
            }.buttonStyle(.plain).disabled(!ready)
            .accessibilityLabel("Power off lunchbox").accessibilityValue("Heater "+label)
        }
    }
    private func header(compact:Bool) -> some View {
        HStack(spacing:compact ? 4 : 12) {
            if compact {
                Image("HeaderIcon").resizable().frame(width:32,height:32)
                    .clipShape(RoundedRectangle(cornerRadius:8)).accessibilityHidden(true)
                Text("WIREBITE").font(.system(size:18,weight:.black)).lineLimit(1)
                    .minimumScaleFactor(0.65).frame(maxWidth:.infinity,alignment:.leading)
                heaterControl.fixedSize()
            } else {
                brand
                Spacer()
            }
            bluetoothButton
            gear.font(.system(size:21)).frame(width:44,height:44)
                .background(.white.opacity(0.12),in:Circle())
        }.frame(height:44).overlay { if !compact { heaterControl } }
    }
    private var brand:some View {
        HStack(spacing:6) {
            Image("HeaderIcon").resizable().scaledToFill().frame(width:42,height:42)
                .clipShape(RoundedRectangle(cornerRadius:11))
                .overlay(RoundedRectangle(cornerRadius:13).stroke(.white.opacity(0.09)))
                .accessibilityHidden(true)
            Text("WIREBITE").foregroundStyle(.white).font(.system(size:24,weight:.black)).tracking(1).lineLimit(1).minimumScaleFactor(0.65)
        }
    }
    private var bluetoothButton:some View {
            Button { open(finder.selected == nil ? "Bluetooth" : "Settings") } label: {
                BluetoothMark().stroke(.white,style:StrokeStyle(lineWidth:2.1,lineCap:.butt,lineJoin:.miter))
                    .frame(width:14,height:22).frame(width:32,height:32)
                    .background(finder.live ? Color(red:0.05,green:0.40,blue:0.85) : Color(red:0.76,green:0.16,blue:0.19),in:RoundedRectangle(cornerRadius:7))
                    .frame(width:36,height:44)
            }.accessibilityLabel("Bluetooth and preferences")
    }
    private var connection:some View {
        let linked = finder.selected != nil
        return HStack(spacing:12) {
            signal
            VStack(alignment:.leading,spacing:2) {
                (Text("Lunchbox: ").foregroundColor(.white) + Text(finder.live ? "Connected" : linked ? "Connecting" : "Disconnected").foregroundColor(finder.live ? lime : linked ? .orange : red))
                    .font(.system(size:15,weight:.semibold)).lineLimit(1).minimumScaleFactor(0.66)
                if let name = finder.selected { Text(finder.statusQuiet ? (box.powered == false ? "Last reported off" : "Status unavailable") : name).font(.caption).foregroundStyle(muted) }
            }.frame(maxWidth:.infinity,alignment:.leading)
            Button(linked ? (finder.live ? "Disconnect" : "Cancel") : "Connect") {
                if linked { finder.disconnect() }
                else { choice = nil; finder.autoTarget = nil; open("Bluetooth"); finder.start() }
            }.wireButton(linked ? Color(white:0.19) : lime, ink:linked ? .white : .black)
        }.panel()
    }
    private func keyButton(_ symbol:String,_ label:String,_ color:Color,_ action:@escaping ()->Void) -> some View {
        Button(action:action) {
            Image(systemName:symbol).font(.system(size:18,weight:.bold)).foregroundStyle(color)
                .frame(maxWidth:.infinity,minHeight:44).background(.white.opacity(0.095),in:RoundedRectangle(cornerRadius:10))
        }.buttonStyle(RemotePressStyle()).accessibilityLabel(label)
    }
    private func adjust(_ delta:Int) {
        if command == "Target" { target = min(120,max(50,target+delta)) }
        else { minutes = min(2880,max(0,minutes+delta)) }
    }
    private func inline(_ key:String)->some View {
        let editing = key == "Target" || key == "Delay"
        let danger = key == "stop" || key == "max" || key == "start"
        return VStack(spacing:6) {
            if editing {
                Text(key == "Target" ? temp(target) : String(format:"%02d:%02d",minutes/60,minutes%60))
                    .font(.headline.monospacedDigit()).lineLimit(1).minimumScaleFactor(0.7)
                    .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.center)
                HStack(spacing:8) {
                    keyButton("minus","Decrease",.white) { adjust(-1) }.buttonRepeatBehavior(.enabled)
                    keyButton("plus","Increase",.white) { adjust(1) }.buttonRepeatBehavior(.enabled)
                }
            } else {
                Text(prompt).font(.system(size:15,weight:.semibold)).multilineTextAlignment(.center).minimumScaleFactor(0.75)
                    .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.center)
            }
            HStack(spacing:8) {
                keyButton("xmark","Cancel",.white) { command = "" }
                keyButton("checkmark","Confirm "+key,danger ? red : lime) { confirm() }
            }
        }.padding(.horizontal,9).padding(.top,editing ? 6 : 9).padding(.bottom,9)
    }
    private func tile(_ large:Bool,_ title:String,_ icon:String,_ key:String,_ color:Color,_ enabled:Bool,_ active:Bool) -> some View {
        let selected = command == key && enabled
        let shape = RoundedRectangle(cornerRadius:16)
        let maximum = key == "max"
        let glow = ready && !finder.statusQuiet && !finder.blocked && ((key == "Delay" && box.timerArmed) ||
            (key == "Target" && box.validTarget && box.normalHeat) ||
            (maximum && box.fast == true) || (key == "stop" && box.running))
        let ink = maximum && active ? Color.white : (finder.live ? color.opacity(active || enabled || glow ? 1 : 0.72) : muted)
        let tint:Double = maximum && active ? 0.68 : glow ? 0.19 : finder.live ? (active ? 0.12 : 0.085) : (maximum ? 0.095 : 0.05)
        return Color.clear.frame(maxWidth:.infinity,maxHeight:.infinity)
            .overlay {
                if selected {
                    GeometryReader { space in
                        if space.size.height < 140 && (key == "Target" || key == "Delay") {
                            VStack(spacing:4) {
                                Text(key == "Target" ? temp(target) : String(format:"%02d:%02d",minutes/60,minutes%60))
                                    .font(.headline.monospacedDigit())
                                HStack(spacing:3) {
                                    keyButton("minus","Decrease",.white) { adjust(-1) }.buttonRepeatBehavior(.enabled)
                                    keyButton("plus","Increase",.white) { adjust(1) }.buttonRepeatBehavior(.enabled)
                                    keyButton("xmark","Cancel",.white) { command = "" }
                                    keyButton("checkmark","Confirm "+key,lime) { confirm() }
                                }
                            }.padding(.horizontal,5).frame(maxHeight:.infinity)
                        } else { inline(key) }
                    }
                }
                else {
                    Button { review(key) } label: {
                        VStack(spacing:12) {
                            Image(systemName:icon).font(.system(size:large ? 34 : 24,weight:.semibold)).foregroundStyle(ink)
                                .shadow(color:glow ? color.opacity(0.85) : .clear,radius:6)
                            Text(title).font(.system(size:large ? 23 : 17,weight:.semibold)).lineLimit(1).minimumScaleFactor(0.75).monospacedDigit().foregroundStyle(active ? Color.white : muted)
                        }.frame(maxWidth:.infinity,maxHeight:.infinity).contentShape(shape)
                    }.buttonStyle(RemotePressStyle()).disabled(!enabled)
                    .accessibilityLabel(key == "battery" ? "Battery "+title : key.capitalized+" "+title)
                }
            }
            .background(shape.fill(color.opacity(tint)))
            .background(Color(red:0.06,green:0.069,blue:0.065),in:shape)
            .overlay(shape.stroke(color.opacity(selected || glow ? 0.9 : active ? 0.32 : 0.15),lineWidth:glow ? 1.6 : 1).shadow(color:glow ? color.opacity(0.75) : .clear,radius:5).allowsHitTesting(false))
    }
    private func powerTitle(_ now:Date) -> String {
        guard finder.live, box.powered == true else { return "Power" }
        if box.trend.charging(at:now) { return "Charging" }
        guard let m = box.trend.minutes(at:now) else { return "Estimating…" }
        return m < 60 ? "~"+String(m)+" min" : String(format:"~%dh %02dm",m/60,m%60)
    }
    private func tiles(at now:Date)->some View {
        let show = finder.live
        let running = ready && box.running
        let available = ready && !finder.blocked && !finder.statusQuiet
        let reading = show ? box.reported : nil
        let sensor = reading == nil ? (fahrenheit ? "—°F" : "—°C") : temp(reading)
        let heatLabel = sensor
        let canStart = available && box.action("start") != nil
        let canMax = available && box.action("max") != nil
        let edit = available && box.idle && !running
        let battery = show ? box.percent : nil
        let level = battery ?? 0
        let symbol = level > 87 ? "100" : level > 62 ? "75" : level > 37 ? "50" : level > 12 ? "25" : "0"
        return GeometryReader { bounds in
            let wide = bounds.size.width > bounds.size.height && bounds.size.width >= 480
            let large = bounds.size.width >= 480 && bounds.size.height >= 330
            let grid = wide ? AnyLayout(HStackLayout(spacing:12)) : AnyLayout(VStackLayout(spacing:12))
            let pair = wide ? AnyLayout(VStackLayout(spacing:12)) : AnyLayout(HStackLayout(spacing:12))
            grid {
            pair {
                tile(large,powerTitle(now),"power","power",lime,ready && box.powered != nil && (available || box.powered == true),available && box.powered == true)
                tile(large,battery.map { String($0)+"%" } ?? "%",show && box.trend.charging(at:now) ? "battery.100percent.bolt" : "battery."+symbol+"percent","battery",battery == nil ? lime : level <= 15 ? red : level <= 30 ? .orange : lime,false,battery != nil)
            }
            pair {
                tile(large,temp(targetValue),"thermometer.medium","Target",.orange,edit,edit)
                tile(large,temp(120),"flame.fill","max",red,canMax && !running,ready && box.fast == true)
            }
            pair {
                tile(large,heatLabel,running ? "stop.fill" : "play.fill",running ? "stop" : "start",running ? red : .cyan,running || canStart,running || canStart)
                tile(large,show ? box.delay ?? "00:00" : "00:00","timer","Delay",.cyan,edit && box.delay != nil,edit && (box.delayMinutes ?? 0)>0)
            }
            }
        }
    }
    private var drawer:some View {
        NavigationStack {
            ScrollView {
                VStack(alignment:.leading,spacing:16) {
                    if pane == "Bluetooth" { discovery }
                    else {
                        preferences
                        if finder.live { details; messages }
                        if !finder.outcome.isEmpty { Text(finder.outcome) }
                        if let m = box.delayMinutes, m > 0 { Text("Set delay to zero to enable MAX.").font(.caption) }
                    }
                }.padding()
            }.background(Color(red:0.025,green:0.035,blue:0.031))
            .alert(item:$enrollment) { item in
                Alert(title:Text("Enable controls for this SDFH04?"),
                      message:Text("Confirm this is your SK-LunchBox-02 (ID " + String(item.id.uuidString.prefix(8)) + "). Connect only if you can identify the unit. Heating requires a separate confirmation."),
                      primaryButton:.default(Text("Verify and connect")) { finder.connect(item,confirmed:enrollmentID) },
                      secondaryButton:.cancel())
            }
            .navigationTitle(pane).navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { presenting = false } }
        }.tint(lime).preferredColorScheme(.dark)
    }
    @ViewBuilder var discovery: some View {
        VStack(alignment:.leading,spacing:14) {
            HStack {
                Text("LUNCHBOXES").font(.caption.bold()).tracking(1).foregroundStyle(lime)
                Spacer()
                if finder.active { ProgressView().tint(lime) }
                Button(finder.active ? "Stop scan" : "Scan") {
                    if finder.active { finder.stop() } else { choice = nil; finder.start() }
                }.wireButton(lime)
            }
            if !finder.status.isEmpty { Text(finder.status).font(.headline) }
            if !finder.outcome.isEmpty { Text(finder.outcome).font(.caption) }
        }.panel()
        ForEach(finder.results.values.sorted { $0.id.uuidString < $1.id.uuidString }) { item in
            let picked = choice == item.id || (choice == nil && saved == item.id.uuidString)
            VStack(alignment:.leading,spacing:10) {
                Button { choice = item.id } label: {
                    HStack {
                        Image(systemName:picked ? "checkmark.circle.fill" : "circle").foregroundStyle(lime).font(.title2)
                        VStack(alignment:.leading,spacing:4) {
                            Text(item.identity.family.rawValue.uppercased()).font(.caption.bold()).tracking(1).foregroundStyle(lime)
                            Text(item.identity.name).font(.title3.bold()).foregroundStyle(.white)
                            Text(String(item.id.uuidString.prefix(8))+" · "+String(item.signal)+" dBm").font(.caption.monospaced()).foregroundStyle(.secondary)
                        }
                        Spacer()
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityValue(picked ? "Selected" : "Select")
                if picked {
                    HStack {
                        Text(saved == item.id.uuidString ? "Last connected" : "Selected").font(.subheadline).foregroundStyle(.secondary)
                        Spacer()
                        if item.identity.name == "SK-LunchBox-02" && finder.advertised[item.id] == nil {
                            Text("Waiting for device ID").font(.caption)
                        } else {
                        Button("Connect") {
                            if let bytes = finder.advertised[item.id], !finder.approved(item.id) {
                                enrollmentID = bytes
                                enrollment = item
                            } else { finder.connect(item) }
                        }.wireButton(lime)
                        }
                    }
                }
            }.panel().overlay(RoundedRectangle(cornerRadius:16).stroke(picked ? lime.opacity(0.6) : .clear))
        }
    }
    private var preferences:some View {
        VStack(alignment:.leading,spacing:10) {
            Picker("Phone display units",selection:$fahrenheit) {
                Text("°F").tag(true)
                Text("°C").tag(false)
            }.pickerStyle(.segmented)
            Toggle("Sync Lunchbox display",isOn:$preferHardwareF)
        }.panel()
    }
    private var details:some View {
        VStack(alignment:.leading,spacing:12) {
            Text("SENSOR TEMPERATURE").font(.caption.bold()).foregroundStyle(.secondary)
            Text(temp(box.reported)).font(.system(size:64,weight:.bold,design:.rounded)).monospacedDigit().foregroundStyle(lime)
            Divider()
            LabeledContent("Battery",value:box.percent.map { String($0)+"%" } ?? "—")
            ProgressView(value:Double(box.percent ?? 0),total:100)
            Text("Charging is inferred from rising readings. Runtime uses recent battery drain in the current mode.").font(.caption).foregroundStyle(muted)
            if let unit = box.panelFahrenheit {
                LabeledContent("Lunchbox display",value:unit ? "°F" : "°C")
            }
            LabeledContent("Panel value",value:temp(box.panel))
            LabeledContent("Delay",value:box.delay ?? "—")
            LabeledContent("Power",value:box.powered.map { $0 ? "On":"Off" } ?? "—")
            LabeledContent("MAX mode",value:box.fast.map { $0 ? "On":"Off" } ?? "—")
            LabeledContent("Start command status",value:box.startFlag.map { $0 ? "On":"Off" } ?? "—")
            if finder.live {
                if let last = box.last {
                    TimelineView(.periodic(from:.now,by:1)) { context in
                        let age = max(0,Int(context.date.timeIntervalSince(last)))
                        Text("Last status · "+String(age)+"s ago"+(age > 30 ? " · May be stale" : "")).foregroundStyle(age > 30 ? Color.orange : Color.secondary)
                    }
                } else { Text(finder.status).foregroundStyle(.secondary) }
            }
        }.monospacedDigit().panel()
    }
    private var messages:some View {
        DisclosureGroup("Bluetooth messages") {
        if (finder.canRefresh || !finder.inquiryStatus.isEmpty) {
            HStack {
                Button("Refresh status") { finder.refresh() }.disabled(!finder.canRefresh)
                Spacer()
                Text(finder.inquiryStatus).font(.caption).foregroundStyle(.secondary)
            }
        }

            Text(box.recent.joined(separator:"\n")).font(.caption.monospaced()).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading)
        }.panel()
    }
}
private extension View {
    func panel() -> some View {
        padding(12).frame(maxWidth:.infinity,alignment:.leading)
             .background(LinearGradient(colors:[Color(red:0.09,green:0.13,blue:0.10),Color(red:0.072,green:0.089,blue:0.081)],startPoint:.topLeading,endPoint:.bottomTrailing),in:RoundedRectangle(cornerRadius:16))
            .overlay(RoundedRectangle(cornerRadius:16).stroke(Color.white.opacity(0.09)))
    }
    func wireButton(_ fill:Color, ink:Color = .black) -> some View {
        buttonStyle(.plain).font(.system(size:13,weight:.semibold)).foregroundStyle(ink)
            .padding(.horizontal,12).padding(.vertical,10).background(fill,in:RoundedRectangle(cornerRadius:10))
    }
}
private struct BluetoothMark: Shape {
    func path(in rect: CGRect) -> Path {
        let x = rect.width, y = rect.height
        var path = Path()
        path.move(to: CGPoint(x: x * 0.5, y: y * 0.04))
        path.addLine(to: CGPoint(x: x * 0.5, y: y * 0.96))
        path.addLine(to: CGPoint(x: x * 0.85, y: y * 0.74))
        path.addLine(to: CGPoint(x: x * 0.15, y: y * 0.26))
        path.move(to: CGPoint(x: x * 0.15, y: y * 0.74))
        path.addLine(to: CGPoint(x: x * 0.85, y: y * 0.26))
        path.addLine(to: CGPoint(x: x * 0.5, y: y * 0.04))
        return path
    }
}
private struct RemotePressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? 0.98 : 1).opacity(configuration.isPressed ? 0.78 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
