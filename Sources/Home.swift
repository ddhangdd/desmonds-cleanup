import SwiftUI

struct RootView: View {
    @ObservedObject var store: Store
    var body: some View {
        HStack(spacing:0) {
            Sidebar(s:store)
                .frame(width:218)
            Group {
                if store.busy {
                    Working(s:store)
                } else if let section = store.section, store.report != nil {
                    Browser(s:store, section:section)
                } else {
                    Overview(s:store)
                }
            }
            .frame(maxWidth:.infinity,maxHeight:.infinity)
            .background(Color.paper)
        }
        .foregroundStyle(Color.ink).background(Color.navy)
        .frame(minWidth:1000,minHeight:650)
        .sheet(item:$store.panel) { panel in
            PanelView(s:store,panel:panel)
        }
        .alert("Desmond’s Cleanup",isPresented:Binding(get:{store.warning != nil && store.panel == nil},set:{if !$0 {store.warning = nil}})) {
            Button("OK") { store.warning = nil }
        } message: { Text(store.warning ?? "") }
        .preferredColorScheme(.light)
        .tint(Color.teal)
    }
}

private struct Sidebar: View {
    @ObservedObject var s: Store
    var body: some View {
        VStack(alignment:.leading,spacing:4) {
            HStack(spacing:6) {
                Art(icon:true).frame(width:44,height:44)
                VStack(alignment:.leading,spacing:0) {
                    Text("Desmond’s").font(.system(size:18,weight:.semibold,design:.rounded)).tracking(-0.35)
                    Text("Cleanup").font(.system(size:17,weight:.semibold,design:.rounded)).foregroundStyle(Color.mint)
                }.accessibilityElement(children:.ignore).accessibilityLabel("Desmond’s Cleanup")
            }.padding(.bottom,28)
            nav("Overview","rectangle.grid.2x2",active:s.section == nil && !s.busy) { s.go(nil) }
            Text("SCAN RESULTS").font(.system(size:10,weight:.bold)).tracking(1.4)
                .foregroundStyle(.white.opacity(0.57)).padding(.leading,12).padding(.top,26).padding(.bottom,7)
            ForEach(Bucket.allCases) { b in
                nav(b.rawValue,b.icon,active:b == s.section && !s.busy,tone:b.sideColor,
                    count:s.report == nil ? nil : s.count(b)) { s.go(b) }
                    .disabled(s.report == nil)
                    .opacity(s.report == nil ? 0.85 : 1)
                    .help(s.report == nil ? "Run a scan to view results" : b.rawValue)
            }
            Spacer(minLength:12)
            if s.report != nil && !s.busy {
                Button { s.scan() } label: {
                    Label("Scan again",systemImage:"arrow.clockwise").font(.system(size:13,weight:.semibold)).frame(maxWidth:.infinity).frame(height:37)
                        .background(Color.mint,in:RoundedRectangle(cornerRadius:10)).foregroundStyle(Color.navy)
                }.buttonStyle(.plain).padding(.bottom,12)
            }
            Rectangle().fill(Color.white.opacity(0.12)).frame(height:1).padding(.bottom,10)
            nav("History","clock.arrow.circlepath") { s.panel = .history }
            nav("Scan settings","slider.horizontal.3") { s.panel = .settings }
        }
        .padding(.horizontal,15).padding(.top,41).padding(.bottom,20)
        .foregroundStyle(.white)
        .background(LinearGradient(colors:[Color(rgb:0x173747),Color.navy], startPoint:.topLeading,endPoint:.bottomTrailing))
        .disabled(s.busy)
    }
    func nav(_ title:String, _ icon:String,active:Bool = false,tone:Color = .white,count:Int? = nil,action:@escaping ()->Void) -> some View {
        Button(action:action) {
            HStack(spacing:9) {
                Image(systemName:icon).font(.system(size:15,weight:.medium)).frame(width:18)
                    .foregroundStyle(active ? Color.mint : tone)
                Text(title).font(.system(size:13,weight: active ? .semibold : .medium)).lineLimit(1)
                Spacer(minLength:0)
                if let count {
                    Text("\(count)").font(.system(size:11,weight:.medium)).monospacedDigit()
                        .foregroundStyle(active ? Color.mint : .white.opacity(0.72))
                }
            }.padding(.horizontal,11).frame(height:37)
                .background(active ? Color.white.opacity(0.12) : .clear,in:RoundedRectangle(cornerRadius:9))
                .contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}

struct Overview: View {
    @ObservedObject var s: Store
    var body: some View {
        VStack(spacing:0) {
            HStack {
                Text("Overview").font(.system(size:18,weight:.semibold))
                Spacer()
                Label("On this Mac only",systemImage:"lock").font(.system(size:12,weight:.medium)).foregroundStyle(Color.muted)
            }.padding(.horizontal,32).padding(.top,39)
            Spacer()
            if let report = s.report {
                summary(report)
            } else {
                Art().frame(width:460,height:232)
                Text("Find files left behind").font(.system(size:34,weight:.bold)).tracking(-0.9).padding(.top,14)
                Text("Look for data from apps you’ve removed.\nReview each match before moving anything to the Trash.")
                    .font(.system(size:15)).foregroundStyle(Color.muted).lineSpacing(5)
                    .multilineTextAlignment(.center).fixedSize(horizontal:false,vertical:true).padding(.top,12)
                Button { s.scan() } label: {
                    HStack(spacing:9) {
                        Image(systemName:"magnifyingglass")
                        Text("Scan this Mac")
                    }.frame(minWidth:135)
                }.buttonStyle(ActionStyle(primary:true)).padding(.top,25)
                if !s.status.isEmpty {
                    Text(s.status).foregroundStyle(Color.muted).padding(.top,12)
                }
            }
            Spacer()
            Divider()
            HStack(spacing:7) {
                Image(systemName:"clock").foregroundStyle(Color.muted)
                Text(s.archive.scans.first.map { "Last scan " + $0.date.formatted(date:.abbreviated,time:.shortened) } ?? "No scans yet")
                Spacer()
                Button { s.panel = .settings } label: {
                    HStack(spacing:5) {
                        Text(s.archive.system ? "User and system folders" : "User Library only")
                        Image(systemName:"chevron.right").font(.system(size:10,weight:.bold))
                    }.foregroundStyle(Color.teal)
                }.buttonStyle(.plain)
            }.font(.system(size:12,weight:.medium)).foregroundStyle(Color.muted).padding(.horizontal,30).frame(height:54)
        }
        .background(RadialGradient(colors:[Color(rgb:0xE1F3F1),Color.paper],center:UnitPoint(x:0.5,y:0.39),startRadius:22,endRadius:295))
    }

    func summary(_ report:Report) -> some View {
        let total = s.count(.candidates)
        return VStack(spacing:16) {
            Art().frame(width:320,height:160)
            Text("\(total) possible \(total == 1 ? "leftover" : "leftovers")")
                .font(.system(size:32,weight:.bold)).tracking(-0.8)
            Text("\(s.eligibleCount) eligible to move to Trash  •  \(prettySize(s.eligibleBytes))")
                .foregroundStyle(Color.muted)
            Button("View results") { s.go(.candidates) }.buttonStyle(ActionStyle(primary:true))
            Button { s.panel = .coverage } label: {
                Label("Scan coverage   ·   \(report.inventory.names.count) app identifiers   ·   \(report.visited) folders scanned   ·   \(report.issues.count) scan issues",systemImage:"info.circle")
                    .foregroundStyle(Color.teal)
            }.buttonStyle(.plain).padding(.top,18)
        }
    }
}

private struct Working: View {
    @ObservedObject var s: Store
    var body: some View {
        VStack(spacing:16) {
            Art().frame(width:360,height:181)
            Text(s.moving ? "Checking your selection" : "Scanning this Mac").font(.system(size:26,weight:.bold))
            ProgressView().progressViewStyle(.linear).frame(width:245)
            Text(s.progress).foregroundStyle(Color.muted)
            if !s.moving {
                Button("Cancel scan") { s.cancel() }.keyboardShortcut(.cancelAction).buttonStyle(ActionStyle(compact:true))
            }
        }
    }
}
