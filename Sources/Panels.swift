import SwiftUI

struct PanelView: View {
    @ObservedObject var s: Store
    let panel: Panel
    @StateObject private var local: PanelState

    init(s: Store, panel: Panel, initialTab: Int = 0) {
        self.s = s
        self.panel = panel
        _local = StateObject(wrappedValue: PanelState(tab: initialTab))
    }

    var title: String {
        switch panel {
        case .about: "About Desmond’s Cleanup"
        case .history: "History"
        case .settings: "Scan settings"
        case .coverage: "Scan coverage"
        case .review: "Review selection"
        }
    }
    var body: some View {
        VStack(alignment:.leading,spacing:16) {
            Text(title).font(.system(size:22,weight:.bold))
            Divider()
            if panel == .history {
                Picker("",selection:$local.tab) {
                    Text("Scans").tag(0); Text("Trash log").tag(1); Text("Ignored paths").tag(2)
                }.labelsHidden().pickerStyle(.segmented)
            }
            if panel == .coverage, let report = s.report {
                CoverageView(report:report)
            } else {
            ScrollView {
                VStack(alignment:.leading,spacing:15) {
                    switch panel {
                    case .settings: settings
                    case .history: history
                    case .coverage: EmptyView()
                    case .review: review
                    case .about: about
                    }
                }.frame(maxWidth:.infinity,alignment:.leading).padding(.trailing,10).padding(.vertical,3)
            }
            }
            if panel == .review {
                Toggle("I checked these paths and want to move these items to the Trash.",isOn:$local.confirmed).toggleStyle(.checkbox)
            }
            Divider()
            HStack {
                if panel == .coverage, let report = s.report {
                    Button {
                        NSPasteboard.general.clearContents()
                        local.copied = NSPasteboard.general.setString(report.textReport,forType:.string)
                    } label: {
                        Label(local.copied ? "Report copied" : "Copy report",systemImage:local.copied ? "checkmark" : "doc.on.doc")
                    }.buttonStyle(.plain).foregroundStyle(Color.teal)
                    .help("Copies the coverage report, including local paths, to the clipboard")
                }
                if panel == .settings {
                    Button("About & credits") { s.panel = .about }.buttonStyle(.plain).foregroundStyle(Color.teal)
                }
                Spacer()
                Button(panel == .review ? "Cancel" : "Done") { s.panel = nil }
                    .buttonStyle(ActionStyle(primary:panel != .review,compact:true)).keyboardShortcut(.cancelAction)
                if panel == .review {
                    Button("Move to Trash") { s.confirmMove() }.buttonStyle(ActionStyle(danger:true,compact:true))
                        .disabled(!local.confirmed || s.chosen.isEmpty)
                }
            }
        }.padding(26).frame(width: panel == .coverage ? 665 : 568,height: panel == .coverage ? 584 : 546).background(Color.paper).foregroundStyle(Color.ink)
            .preferredColorScheme(.light).tint(Color.teal)
            .alert("Clear local history?",isPresented:$local.forget) {
                Button("Cancel",role:.cancel) {}
                Button("Clear history",role:.destructive) {
                    s.archive.scans = []; s.archive.moves = []; s.archive.known = [:]; s.archive.previous = [:]; s.archive.appHistory = [:]
                    s.invalidate()
                }
            } message: { Text("This removes prior app identifiers, scan records and the Trash log. Your ignored paths, settings and files will stay in place.") }
            .alert("Remove app folder?",isPresented:Binding(get:{local.pendingRemoveAppFolder != nil},set:{if !$0 {local.pendingRemoveAppFolder = nil}}),presenting:local.pendingRemoveAppFolder) { path in
                Button("Cancel",role:.cancel) { local.pendingRemoveAppFolder = nil }
                Button("Remove folder",role:.destructive) {
                    s.archive.removeExtraAppFolder(path)
                    local.pendingRemoveAppFolder = nil
                    s.invalidate()
                }
            } message: { path in
                Text("Apps discovered only in “\((path as NSString).abbreviatingWithTildeInPath)” will be removed from scan history to avoid false high-confidence results. Apps in standard folders stay in your baseline. Run a new scan afterward.")
            }
            .alert("Restore from Trash?",isPresented:Binding(get:{local.pendingRestore != nil},set:{if !$0 {local.pendingRestore = nil}}),presenting:local.pendingRestore) { move in
                Button("Cancel",role:.cancel) { local.pendingRestore = nil }
                Button("Restore") {
                    local.pendingRestore = nil
                    s.restore(move)
                }
            } message: { move in
                let src = (move.source as NSString).abbreviatingWithTildeInPath
                let dst = ((move.destination ?? "") as NSString).abbreviatingWithTildeInPath
                Text("Move this item back to its original location?\n\nTrash:\n\(dst)\n\nOriginal location:\n\(src)")
            }
            .alert("Desmond’s Cleanup",isPresented:Binding(get:{s.warning != nil},set:{if !$0 {s.warning = nil}})) {
                Button("OK") { s.warning = nil }
            } message: { Text(s.warning ?? "") }
    }

