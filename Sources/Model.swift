import Foundation
import Darwin

let fm = FileManager.default

enum Bucket: String, CaseIterable, Identifiable {
    case candidates = "All candidates", high = "High confidence", review = "Needs review", protected = "Protected", ignored = "Ignored"
    var id: Self { self }
    var candidate: Bool { self == .high || self == .review }
    var icon: String {
        switch self {
        case .candidates: "square.stack.3d.up"
        case .high: "checkmark.seal"
        case .review: "eye"
        case .protected: "lock.shield"
        case .ignored: "eye.slash"
        }
    }
}

struct Verdict {
    var bucket: Bucket
    var reason: String
    var allowTrash: Bool
    var unclaimedName: String?
    var groupKey: String?
    var groupLabel: String?
    var lastSeen: Date?
    init(_ bucket: Bucket, _ reason: String, allow: Bool = false,
         groupKey: String? = nil, groupLabel: String? = nil, lastSeen: Date? = nil) {
        self.bucket = bucket
        self.reason = reason
        self.allowTrash = allow && bucket.candidate
        self.groupKey = groupKey
        self.groupLabel = groupLabel
        self.lastSeen = lastSeen
    }
}

struct Stamp: Equatable {
    let device: dev_t, inode: ino_t, modified: Date, changed: Date, bytes: Int64
    let directory: Bool, regular: Bool, owner: uid_t
    let links: nlink_t
    init(_ path: String) throws {
        var info = stat()
        guard lstat(path, &info) == 0 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno), userInfo: [NSFilePathErrorKey:path])
        }
        device = info.st_dev
        inode = info.st_ino
        modified = Date(timeIntervalSince1970: Double(info.st_mtimespec.tv_sec) + Double(info.st_mtimespec.tv_nsec)/1e9)
        changed = Date(timeIntervalSince1970: Double(info.st_ctimespec.tv_sec) + Double(info.st_ctimespec.tv_nsec)/1e9)
        bytes = info.st_size
        directory = (info.st_mode & S_IFMT) == S_IFDIR
        regular = (info.st_mode & S_IFMT) == S_IFREG
        owner = info.st_uid
        links = info.st_nlink
    }
}

struct Measured: Equatable {
    var bytes: Int64 = 0
    var partial = false
    var failure: String?
    var count = 0
    var latest = Date.distantPast
    var description: String { (partial ? "≥ " : "") + prettySize(bytes) }
}

func prettySize(_ bytes: Int64) -> String {
    if bytes == 0 { return "0 B" }
    return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
}

struct Finding: Identifiable {
    let url: URL
    let location: Location
    let stamp: Stamp
    var verdict: Verdict
    var size: Measured?
    var id: String { url.path }
    var name: String { url.lastPathComponent }
    var shortPath: String { (id as NSString).abbreviatingWithTildeInPath }
    var selectable: Bool { verdict.allowTrash && size?.partial == false }
    var effectiveModified: Date { max(stamp.modified, size?.latest ?? .distantPast) }
    var hasNewerContents: Bool {
        guard let latest = size?.latest, latest > .distantPast else { return false }
        return latest.timeIntervalSince(stamp.modified) > 60
    }
    var caption: String {
        switch location.kind {
        case "Caches", "Application Support/Caches": "Cache"
        case "Preferences": "Preferences"
        case "Saved Application State": "Saved state"
        case "Application Support": "App support"
        case "Group Containers": "Shared container"
        default: location.label
        }
    }
    var icon: String {
        switch location.kind {
        case "Caches", "Application Support/Caches": "externaldrive"
        case "Preferences": "slider.horizontal.3"
        case "Saved Application State": "macwindow"
        case "WebKit", "HTTPStorages": "globe"
        case "Logs": "doc.text"
        case "Group Containers": "folder.badge.person.crop"
        case "Containers": "shippingbox"
        case "Application Support": "folder"
        default: stamp.directory ? "folder" : "doc"
        }
    }
}

