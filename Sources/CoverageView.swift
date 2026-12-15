import SwiftUI

private extension ScanStatus {
    var tint: Color {
        switch self {
        case .scanned: .teal
        case .missing: .muted
        case .skipped: Bucket.protected.color
        case .partial: Bucket.review.color
        case .failed, .denied: Color(rgb:0xA23C33)
        }
    }

    var symbol: String {
        switch self {
        case .scanned: "checkmark.circle"
        case .missing: "folder.badge.questionmark"
        case .skipped: "arrow.forward.to.line"
        case .partial: "circle.lefthalf.filled"
        case .failed: "exclamationmark.triangle"
        case .denied: "lock"
        }
    }

    var sortRank: Int {
        switch self {
        case .denied: 0
        case .failed: 1
        case .partial: 2
        case .skipped: 3
        case .missing: 4
        case .scanned: 5
        }
    }
}

struct CoverageView: View {
    let report: Report
    @StateObject private var viewState: CoverageState

    init(report: Report) {
        self.report = report
        _viewState = StateObject(wrappedValue: CoverageState(report: report))
    }

    var body: some View {
        let rows = viewState.visible
        let counts = viewState.currentCounts
        VStack(alignment:.leading,spacing:14) {
            HStack(spacing:0) {
                metric(report.visited,"Library folders opened")
                Divider().frame(height:34)
                metric(report.entriesChecked,"Entries checked")
                Divider().frame(height:34)
                metric(report.inventory.names.count,"App identifiers")
            }.padding(.vertical,12).background(Color.white,in:RoundedRectangle(cornerRadius:12))
            Picker("Report",selection:$viewState.tab) {
                Text("Library").tag(0)
                Text("App inventory").tag(1)
                Text("Issues (\(report.issues.count))").tag(2)
                Text("How it works").tag(3)
            }.pickerStyle(.segmented).labelsHidden()
                .onChange(of:viewState.tab) { viewState.status = nil; viewState.query = "" }
            if viewState.tab < 2 {
                HStack(spacing:12) {
                    HStack {
                        Image(systemName:"magnifyingglass").foregroundStyle(Color.muted)
                        TextField("Find a folder or status",text:$viewState.query).textFieldStyle(.plain)
                        if !viewState.query.isEmpty {
                            Button { viewState.query = "" } label: { Image(systemName:"xmark.circle.fill") }
                                .buttonStyle(.plain).foregroundStyle(Color.muted)
                        }
                    }.padding(.horizontal,11).frame(height:32).background(.white,in:RoundedRectangle(cornerRadius:8))
                    Picker("Filter by status",selection:$viewState.status) {
                        Text("All statuses (\(viewState.currentFolders.count))").tag(Optional<ScanStatus>.none)
                        ForEach(ScanStatus.allCases,id:\.self) { status in
                            let count = counts[status] ?? 0
                            Text("\(status.rawValue) (\(count))").tag(Optional(status)).disabled(count == 0)
                        }
                    }.labelsHidden().frame(width:172)
                }
                Text(viewState.tab == 0 ? "Missing folders and intentional skips don’t count as errors. Hidden entries are excluded." :
                        "These folders are checked for installed software. Some are also in the Library list.")
                    .font(.system(size:12)).foregroundStyle(Color.muted).fixedSize(horizontal:false,vertical:true)
            }
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment:.leading,spacing:0) {
                        Color.clear.frame(height:0).id("coverage-top")
                        if viewState.tab < 2 {
                            LazyVStack(alignment:.leading,spacing:12) {
                                if rows.isEmpty {
                                    Text("No folders match these filters.").foregroundStyle(Color.muted).padding(.vertical,24)
                                }
                                ForEach(Array(rows.enumerated()),id:\.offset) { _, row in
                                    HStack(alignment:.top,spacing:12) {
                                        Image(systemName:row.status.symbol).font(.system(size:16)).foregroundStyle(row.status.tint)
                                            .frame(width:19)
                                        VStack(alignment:.leading,spacing:5) {
                                            Text(row.shortPath).font(.system(size:12,weight:.medium,design:.monospaced))
                                                .textSelection(.enabled).fixedSize(horizontal:false,vertical:true)
                                            Text(row.detail).font(.system(size:12)).foregroundStyle(Color.muted)
                                                .textSelection(.enabled).fixedSize(horizontal:false,vertical:true)
                                        }
                                        Spacer(minLength:3)
                                        Text(row.status.rawValue).font(.system(size:11,weight:.semibold))
                                            .foregroundStyle(row.status.tint).padding(.horizontal,9).padding(.vertical,4)
                                            .background(row.status.tint.opacity(0.09),in:Capsule()).fixedSize()
                                    }
                                    Divider()
                                }
                            }
                        } else if viewState.tab == 2 {
                            LazyVStack(alignment:.leading,spacing:12) {
                                if report.issues.isEmpty {
                                    Label("No access errors or incomplete scans were reported.",systemImage:"checkmark.circle")
                                        .foregroundStyle(Color.teal).font(.headline)
                                }
                                if !report.inventory.gaps.isEmpty {
                                    Text("Some apps could not be identified. Cleanup is disabled until the inventory is complete.").font(.headline)
                                }
                                ForEach(Array(report.issues.enumerated()),id:\.offset) { _, text in
                                    Text(text).textSelection(.enabled).fixedSize(horizontal:false,vertical:true)
                                    Divider()
                                }
                            }
                        } else {
                            VStack(alignment:.leading,spacing:12) {
                                Text("What was checked").font(.headline)
                                Text("The scan checks visible entries in known folders. Hidden top-level items, offline drives and apps stored elsewhere can be missed. The recent-documents list is intentionally skipped.")
                                Text("Why an item is locked").font(.headline)
                                Text("High confidence requires an exact identifier from a prior scan in a low-risk location. Name-only matches, shared locations and ambiguous exclusions are for Finder review only. A browser helper registration can protect a whole folder.")
                                Text("How sizes work").font(.headline)
                                Text("Logical file sizes can differ from the space recovered. Protected and read-only folders may have no size. A ≥ sign marks a partial measurement. See Issues for paths that could not be fully checked.")
                            }
                        }
                    }.frame(maxWidth:.infinity,alignment:.leading).padding(.trailing,10).padding(.top,5)
                }
                .onChange(of:viewState.tab) { proxy.scrollTo("coverage-top",anchor:.top) }
                .onChange(of:viewState.status) { proxy.scrollTo("coverage-top",anchor:.top) }
            }
        }.frame(maxHeight:.infinity,alignment:.top)
    }

    private func metric(_ value: Int, _ title: String) -> some View {
        VStack(spacing:2) {
            Text(value.formatted()).font(.system(size:21,weight:.semibold,design:.rounded)).foregroundStyle(Color.teal)
            Text(title).font(.system(size:12)).foregroundStyle(Color.muted)
        }.frame(maxWidth:.infinity)
    }
}

