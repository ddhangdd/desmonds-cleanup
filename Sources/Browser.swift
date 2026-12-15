import SwiftUI

struct Browser: View {
    @ObservedObject var s: Store
    let section: Bucket
    var body: some View {
        let rows = s.visible
        let grouped = s.groupByApp && section != .protected && section != .ignored
        let groups = grouped ? s.visibleGroups : []
        let active = rows.first(where: { $0.id == s.focused }) ?? rows.first
        let chosen = s.chosen
        VStack(spacing:0) {
            HStack(alignment:.center) {
                VStack(alignment:.leading,spacing:5) {
                    Text(section.rawValue).font(.system(size:25,weight:.bold)).tracking(-0.6)
                    Text(subtext).font(.system(size:12)).lineLimit(2).foregroundStyle(Color.muted)
                }
                Spacer(minLength:12)
                Button { s.panel = .coverage } label: {
                    let n = s.report?.issues.count ?? 0
                    Label(n > 0 ? "Scan coverage · \(n) \(n == 1 ? "issue" : "issues")" : "Scan coverage",systemImage:n>0 ? "exclamationmark.triangle" : "info.circle")
                        .foregroundStyle(n>0 ? Bucket.review.color : Color.teal)
                }.buttonStyle(ActionStyle(compact:true))
            }.padding(.horizontal,25).padding(.bottom,18).padding(.top,38)
            Divider()
            HStack(spacing:0) {
                VStack(spacing:0) {
                    controls
                    if rows.isEmpty {
                        VStack(spacing:12) {
                            Image(systemName:"magnifyingglass").font(.system(size:28)).foregroundStyle(Color.muted)
                            Text(querying ? "No matches" : "No items here").font(.headline)
                            if querying {
                                Button("Clear filters") { s.showEligible = false; s.query = "" }.buttonStyle(ActionStyle(compact:true))
                            } else {
                                Text(section == .high ? "High confidence requires a match from an earlier scan." : "Check scan coverage to see which folders were covered.")
                                    .font(.callout).foregroundStyle(Color.muted).multilineTextAlignment(.center)
                            }
                        }.padding().frame(maxWidth:.infinity,maxHeight:.infinity)
                    } else {
                        ScrollViewReader { proxy in
                            ScrollView {
                                LazyVStack(spacing:4) {
                                    if grouped {
                                        ForEach(groups) { group in
                                            groupHeader(group)
                                            ForEach(group.rows) { f in item(f,focused:f.id == active?.id).id(f.id) }
                                        }
                                    } else {
                                        ForEach(rows) { f in item(f,focused:f.id == active?.id).id(f.id) }
                                    }
                                }.padding(.horizontal,13).padding(.vertical,4)
                            }
                            .onChange(of:section) { if let first = rows.first { proxy.scrollTo(first.id,anchor:.top) } }
                            .onChange(of:s.focused) { if let id = s.focused { proxy.scrollTo(id) } }
                        }
                    }
                    HStack(spacing:14) {
                        if grouped {
                            Text("\(rows.count) \(rows.count == 1 ? "item" : "items") · \(groups.count) \(groups.count == 1 ? "app" : "apps")").monospacedDigit()
                        } else {
                            Text("\(rows.count) \(rows.count == 1 ? "item" : "items")").monospacedDigit()
                        }
                        Spacer()
                        if section != .protected && section != .ignored {
                            Toggle("Group by app",isOn:$s.groupByApp).toggleStyle(.checkbox)
                                .help("Group related leftovers by application or identifier")
                            Toggle("Eligible only",isOn:$s.showEligible).toggleStyle(.checkbox)
                                .help("Show only items eligible for a reviewed move to Trash")
                        }
                    }.font(.system(size:12)).foregroundStyle(Color.muted).padding(.horizontal,20).frame(height:40)
                }
                if let active {
                    Divider()
                    Inspector(s:s,item:active).frame(width:292).id(active.id)
                }
            }.background(.white)
            Divider()
            HStack(spacing:10) {
                if chosen.isEmpty {
                    Image(systemName:"shield").foregroundStyle(Color.teal)
                    Text(!s.status.isEmpty ? s.status : !s.cleanupAvailable ? "Removal disabled. Check scan coverage." : "Review each file before moving it to the Trash.")
                        .font(.system(size:12)).foregroundStyle(Color.muted)
                } else {
                    Text("\(chosen.count) selected").fontWeight(.semibold)
                    Text(prettySize(chosen.compactMap { $0.size?.bytes }.reduce(0,+))).foregroundStyle(Color.muted)
                    Button("Clear") { s.selected.removeAll() }.buttonStyle(.plain).foregroundStyle(Color.teal)
                }
                Spacer()
                Button { s.panel = .review } label: { Label("Review selection",systemImage:"checklist") }
                    .buttonStyle(ActionStyle(primary:true,compact:true)).disabled(chosen.isEmpty || !s.cleanupAvailable)
            }.padding(.horizontal,23).frame(height:61)
        }
    }
    var querying: Bool { !s.query.isEmpty || s.showEligible }
    var subtext: String {
        switch section {
        case .candidates: "Possible leftovers. Locked items are for inspection only."
        case .high: "Exact matches for apps seen on earlier scans."
        case .review: "Unconfirmed matches. Inspect these before taking action."
        case .protected: "Installed apps, shared files and exclusions. Removal is blocked."
        case .ignored: "Paths you’ve hidden that are still on disk. Restore to show them again."
        }
    }
    var controls: some View {
        HStack(spacing:12) {
            HStack {
                Image(systemName:"magnifyingglass")
                TextField("Search name, path or reason",text:$s.query).textFieldStyle(.plain).foregroundStyle(Color.ink)
                if !s.query.isEmpty {
                    Button { s.query = "" } label: { Image(systemName:"xmark.circle.fill") }.buttonStyle(.plain)
                }
            }.padding(.horizontal,11).frame(height:33).background(Color.paper,in:RoundedRectangle(cornerRadius:8))
            Menu {
                Picker("Sort",selection:$s.sort) {
                    ForEach(SortChoice.allCases) { option in Text(option.rawValue).tag(option) }
                }
            } label: {
                Label(s.sort.rawValue,systemImage:"arrow.up.arrow.down").font(.system(size:12,weight:.medium))
            }.menuStyle(.borderlessButton).fixedSize()
        }.padding(.horizontal,19).frame(height:60).foregroundStyle(Color.muted)
    }

