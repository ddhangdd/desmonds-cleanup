import SwiftUI

@MainActor
final class MoveGuard {
    static let shared = MoveGuard()
    var active = false
}

enum SortChoice: String, CaseIterable, Identifiable {
    case size = "Largest first", name = "Name", date = "Oldest first"
    var id: Self { self }
}
enum Panel: String,Identifiable {
    case history, settings, review, coverage, about
    var id: Self { self }
}

@MainActor
final class Store: ObservableObject {
    @Published var archive: Archive {
        didSet {
            if archive.ignored != oldValue.ignored {
                scheduleCounts()
                scheduleVisible()
            }
        }
    }
    @Published var report: Report? {
        didSet {
            scheduleCounts()
            scheduleVisible()
        }
    }
    @Published var section: Bucket? {
        didSet {
            if section != oldValue { scheduleVisible() }
        }
    }
    @Published var query = "" {
        didSet {
            if query != oldValue { scheduleVisible() }
        }
    }
    @Published var sort = SortChoice.size {
        didSet {
            if sort != oldValue { scheduleVisible() }
        }
    }
    @Published var selected = Set<String>()
    @Published var focused: String?
    @Published var panel: Panel?
    @Published var progress = ""
    @Published var warning: String?
    @Published var moving = false {
        didSet { MoveGuard.shared.active = moving }
    }
    @Published var showEligible = false {
        didSet {
            if showEligible != oldValue { scheduleVisible() }
        }
    }
    @Published var groupByApp = false {
        didSet {
            if groupByApp != oldValue { scheduleVisible() }
        }
    }
    @Published var status = ""
    private var maySave = true {
        didSet {
            if maySave != oldValue {
                scheduleCounts()
                scheduleVisible()
            }
        }
    }
    private let previewOnly: Bool
    private var flag: StopFlag?
    private var scanHistory: [String:String] = [:]
    private var scanHistoryRecords: [String:HistoricalApp] = [:]
    private var scanScope: Scope?
    private(set) var bucketCounts: [Bucket: Int] = [:]
    private(set) var visibleRows: [Finding] = []
    private(set) var visibleGroups: [FindingGroup] = []
    private(set) var eligibleCount = 0
    private(set) var eligibleBytes: Int64 = 0
    private var batchDepth = 0
    private var needsCounts = false
    private var needsVisible = false

    var busy: Bool { !progress.isEmpty }
    var rows: [Finding] { report?.rows ?? [] }
    var chosen: [Finding] { selected.isEmpty ? [] : rows.filter { selected.contains($0.id) } }
    var scope: Scope { Scope(system:archive.system,includeData:archive.includeData,extraApps:archive.extraApps) }