struct FindingGroup: Identifiable {
    let id: String
    let title: String
    let subtitle: String?
    let rows: [Finding]
    var totalBytes: Int64 { rows.compactMap { $0.size?.bytes }.reduce(0, +) }
    var hasPartial: Bool { rows.contains { $0.size?.partial == true } }
    var sizeDescription: String {
        guard rows.contains(where: { $0.size != nil }) else { return "—" }
        return (hasPartial ? "≥ " : "") + prettySize(totalBytes)
    }
    var oldestModified: Date {
        rows.map(\.effectiveModified).min() ?? .distantFuture
    }
}

struct AppRecord {
    let bundleIdentifier: String
    let appName: String
    var entitlements: [String] = []
    var alternateNames: [String] = []
    var teamIdentifier: String? = nil
    var executableName: String? = nil
    var sourceRoot: String? = nil
}

struct HistoricalApp: Codable, Equatable {
    var bundleIdentifier: String
    var appName: String
    var previousNames: [String] = []
    var executableNames: [String] = []
    var teamIdentifier: String? = nil
    var sourceRoots: [String] = []
    var firstSeen: Date? = nil
    var lastSeen: Date? = nil

    enum CodingKeys: String, CodingKey {
        case bundleIdentifier, appName, previousNames, executableNames, teamIdentifier, sourceRoots, firstSeen, lastSeen
    }

    init(bundleIdentifier: String, appName: String, previousNames: [String] = [],
         executableNames: [String] = [], teamIdentifier: String? = nil,
         sourceRoots: [String] = [], firstSeen: Date? = nil, lastSeen: Date? = nil) {
        self.bundleIdentifier = bundleIdentifier
        self.appName = appName
        self.previousNames = previousNames
        self.executableNames = executableNames
        self.teamIdentifier = teamIdentifier
        self.sourceRoots = sourceRoots
        self.firstSeen = firstSeen
        self.lastSeen = lastSeen
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        bundleIdentifier = try c.decodeIfPresent(String.self, forKey: .bundleIdentifier) ?? ""
        appName = try c.decodeIfPresent(String.self, forKey: .appName) ?? ""
        previousNames = try c.decodeIfPresent([String].self, forKey: .previousNames) ?? []
        executableNames = try c.decodeIfPresent([String].self, forKey: .executableNames) ?? []
        teamIdentifier = try c.decodeIfPresent(String.self, forKey: .teamIdentifier)
        sourceRoots = try c.decodeIfPresent([String].self, forKey: .sourceRoots) ?? []
        firstSeen = try c.decodeIfPresent(Date.self, forKey: .firstSeen)
        lastSeen = try c.decodeIfPresent(Date.self, forKey: .lastSeen)
    }
}

struct Inventory {
    var coverage: [CoverageRow] = []
    var apps: [AppRecord] = []
    var gaps: [String] = []
    var names: [String:String] {
        Dictionary(apps.map { ($0.bundleIdentifier.lowercased(), $0.appName) }, uniquingKeysWith: { first, _ in first })
    }
}

struct Snapshot: Codable, Identifiable {
    var id = UUID()
    var date = Date()
    let count: Int
    let candidates: Int
    let missing: [String]
    let issues: Int

    enum CodingKeys: String, CodingKey {
        case id, date, count, candidates, missing, issues
    }

    init(id: UUID = UUID(), date: Date = Date(), count: Int, candidates: Int, missing: [String], issues: Int) {
        self.id = id
        self.date = date
        self.count = count
        self.candidates = candidates
        self.missing = missing
        self.issues = issues
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        date = try c.decodeIfPresent(Date.self, forKey: .date) ?? Date()
        count = try c.decodeIfPresent(Int.self, forKey: .count) ?? 0
        candidates = try c.decodeIfPresent(Int.self, forKey: .candidates) ?? 0
        missing = try c.decodeIfPresent([String].self, forKey: .missing) ?? []
        issues = try c.decodeIfPresent(Int.self, forKey: .issues) ?? 0
    }
}

struct Move: Codable, Identifiable {
    var id = UUID()
    var date = Date()
    let source: String
    let destination: String?