    func groupHeader(_ group: FindingGroup) -> some View {
        let eligible = group.rows.filter { $0.selectable && !s.archive.ignored.contains($0.id) }
        let allSelected = !eligible.isEmpty && eligible.allSatisfy { s.selected.contains($0.id) }
        return HStack(spacing:8) {
            VStack(alignment:.leading,spacing:1) {
                HStack(spacing:6) {
                    Text(group.title).font(.system(size:12,weight:.semibold)).foregroundStyle(Color.ink).lineLimit(1)
                    Text("\(group.rows.count) \(group.rows.count == 1 ? "item" : "items")")
                        .font(.system(size:11,weight:.medium)).foregroundStyle(Color.muted).monospacedDigit()
                }
                if let sub = group.subtitle {
                    Text(sub).font(.system(size:10,design:.monospaced)).foregroundStyle(Color.muted).lineLimit(1)
                }
            }
            Spacer(minLength:6)
            if group.rows.count > 1 && !eligible.isEmpty && s.cleanupAvailable {
                Button(allSelected ? "Clear group" : "Select eligible") {
                    s.toggleGroupSelection(group)
                }
                .buttonStyle(.plain)
                .font(.system(size:11,weight:.medium))
                .foregroundStyle(Color.teal)
            }
            Text(group.sizeDescription)
                .font(.system(size:11,weight:.semibold))
                .foregroundStyle(Color.muted)
                .monospacedDigit()
        }
        .padding(.horizontal,12).padding(.vertical,7)
        .background(Color.paper,in:RoundedRectangle(cornerRadius:8))
        .padding(.top,6)
    }

