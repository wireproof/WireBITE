import SwiftUI
import WidgetKit
struct Entry: TimelineEntry { let date = Date() }
struct Provider: TimelineProvider {
    func placeholder(in context:Context)->Entry { Entry() }
    func getSnapshot(in context:Context,completion:@escaping(Entry)->Void){ completion(Entry()) }
    func getTimeline(in context:Context,completion:@escaping(Timeline<Entry>)->Void){ completion(Timeline(entries:[Entry()],policy:.never)) }
}
@main struct Remote: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind:"WireBITE.Remote",provider:Provider()) { _ in
            VStack(alignment:.leading,spacing:10) {
                HStack {
                    (Text("Wire").foregroundColor(.white)+Text("BITE").foregroundColor(.green)).bold().italic()
                    Spacer()
                    Text("Review on iPhone").font(.caption).foregroundStyle(.secondary)
                }
                HStack {
                    ForEach(["Power","MAX","Start","Stop"],id:\.self) { name in
                        Link(destination:URL(string:"wirebite://"+name.lowercased())!) {
                            VStack(spacing:6) {
                                Image(systemName:["Power":"power","MAX":"flame.fill","Start":"play.fill"][name] ?? "stop.fill")
                                Text(name).font(.caption.bold())
                            }.frame(maxWidth:.infinity,minHeight:62).background(.white.opacity(0.08),in:RoundedRectangle(cornerRadius:12))
                        }.foregroundStyle(name=="Stop" ? Color.red : Color(red:0.63,green:0.94,blue:0.24))
                    }
                }
            }.containerBackground(Color(red:0.05,green:0.08,blue:0.06),for:.widget).environment(\.colorScheme,.dark)
        }.configurationDisplayName("WireBITE Remote").description("Open a control for confirmation on your iPhone.").supportedFamilies([.systemMedium])
    }
}