    enum CodingKeys: String, CodingKey {
        case id, date, source, destination
    }

    init(id: UUID = UUID(), date: Date = Date(), source: String, destination: String? = nil) {
        self.id = id
        self.date = date
        self.source = source
        self.destination = destination
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        date = try c.decodeIfPresent(Date.self, forKey: .date) ?? Date()
        source = try c.decodeIfPresent(String.self, forKey: .source) ?? ""
        destination = try c.decodeIfPresent(String.self, forKey: .destination)
    }
}

struct Archive: Codable {
    var known: [String:String] = [:]
    var previous: [String:String] = [:]
    var appHistory: [String:HistoricalApp] = [:]
    var ignored: Set<String> = []
    var scans: [Snapshot] = []
    var moves: [Move] = []
    var includeData = false
    var system = false
    var extraApps: [String] = []

    enum CodingKeys: String, CodingKey {
        case known, previous, appHistory, ignored, scans, moves, includeData, system, extraApps
    }

    init(known: [String:String] = [:], previous: [String:String] = [:],
         appHistory: [String:HistoricalApp] = [:], ignored: Set<String> = [],
         scans: [Snapshot] = [], moves: [Move] = [], includeData: Bool = false, system: Bool = false,
         extraApps: [String] = []) {
        self.known = known
        self.previous = previous
        self.appHistory = appHistory
        self.ignored = ignored
        self.scans = scans
        self.moves = moves
        self.includeData = includeData
        self.system = system
        self.extraApps = extraApps
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        known = try c.decodeIfPresent([String:String].self, forKey: .known) ?? [:]
        previous = try c.decodeIfPresent([String:String].self, forKey: .previous) ?? [:]
        appHistory = try c.decodeIfPresent([String:HistoricalApp].self, forKey: .appHistory) ?? [:]
        ignored = try c.decodeIfPresent(Set<String>.self, forKey: .ignored) ?? []
        scans = try c.decodeIfPresent([Snapshot].self, forKey: .scans) ?? []
        moves = try c.decodeIfPresent([Move].self, forKey: .moves) ?? []
        includeData = try c.decodeIfPresent(Bool.self, forKey: .includeData) ?? false
        system = try c.decodeIfPresent(Bool.self, forKey: .system) ?? false
        extraApps = try c.decodeIfPresent([String].self, forKey: .extraApps) ?? []
    }

    /// Remove an extra app folder while preserving history for apps discovered
    /// in standard locations (such as /Applications). Apps discovered solely in
    /// the removed folder — or legacy entries without recorded roots — are
    /// cleared so they cannot trigger false high-confidence results.
    mutating func removeExtraAppFolder(_ path: String) {
        let stdTarget = URL(fileURLWithPath: path).standardizedFileURL.path
        extraApps.removeAll {
            $0 == path || URL(fileURLWithPath: $0).standardizedFileURL.path == stdTarget
        }
        func belongsOnlyToRemoved(_ roots: [String]) -> Bool {
            guard !roots.isEmpty else { return true }
            return roots.allSatisfy { root in
                let std = URL(fileURLWithPath: root).standardizedFileURL.path
                return std == stdTarget || std.hasPrefix(stdTarget + "/")
            }
        }
        var removedKeys = Set<String>()
        for key in Set(known.keys).union(previous.keys).union(appHistory.keys) {
            if let entry = appHistory[key] {
                if belongsOnlyToRemoved(entry.sourceRoots) {
                    removedKeys.insert(key)
                } else {
                    var updated = entry
                    updated.sourceRoots.removeAll { root in
                        let std = URL(fileURLWithPath: root).standardizedFileURL.path
                        return std == stdTarget || std.hasPrefix(stdTarget + "/")
                    }
                    appHistory[key] = updated
                }
            } else {
                // Legacy v1.0-1.4 entry without provenance: clear conservatively.
                removedKeys.insert(key)
            }
        }
        for key in removedKeys {
            appHistory.removeValue(forKey: key)
            known.removeValue(forKey: key)
            previous.removeValue(forKey: key)
        }
    }