    func item(_ f:Finding, focused:Bool) -> some View {
        let enabled = f.selectable && section != .ignored && s.cleanupAvailable
        return HStack(spacing:11) {
            if enabled {
                Toggle("Select " + f.name,isOn:Binding(get:{s.selected.contains(f.id)},set:{_ in s.mark(f)}))
                    .labelsHidden().toggleStyle(.checkbox)
            } else {
                Image(systemName:"lock").font(.system(size:11)).foregroundStyle(Color.muted).frame(width:14)
                    .help("Inspection only")
            }
            Button { s.focused = f.id } label: {
                HStack(spacing:11) {
                    Tile(item:f)
                    VStack(alignment:.leading,spacing:5) {
                        Text(f.name).lineLimit(1).truncationMode(.middle).font(.system(size:13,weight:.semibold)).help(f.id)
                        HStack(spacing:5) {
                            Text(f.caption).foregroundStyle(Color.muted)
                            if section == .candidates || section == .ignored {
                                Text("·").foregroundStyle(Color.muted)
                                Text(f.verdict.bucket.rawValue).foregroundStyle(f.verdict.bucket.color)
                            }
                        }.font(.system(size:11,weight:.medium)).lineLimit(1)
                    }
                    Spacer(minLength:0)
                    Text(f.size?.description ?? "—").font(.system(size:12,weight:.medium)).foregroundStyle(Color.muted).monospacedDigit()
                }.frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
            }.buttonStyle(.plain)
        }.padding(.horizontal,12).frame(height:61)
            .background(focused ? Color(rgb:0xECF7F5) : .clear,in:RoundedRectangle(cornerRadius:10))
            .overlay(RoundedRectangle(cornerRadius:10).stroke(focused ? Color(rgb:0x9AD8D1) : .clear))
            .contextMenu {
                Button("Reveal in Finder") { s.reveal(f.id) }
                Button("Copy path") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(f.id,forType:.string) }
                Button(section == .ignored ? "Restore from ignored" : "Ignore path") { s.ignore(f.id) }
            }
    }
}