    @ViewBuilder var settings: some View {
        Text("Folders to scan").font(.headline)
        note("Desmond’s Cleanup checks 21 Library locations, including app support, extensions and diagnostic reports. Recent-document lists stay excluded.")
        Toggle("Also check shared and system folders",isOn:Binding(get:{s.archive.system},set:{v in s.archive.system = v; s.invalidate()}))
            .toggleStyle(.switch)
        note("The 13 additional locations are read-only. Scan coverage lists each skipped or inaccessible folder. The app does not request Full Disk Access.")
        Divider()
        Toggle("Allow selection of app data",isOn:Binding(get:{s.archive.includeData},set:{v in s.archive.includeData = v; s.invalidate()}))
            .toggleStyle(.switch)
        note("Off by default. Turn on to review unmatched app identifiers in preferences, app support, containers and web storage for removal. These may contain personal files. Shared and protected items remain locked.")
        Divider()
        Text("Additional app folders").font(.headline)
        note("Desmond’s Cleanup checks standard app folders, helpers, extensions and running apps. Include a folder if you keep apps elsewhere, such as an external drive. Connect that drive before scanning.")
        ForEach(s.archive.extraApps,id:\.self) { path in
            HStack {
                Text(path).font(.caption)
                Spacer()
                Button("Remove") { local.pendingRemoveAppFolder = path }
            }
        }
        Button("Add app folder…") { s.chooseFolder() }.buttonStyle(ActionStyle(compact:true))
        note("Changing the scan scope clears current results and selections. Run a new scan to apply it. Removing an extra app folder forgets only apps discovered in that folder.")
        Divider()
        Text("Local storage").font(.headline)
        note("Scan history, settings, ignored paths and the Trash log stay on this Mac. The app keeps the original data folder so your previous scans are available.")
        Button("Clear scan history and Trash log…") { local.forget = true }.buttonStyle(ActionStyle(compact:true))
    }

    @ViewBuilder var history: some View {
        if local.tab == 0 {
            note("The first complete scan establishes a baseline. An app missing later might have moved or be on an unplugged drive.")
            if s.archive.scans.isEmpty { Text("No completed scans yet.").font(.headline) }
            ForEach(s.archive.scans) { record in
                Divider()
                Text(record.date.formatted(date:.abbreviated,time:.shortened)).font(.headline)
                note("\(record.count) app identifiers  ·  \(record.candidates) candidates  ·  \(record.issues) issues")
                if !record.missing.isEmpty { note("No longer seen in app folders or running processes\n" + record.missing.joined(separator:", ")) }
            }
        } else if local.tab == 1 {
            note("Items still in the Trash can be revealed in Finder or restored to their original folder if the path is still free. Emptying the Trash removes recovery options.")
            if s.archive.moves.isEmpty { Text("Nothing moved to the Trash yet.").font(.headline) }
            ForEach(s.archive.moves) { move in
                let dest = move.destination.flatMap { $0.isEmpty ? nil : $0 }
                let restorable = s.canRestore(move)
                let inTrash = restorable || (dest.map { (try? Stamp($0)) != nil } ?? false)
                let atSource = !restorable && ((try? Stamp(move.source)) != nil)
                Divider()
                VStack(alignment:.leading,spacing:6) {
                    HStack(alignment:.center,spacing:8) {
                        Text(move.date.formatted(date:.abbreviated,time:.shortened)).font(.headline)
                        Spacer(minLength:8)
                        if restorable {
                            Button("Reveal in Trash") { s.revealTrash(move) }
                                .buttonStyle(ActionStyle(compact:true))
                            Button("Restore…") { local.pendingRestore = move }
                                .buttonStyle(ActionStyle(primary:true,compact:true))
                                .disabled(s.busy)
                        } else if dest != nil && atSource && !inTrash {
                            mutedBadge("In original location",symbol:"checkmark.circle")
                        } else if dest != nil && !inTrash {
                            mutedBadge("No longer in Trash",symbol:"trash.slash")
                        } else if dest != nil && inTrash && atSource {
                            Button("Reveal in Trash") { s.revealTrash(move) }
                                .buttonStyle(ActionStyle(compact:true))
                            mutedBadge("Original path exists",symbol:"exclamationmark.circle")
                        }
                    }
                    Text(move.source).font(.system(size:12,design:.monospaced)).textSelection(.enabled)
                        .fixedSize(horizontal:false,vertical:true)
                    if let dest {
                        Text("Trash: \(dest)").font(.system(size:11,design:.monospaced)).foregroundStyle(Color.muted)
                            .textSelection(.enabled).fixedSize(horizontal:false,vertical:true)
                    }
                }
            }
        } else {
            note("Ignored paths are hidden from future candidate lists. Restoring a path changes only your filter.")
            if s.archive.ignored.isEmpty { Text("No paths ignored.").font(.headline) }
            ForEach(s.archive.ignored.sorted(),id:\.self) { path in
                Divider()
                HStack {
                    Text(path).font(.system(size:12,design:.monospaced)).textSelection(.enabled)
                    Spacer()
                    Button("Restore") { s.ignore(path) }.buttonStyle(ActionStyle(compact:true))
                }
            }
        }
    }