    mutating func record(_ report: Report) {
        let current = report.inventory.names
        let valid = report.inventory.gaps.isEmpty && !current.isEmpty
        let missing = valid ? previous.compactMap { current[$0.key] == nil ? $0.value : nil }.sorted() : []
        if valid {
            known.merge(current) { _, new in new }
            previous = current
            let seenAt = report.date
            var rootsByKey = [String: Set<String>]()
            var groupedApps = [String: [AppRecord]]()
            for app in report.inventory.apps {
                let key = app.bundleIdentifier.lowercased()
                groupedApps[key, default: []].append(app)
                if let root = app.sourceRoot, !root.isEmpty {
                    rootsByKey[key, default: []].insert(URL(fileURLWithPath: root).standardizedFileURL.path)
                }
            }
            for (key, records) in groupedApps {
                guard let primary = records.first(where: { $0.sourceRoot != nil }) ?? records.first else { continue }
                let existing = appHistory[key]
                var prevNames = existing?.previousNames ?? []
                func addName(_ candidate: String) {
                    let trimmed = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !trimmed.isEmpty, trimmed != primary.appName, !prevNames.contains(trimmed) else { return }
                    prevNames.append(trimmed)
                }
                if let oldName = existing?.appName, oldName != primary.appName {
                    addName(oldName)
                }
                var execNames = existing?.executableNames ?? []
                func addExec(_ candidate: String?) {
                    guard let raw = candidate?.trimmingCharacters(in: .whitespacesAndNewlines),
                          !raw.isEmpty, !execNames.contains(raw) else { return }
                    execNames.append(raw)
                }
                var team = existing?.teamIdentifier
                for rec in records {
                    addExec(rec.executableName)
                    if let t = rec.teamIdentifier, !t.isEmpty { team = t }
                    for alt in rec.alternateNames where alt != rec.executableName {
                        addName(alt)
                    }
                    if rec.appName != primary.appName {
                        addName(rec.appName)
                    }
                }
                let observedRoots = rootsByKey[key].map { Array($0).sorted() } ?? []
                let updatedRoots = observedRoots.isEmpty ? (existing?.sourceRoots ?? []) : observedRoots
                appHistory[key] = HistoricalApp(
                    bundleIdentifier: primary.bundleIdentifier,
                    appName: primary.appName,
                    previousNames: Array(prevNames.prefix(12)),
                    executableNames: Array(execNames.prefix(8)),
                    teamIdentifier: team,
                    sourceRoots: updatedRoots,
                    firstSeen: existing?.firstSeen ?? seenAt,
                    lastSeen: seenAt
                )
            }
        }
        scans.insert(Snapshot(count: current.count, candidates: report.rows.filter { $0.verdict.bucket.candidate }.count,
                              missing: missing, issues: report.issues.count), at: 0)
        scans = Array(scans.prefix(30))
    }
    // Retain the original on-disk identity across the 1.2 rename.
    static var file: URL {
        fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Remnants/History.json")
    }
    static func read(_ url: URL = file) throws -> Self {
        do { return try JSONDecoder().decode(Self.self, from: Data(contentsOf: url)) }
        catch let err as CocoaError where err.code == .fileReadNoSuchFile { return Self() }
    }
    func save(_ url: URL = file) throws {
        let dir = url.deletingLastPathComponent()
        try fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        guard try Stamp(dir.path).directory else { throw ScanFailure("History folder is a link.") }
        try JSONEncoder().encode(self).write(to: url, options: .atomic)
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}

struct Report {
    var rows: [Finding] = []
    var inventory = Inventory()
    var issues: [String] = []
    var visited = 0
    var entriesChecked = 0
    var coverage: [CoverageRow] = []
    var date = Date()
}

struct ScanFailure: LocalizedError {
    let message: String
    init(_ s: String) { message = s }
    var errorDescription: String? { message }
}

final class StopFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var stopped = false
    func cancel() { lock.withLock { stopped = true } }
    func check() throws { if lock.withLock({ stopped }) { throw CancellationError() } }
}