private struct Inspector: View {
    @ObservedObject var s: Store
    let item: Finding
    var body: some View {
        let ignored = s.archive.ignored.contains(item.id)
        let related = s.relatedFindings(for: item)
        ScrollView {
            VStack(alignment:.leading,spacing:16) {
                HStack {
                    Tile(item:item,large:true)
                    Spacer()
                    Tag(bucket:ignored ? .ignored : item.verdict.bucket)
                }
                Text(item.name).font(.system(size:17,weight:.semibold)).textSelection(.enabled).fixedSize(horizontal:false,vertical:true)
                VStack(alignment:.leading,spacing:7) {
                    Text("Why it’s here").font(.system(size:13,weight:.semibold))
                    Text(item.verdict.reason).font(.system(size:13)).lineSpacing(3).foregroundStyle(Color.muted)
                        .fixedSize(horizontal:false,vertical:true)
                    if item.size?.partial == true {
                        Text("Size is a lower bound. Desmond’s Cleanup could not check the entire folder, so removal is disabled.")
                            .foregroundStyle(Bucket.review.color).font(.caption)
                            .fixedSize(horizontal:false,vertical:true)
                    }
                    if item.verdict.bucket.candidate && item.effectiveModified > Date().addingTimeInterval(-7 * 86400) {
                        HStack(alignment:.top,spacing:7) {
                            Image(systemName:"exclamationmark.triangle")
                                .font(.system(size:11,weight:.semibold))
                                .padding(.top,1)
                            Text("Modified within the last 7 days — verify no active app or tool is using it.")
                                .font(.caption)
                                .fixedSize(horizontal:false,vertical:true)
                        }
                        .foregroundStyle(Bucket.review.color)
                        .padding(9)
                        .frame(maxWidth:.infinity,alignment:.leading)
                        .background(Bucket.review.color.opacity(0.08),in:RoundedRectangle(cornerRadius:8))
                    }
                }
                Divider()
                VStack(alignment:.leading,spacing:10) {
                    detail("Size",item.size?.description ?? "Not measured")
                    VStack(alignment:.leading,spacing:3) {
                        detail("Modified",item.effectiveModified.formatted(date:.abbreviated,time:.omitted))
                        if item.hasNewerContents {
                            Text("Folder contents updated more recently than the folder entry (\(item.stamp.modified.formatted(date:.abbreviated,time:.omitted))).")
                                .font(.system(size:11))
                                .foregroundStyle(Color.muted)
                                .fixedSize(horizontal:false,vertical:true)
                        }
                    }
                    if let lastSeen = item.verdict.lastSeen {
                        detail("Last seen",lastSeen.formatted(date:.abbreviated,time:.omitted))
                    }
                    detail("Location",item.location.label)
                }
                Text(item.shortPath).font(.system(size:11,design:.monospaced)).foregroundStyle(Color.muted)
                    .lineSpacing(2).textSelection(.enabled).fixedSize(horizontal:false,vertical:true)
                if !related.isEmpty {
                    let combinedBytes = (item.size?.bytes ?? 0) + related.compactMap { $0.size?.bytes }.reduce(0, +)
                    Divider()
                    VStack(alignment:.leading,spacing:8) {
                        HStack {
                            Text("Related items (\(related.count))").font(.system(size:12,weight:.semibold))
                            Spacer()
                            Text(prettySize(combinedBytes) + " total")
                                .font(.system(size:11,weight:.medium)).foregroundStyle(Color.muted).monospacedDigit()
                        }
                        ForEach(related.prefix(8)) { other in
                            Button { s.focusFinding(other) } label: {
                                HStack(spacing:8) {
                                    Image(systemName:other.icon)
                                        .font(.system(size:11,weight:.medium))
                                        .foregroundStyle(Color.teal)
                                        .frame(width:16)
                                    VStack(alignment:.leading,spacing:1) {
                                        Text(other.caption)
                                            .font(.system(size:11,weight:.semibold))
                                            .foregroundStyle(Color.ink)
                                            .lineLimit(1)
                                        Text(other.name)
                                            .font(.system(size:10,design:.monospaced))
                                            .foregroundStyle(Color.muted)
                                            .lineLimit(1).truncationMode(.middle)
                                    }
                                    Spacer(minLength:4)
                                    Text(other.size?.description ?? "—")
                                        .font(.system(size:11,weight:.medium))
                                        .foregroundStyle(Color.muted)
                                        .monospacedDigit()
                                }
                                .padding(.horizontal,8).padding(.vertical,6)
                                .background(Color.white,in:RoundedRectangle(cornerRadius:7))
                                .overlay(RoundedRectangle(cornerRadius:7).stroke(Color.rule,lineWidth:1))
                                .contentShape(Rectangle())
                            }.buttonStyle(.plain)
                        }
                        if related.count > 8 {
                            Text("+\(related.count - 8) more related items").font(.system(size:11)).foregroundStyle(Color.muted)
                        }
                    }
                }
                VStack(spacing:10) {
                    Button { s.reveal(item.id) } label: { Label("Reveal in Finder",systemImage:"folder").frame(maxWidth:.infinity) }.buttonStyle(ActionStyle(compact:true))
                    Button { s.ignore(item.id) } label: {
                        Label(ignored ? "Restore from ignored" : "Ignore this path",systemImage:ignored ? "arrow.uturn.backward" : "eye.slash")
                            .font(.system(size:12,weight:.medium)).frame(maxWidth:.infinity).frame(height:26).foregroundStyle(Color.teal)
                    }.buttonStyle(.plain)
                }
            }.padding(20).frame(maxWidth:.infinity,alignment:.leading)
        }.background(Color(rgb:0xFAFBFC))
    }
    func detail(_ key:String,_ value:String) -> some View {
        HStack { Text(key).foregroundStyle(Color.muted); Spacer(); Text(value).fontWeight(.medium).lineLimit(1) }
            .font(.system(size:12))
    }
}