    init(preview: Archive? = nil) {
        previewOnly = preview != nil
        if let preview { archive = preview; return }
        do { archive = try Archive.read() }
        catch {
            archive = Archive()
            warning = "Could not read local history. Changes will stay in memory to preserve the original file.\n" + error.localizedDescription
            maySave = false
        }
    }
    private func batch(_ work: () -> Void) {
        batchDepth += 1
        defer {
            batchDepth -= 1
            if batchDepth == 0 {
                if needsCounts { needsCounts = false; rebuildCounts() }
                if needsVisible { needsVisible = false; rebuildVisible() }
            }
        }
        work()
    }
    private func scheduleCounts() {
        if batchDepth > 0 { needsCounts = true } else { rebuildCounts() }
    }
    private func scheduleVisible() {
        if batchDepth > 0 { needsVisible = true } else { rebuildVisible() }
    }
    private func rebuildCounts() {
        var counts = [Bucket: Int]()
        var eligible = 0
        var bytes: Int64 = 0
        let ignored = archive.ignored
        let canClean = cleanupAvailable
        for row in rows {
            if ignored.contains(row.id) {
                counts[.ignored, default: 0] += 1
            } else if row.verdict.bucket.candidate {
                counts[.candidates, default: 0] += 1
                counts[row.verdict.bucket, default: 0] += 1
                if row.selectable && canClean {
                    eligible += 1
                    bytes += row.size?.bytes ?? 0
                }
            } else if row.verdict.bucket != .candidates {
                counts[row.verdict.bucket, default: 0] += 1
            }
        }
        bucketCounts = counts
        eligibleCount = eligible
        eligibleBytes = bytes
    }
    private func rebuildVisible() {
        guard let section else {
            visibleRows = []
            visibleGroups = []
            return
        }
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let canClean = cleanupAvailable
        visibleRows = list(section).filter {
            (!showEligible || ($0.selectable && section != .ignored && canClean)) &&
            (q.isEmpty || $0.id.localizedCaseInsensitiveContains(q) ||
             $0.verdict.reason.localizedCaseInsensitiveContains(q) ||
             ($0.verdict.groupLabel?.localizedCaseInsensitiveContains(q) ?? false))
        }.sorted {
            if sort == .size && $0.size?.bytes != $1.size?.bytes { return ($0.size?.bytes ?? -1) > ($1.size?.bytes ?? -1) }
            if sort == .date && $0.effectiveModified != $1.effectiveModified { return $0.effectiveModified < $1.effectiveModified }
            if $0.name == $1.name { return $0.id < $1.id }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
        var grouped = [String: [Finding]]()
        var order = [String]()
        for row in visibleRows {
            let key = row.verdict.groupKey ?? row.id
            if grouped[key] == nil { order.append(key) }
            grouped[key, default: []].append(row)
        }
        visibleGroups = order.compactMap { key -> FindingGroup? in
            guard let items = grouped[key], let first = items.first else { return nil }
            let title = items.compactMap { $0.verdict.groupLabel }.first(where: { !$0.isEmpty }) ?? first.name
            let subtitle: String?
            if let gkey = first.verdict.groupKey, !gkey.hasPrefix("name:"),
               gkey.caseInsensitiveCompare(title) != .orderedSame {
                subtitle = gkey
            } else {
                subtitle = nil
            }
            return FindingGroup(id: key, title: title, subtitle: subtitle, rows: items)
        }.sorted { a, b in
            if sort == .size && a.totalBytes != b.totalBytes { return a.totalBytes > b.totalBytes }
            if sort == .date && a.oldestModified != b.oldestModified { return a.oldestModified < b.oldestModified }
            if a.title == b.title { return a.id < b.id }
            return a.title.localizedStandardCompare(b.title) == .orderedAscending
        }
    }
    func save() {
        guard !previewOnly, maySave else { return }
        do { try archive.save() }
        catch { warning = "History could not be saved. " + error.localizedDescription }
    }
    func go(_ bucket: Bucket?) {
        batch {
            section = bucket
            query = ""
            showEligible = false
            focused = nil
        }
    }
    func matches(_ row: Finding, _ bucket: Bucket) -> Bool {
        if archive.ignored.contains(row.id) { return bucket == .ignored }
        if bucket == .candidates { return row.verdict.bucket.candidate }
        return bucket == row.verdict.bucket
    }
    func list(_ bucket: Bucket) -> [Finding] {
        rows.filter { matches($0,bucket) }
    }
    func count(_ bucket: Bucket) -> Int {
        bucketCounts[bucket] ?? 0
    }
    var visible: [Finding] { visibleRows }
    func ignore(_ id: String) {
        selected.remove(id)
        if archive.ignored.contains(id) { archive.ignored.remove(id) }
        else { archive.ignored.insert(id) }
        if focused == id { focused = nil }
        save()
    }
    func mark(_ row: Finding) {
        guard row.selectable, !archive.ignored.contains(row.id) else { return }
        if selected.contains(row.id) { selected.remove(row.id) }
        else { selected.insert(row.id) }
    }
    func toggleGroupSelection(_ group: FindingGroup) {
        guard cleanupAvailable else { return }
        let eligible = group.rows.filter { $0.selectable && !archive.ignored.contains($0.id) }
        guard !eligible.isEmpty else { return }
        let allSelected = eligible.allSatisfy { selected.contains($0.id) }
        if allSelected {
            for row in eligible { selected.remove(row.id) }
        } else {
            for row in eligible { selected.insert(row.id) }
        }
    }
    func relatedFindings(for item: Finding) -> [Finding] {
        guard let key = item.verdict.groupKey, !key.isEmpty else { return [] }
        let ignored = archive.ignored
        return rows.filter {
            $0.id != item.id && $0.verdict.groupKey == key && !ignored.contains($0.id)
        }.sorted {
            if ($0.size?.bytes ?? -1) != ($1.size?.bytes ?? -1) {
                return ($0.size?.bytes ?? -1) > ($1.size?.bytes ?? -1)
            }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }
    func focusFinding(_ target: Finding) {
        batch {
            if !visibleRows.contains(where: { $0.id == target.id }) {
                query = ""
                if showEligible && !target.selectable { showEligible = false }
                if archive.ignored.contains(target.id) {
                    section = .ignored
                } else if target.verdict.bucket.candidate {
                    if section != .candidates && section != target.verdict.bucket {
                        section = .candidates
                    }
                } else {
                    section = target.verdict.bucket
                }
            }
            focused = target.id
        }
    }
    func invalidate() {
        batch {
            selected = []
            report = nil
            go(nil)
        }
        save()
    }
    func chooseFolder() {
        let p = NSOpenPanel()
        p.title = "Include an application folder"
        p.prompt = "Include folder"
        p.canChooseDirectories = true
        p.canChooseFiles = false
        p.allowsMultipleSelection = false
        if p.runModal() == .OK, let path = p.url?.path, !archive.extraApps.contains(path) {
            archive.extraApps.append(path)
            invalidate()
        }
    }
    func cancel() { flag?.cancel() }

    private func worker(_ s: Scope, history: [String:String], historyRecords: [String:HistoricalApp]) -> Scanner {
        let newFlag = StopFlag()
        flag = newFlag
        return Scanner(scope: s, history: history, historyRecords: historyRecords, stop: newFlag) { [weak self] text in
            DispatchQueue.main.async { [weak self] in
                if self?.flag === newFlag { self?.progress = text }
            }
        }
    }
    func scan() {
        guard !busy else { return }
        status = ""
        progress = "Preparing scan…"
        let engine = worker(scope, history: archive.known, historyRecords: archive.appHistory)
        Task {
            defer { flag = nil; progress = "" }
            do {
                let next = try await Task.detached(priority: .userInitiated) { try engine.scan() }.value
                try engine.stop.check()
                scanScope = engine.scope
                scanHistory = engine.history
                scanHistoryRecords = engine.historyRecords
                batch {
                    selected = []
                    report = next
                    archive.record(next)
                    go(.candidates)
                }
                save()
            } catch is CancellationError {
                status = "Scan cancelled"
            } catch { warning = error.localizedDescription }
        }
    }
    func confirmMove() {
        guard !previewOnly, !busy, !chosen.isEmpty, let scope = scanScope, maySave else { return }
        let items = chosen
        let ignored = archive.ignored
        let engine = worker(scope, history: scanHistory, historyRecords: scanHistoryRecords)
        panel = nil
        moving = true
        progress = "Rechecking selection…"
        Task {
            defer { flag = nil; progress = ""; moving = false }
            do {
                let (moved, skipped) = try await Task.detached(priority: .userInitiated) {
                    try engine.moveToTrash(items, ignored: ignored)
                }.value
                let paths = Set(moved.map(\.source))
                batch {
                    archive.moves = Array((moved + archive.moves).prefix(200))
                    report?.rows.removeAll { paths.contains($0.id) }
                    selected.removeAll()
                    focused = nil
                }
                save()
                status = "\(moved.count) moved to Trash"
                if !skipped.isEmpty {
                    warning = "\(moved.count) moved. \(skipped.count) skipped. Please rescan.\n" + skipped.prefix(4).joined(separator: "\n")
                }
            } catch { warning = error.localizedDescription }
        }
    }
    var cleanupAvailable: Bool { maySave && report?.inventory.gaps.isEmpty == true }
    func reveal(_ path: String) {
        if (try? Stamp(path)) != nil { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath:path)]) }
        else { warning = "The item could not be located. It may have moved or may require permission." }
    }
    func canRestore(_ move: Move) -> Bool {
        guard let dest = move.destination, !dest.isEmpty else { return false }
        return (try? Stamp(dest)) != nil && (try? Stamp(move.source)) == nil
    }
    func revealTrash(_ move: Move) {
        guard let dest = move.destination, !dest.isEmpty, (try? Stamp(dest)) != nil else {
            warning = "This item is no longer in the Trash."
            return
        }
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: dest)])
    }
    func restore(_ move: Move) {
        guard !previewOnly, !busy else { return }
        do {
            let restored = try Scanner.restoreFromTrash(move, scope: scope)
            status = "Restored \(restored.lastPathComponent)"
        } catch {
            warning = error.localizedDescription
        }
    }
}