    @ViewBuilder var review: some View {
        let total = s.chosen.compactMap { $0.size?.bytes }.reduce(0,+)
        Text("\(s.chosen.count) selected  ·  \(prettySize(total))").font(.headline)
        note("Check that you no longer need each item. Selecting a folder includes all its contents. Desmond’s Cleanup rechecks ownership and sends only eligible items to the Trash. It never empties it.")
        if s.chosen.contains(where: { !$0.location.disposable }) {
            Label("App data selected. Check for saved documents, accounts and settings first.",systemImage:"exclamationmark.triangle")
                .foregroundStyle(Bucket.review.color).font(.headline)
        }
        ForEach(s.chosen) { row in
            Divider()
            HStack {
                Text(row.name).font(.headline)
                Spacer()
                Button("Deselect") { s.mark(row); local.confirmed = false }
            }
            Text(row.shortPath).font(.system(size:12,design:.monospaced)).textSelection(.enabled)
            note(row.verdict.reason)
            Button("Reveal in Finder") { s.reveal(row.id) }.buttonStyle(.plain).foregroundStyle(Color.teal)
        }
    }

    @ViewBuilder var about: some View {
        Art(icon:true).frame(width:76,height:76)
        Text("Desmond’s Cleanup " + (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")).font(.headline)
        note("An independent, local utility for finding data from removed Mac apps. Review all results before cleanup.")
        note("Orphan detection adapted from Pearcleaner by Alin Lupascu (alienator88). The modified scanner, matching rules and locations are covered by Apache 2.0 with the Commons Clause. See the complete terms below.")
        ForEach(["Credits","Pearcleaner-LICENSE"],id:\.self) { name in
            if let u = Bundle.main.url(forResource:name,withExtension:"txt"), let contents = try? String(contentsOf:u,encoding:.utf8) {
                Text(contents).font(.system(size:11,design:.monospaced)).textSelection(.enabled)
            }
        }
    }
    func note(_ text:String) -> some View {
        Text(text).font(.system(size:13)).lineSpacing(3).foregroundStyle(Color.muted).fixedSize(horizontal:false,vertical:true)
    }
    private func mutedBadge(_ text: String, symbol: String) -> some View {
        Label(text,systemImage:symbol)
            .font(.system(size:11,weight:.semibold))
            .foregroundStyle(Color.muted)
            .padding(.horizontal,9).padding(.vertical,4)
            .background(Color.muted.opacity(0.10),in:Capsule())
            .fixedSize()
    }
}

private final class PanelState: ObservableObject {
    @Published var tab: Int
    @Published var copied = false
    @Published var forget = false
    @Published var confirmed = false
    @Published var pendingRemoveAppFolder: String?
    @Published var pendingRestore: Move?

    init(tab: Int = 0) {
        self.tab = tab
    }
}