private final class CoverageState: ObservableObject {
    let library: [CoverageRow]
    let inventory: [CoverageRow]
    let libraryCounts: [ScanStatus: Int]
    let inventoryCounts: [ScanStatus: Int]

    @Published var tab = 0 {
        didSet { if tab != oldValue { rebuild() } }
    }
    @Published var query = "" {
        didSet { if query != oldValue { rebuild() } }
    }
    @Published var status: ScanStatus? {
        didSet { if status != oldValue { rebuild() } }
    }
    private(set) var visible: [CoverageRow] = []

    init(report: Report) {
        library = Self.sort(report.coverage)
        inventory = Self.sort(report.inventory.coverage)
        libraryCounts = Self.countStatuses(report.coverage)
        inventoryCounts = Self.countStatuses(report.inventory.coverage)
        rebuild()
    }

    var currentFolders: [CoverageRow] { tab == 0 ? library : inventory }
    var currentCounts: [ScanStatus: Int] { tab == 0 ? libraryCounts : inventoryCounts }

    private static func sort(_ rows: [CoverageRow]) -> [CoverageRow] {
        rows.sorted { a, b in
            if a.status != b.status { return a.status.sortRank < b.status.sortRank }
            return a.shortPath.localizedStandardCompare(b.shortPath) == .orderedAscending
        }
    }

    private static func countStatuses(_ rows: [CoverageRow]) -> [ScanStatus: Int] {
        var counts = [ScanStatus: Int]()
        for row in rows { counts[row.status, default: 0] += 1 }
        return counts
    }

    private func rebuild() {
        guard tab < 2 else { visible = []; return }
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        visible = currentFolders.filter { row in
            (status == nil || row.status == status) &&
            (q.isEmpty || row.shortPath.localizedCaseInsensitiveContains(q) ||
             row.detail.localizedCaseInsensitiveContains(q) || row.status.rawValue.localizedCaseInsensitiveContains(q))
        }
    }
}
