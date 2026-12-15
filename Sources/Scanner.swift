import Foundation

struct Scanner {
    var scope: Scope
    var history: [String:String]
    var historyRecords: [String:HistoricalApp] = [:]
    var stop = StopFlag()
    var progress: (String) -> Void = { _ in }

    private func trusted(_ location: Location) -> Bool {
        Self.trusted(location, scope: scope)
    }

    private static func trusted(_ location: Location, scope: Scope) -> Bool {
        let root = location.personal ? scope.homeURL : scope.systemRoot
        let resolved = root.resolvingSymlinksInPath().standardizedFileURL
        let expected = resolved.appendingPathComponent(location.personal ? "Library/" + location.kind : String(location.kind.dropFirst()))
        return location.url.resolvingSymlinksInPath().standardizedFileURL.path == expected.standardizedFileURL.path
    }

    // Only count ordinary files. Do not traverse symbolic links, packages on other
    // volumes, unreadable trees or very large directories indefinitely.
    private func measure(_ url: URL, _ stamp: Stamp, hosts: inout NativeMessagingHosts, limit: Int) throws -> Measured {
        guard stamp.directory else { return Measured(bytes: stamp.bytes, count: 1, latest: stamp.modified) }
        hosts.probeStandardLocations(under: url, rootDevice: stamp.device)
        var failure: String?
        var total = Measured()
        guard let tree = fm.enumerator(at: url, includingPropertiesForKeys: [],
                                       options: [], errorHandler: { child, error in
            failure = child.path + " — " + error.localizedDescription
            return false
        }) else {
            return Measured(partial: true, failure: url.path + " — enumeration unavailable")
        }
        while let child = tree.nextObject() as? URL {
            try stop.check()
            if total.count >= limit || tree.level > 48 {
                failure = child.path + " — folder measurement limit reached"
                break
            }
            let item: Stamp
            do { item = try Stamp(child.path) }
            catch { failure = child.path + " — " + error.localizedDescription; break }
            guard item.device == stamp.device else {
                failure = child.path + " — different volume"
                break
            }
            hosts.observe(child, stamp: item)
            total.count += 1
            if item.directory || item.regular {
                total.latest = max(total.latest, item.modified)
                if item.regular { total.bytes += item.bytes }
            } else {
                tree.skipDescendants()
            }
        }
        total.partial = failure != nil
        total.failure = failure
        return total
    }

    /// Use the same content checks during the scan and before every Trash move.
    func inspect(_ url: URL, location: Location, matcher: ReversePathsSearcher, limit: Int = 12000, corroboration: ReversePathsSearcher.Corroboration? = nil) throws -> Finding {
        let stamp = try Stamp(url.path)
        let verdict = matcher.evaluate(url, location: location, stamp: stamp)
        var finding = Finding(url: url, location: location, stamp: stamp, verdict: verdict)
        if let corr = corroboration, verdict.unclaimedName != nil {
            finding.verdict = Verdict(.review, corr.reason + " This is name evidence only. Inspect in Finder before deciding what to keep.",
                                      groupKey: corr.groupKey, groupLabel: corr.groupLabel, lastSeen: corr.lastSeen)
        }
        if finding.verdict.bucket.candidate && location.permitsReview {
            var hosts = NativeMessagingHosts()
            finding.size = try measure(url, stamp, hosts: &hosts, limit: limit)
            if var protection = hosts.verdict {
                protection.groupKey = finding.verdict.groupKey
                protection.groupLabel = finding.verdict.groupLabel
                protection.lastSeen = finding.verdict.lastSeen
                finding.verdict = protection
            }
        } else {
            if location.launchAudit && stamp.regular && stamp.links == 1 && url.pathExtension.lowercased() == "plist" {
                switch LaunchItems.inspect(url, stamp: stamp) {
                case .live(let executable, _):
                    if finding.verdict.bucket != .protected || finding.verdict.reason == ReversePathsSearcher.unmatchedReadOnlyReason {
                        finding.verdict = Verdict(.protected, "This launch item points to the installed executable “\(executable)”.")
                    }
                case .missing(let path, let label):
                    let labelProtected = label.map { matcher.launchLabelProtected($0) } ?? false
                    if !labelProtected {
                        let baseName = ReversePathsSearcher.baseID(url.lastPathComponent)
                        let launchKey: String
                        let launchLabel: String
                        if let label, ReversePathsSearcher.isIdentifier(ReversePathsSearcher.baseID(label)) {
                            launchLabel = ReversePathsSearcher.baseID(label)
                            launchKey = launchLabel.lowercased()
                        } else {
                            launchLabel = baseName
                            launchKey = baseName.lowercased()
                        }
                        if finding.verdict.bucket == .protected && finding.verdict.reason == ReversePathsSearcher.unmatchedReadOnlyReason {
                            finding.verdict = Verdict(.review, "This launch item points to a missing executable (\(path)). Inspect in Finder only.",
                                                      groupKey: launchKey, groupLabel: launchLabel)
                        } else if finding.verdict.bucket == .review {
                            finding.verdict = Verdict(.review, finding.verdict.reason + " Its referenced executable (\(path)) is missing.",
                                                      groupKey: finding.verdict.groupKey ?? launchKey,
                                                      groupLabel: finding.verdict.groupLabel ?? launchLabel,
                                                      lastSeen: finding.verdict.lastSeen)
                        }
                    }
                case .unverified:
                    break
                }
            }
            if stamp.regular {
                finding.size = Measured(bytes: stamp.bytes, count: 1, latest: stamp.modified)
            }
        }
        return finding
    }

    func scan() throws -> Report {
        progress("Checking installed apps and extensions…")
        let inventory = try AppInventory(scope: scope,stop: stop).collect()
        let matcher = ReversePathsSearcher(inventory: inventory, history: history, historyRecords: historyRecords, live: scope.live, includeData: scope.includeData, homeURL: scope.homeURL)
        var report = Report(inventory: inventory, issues: inventory.gaps)
        // Never probe deliberately excluded roots, even for existence.
        let recent = scope.homeURL.appendingPathComponent("Library/Application Support/com.apple.sharedfilelist/com.apple.LSSharedFileList.ApplicationRecentDocuments")
        report.coverage.append(CoverageRow(recent.path,.skipped,"Apple manages recent documents. Excluded by design."))
        var partial = [String:[String]]()
        for location in scope.allLocations {
            try stop.check()
            let path = location.url.path
            if !location.personal && !scope.system {
                report.coverage.append(CoverageRow(path,.skipped,"Shared and system scanning is off."))
                continue
            }
            progress("Checking " + location.label + "…")
            let children: [URL]
            do {
                let root = try Stamp(path)
                guard root.directory && trusted(location) else {
                    let reason = "Not a regular folder, or the folder is redirected."
                    report.coverage.append(CoverageRow(path,.skipped,reason))
                    report.issues.append(path + " — " + reason)
                    continue
                }
                children = try fm.contentsOfDirectory(at:location.url,includingPropertiesForKeys:[],options:[.skipsHiddenFiles])
            } catch {
                let coverage = CoverageRow(path:path,error:error)
                report.coverage.append(coverage)
                if coverage.status != .missing { report.issues.append(path + " — " + coverage.detail) }
                continue
            }
            report.visited += 1
            let initial = report.rows.count
            var skipped = 0
            for url in children {
                try stop.check()
                // An Apple-managed system cache can never be a selectable
                // target. Record its name without requesting item metadata.
                if location.kind == "/Library/Caches" && url.lastPathComponent.lowercased().hasPrefix("com.apple.") {
                    report.coverage.append(CoverageRow(url.path,.skipped,"Apple system cache. Excluded before inspection."))
                    skipped += 1
                    continue
                }
                do {
                    let finding = try inspect(url, location: location, matcher: matcher)
                    if let failure = finding.size?.failure { partial[path,default:[]].append(failure) }
                    report.rows.append(finding)
                } catch is CancellationError { throw CancellationError() }
                catch {
                    report.coverage.append(CoverageRow(path:url.path,error:error))
                    partial[path,default:[]].append(url.path + " — " + error.localizedDescription)
                }
            }
            let n = report.rows.count - initial
            let mode = location.permitsReview ? "" : " · read-only"
            let omissions = skipped > 0 ? " · \(skipped) skipped" : ""
            report.coverage.append(CoverageRow(path,.scanned,"\(n) \(n == 1 ? "entry" : "entries") checked" + omissions + mode))
        }
        try stop.check()
        progress("Comparing unmatched names across folders…")
        for (index, evidence) in ReversePathsSearcher.matchedNames(report.rows) {
            try stop.check()
            let old = report.rows[index]
            let path = old.location.url.path
            do {
                let updated = try inspect(old.url,location:old.location,matcher:matcher,corroboration:evidence)
                guard old.stamp == updated.stamp && !updated.selectable else {
                    partial[path, default:[]].append(old.id + " — changed during scan")
                    continue
                }
                report.rows[index] = updated
                if let failure = updated.size?.failure { partial[path,default:[]].append(failure) }
            } catch is CancellationError { throw CancellationError() }
            catch { partial[path,default:[]].append(old.id + " — " + error.localizedDescription) }
        }
        for i in report.coverage.indices {
            let row = report.coverage[i]
            if let errors = partial[row.path] {
                report.coverage[i] = CoverageRow(row.path,.partial,row.detail + " · \(errors.count) incomplete")
                report.issues.append(contentsOf:errors)
            }
        }
        try stop.check()
        report.entriesChecked = report.rows.count
        report.date = Date()
        return report
    }

    /// Rebuild the inventory, do not trust a UI-supplied path, and recheck the
    /// identity, classification, and measured contents before asking macOS to trash.
    func moveToTrash(_ selection: [Finding], ignored: Set<String>,
                     mover: (URL) throws -> String? = Scanner.trash) throws -> ([Move],[String]) {
        progress("Checking installed apps again…")
        let inventory = try AppInventory(scope: scope,stop: stop).collect()
        guard inventory.gaps.isEmpty, !inventory.apps.isEmpty else {
            throw ScanFailure("The app inventory is incomplete. Nothing was moved. Rescan after checking app folders.")
        }
        let matcher = ReversePathsSearcher(inventory: inventory, history: history, historyRecords: historyRecords, live: scope.live, includeData: scope.includeData, homeURL: scope.homeURL)
        var moved = [Move]()
        var skipped = [String]()
        for item in selection {
            do {
                guard item.selectable, !ignored.contains(item.id),
                      let location = scope.locations.first(where: { $0 == item.location }),
                      location.permitsReview, trusted(location),
                      item.url.deletingLastPathComponent().standardizedFileURL.path == location.url.path,
                      item.url.path == item.url.standardizedFileURL.path,
                      item.url.resolvingSymlinksInPath().path == item.url.path,
                      try Stamp(item.id) == item.stamp else {
                    throw ScanFailure("The item or location changed or is protected.")
                }
                let check = try inspect(item.url, location: location, matcher: matcher)
                guard check.selectable, check.verdict.bucket == item.verdict.bucket,
                      check.stamp == item.stamp, check.size == item.size,
                      try Stamp(item.id) == item.stamp, trusted(location) else {
                    throw ScanFailure("Contents or app ownership changed. Rescan to review.")
                }
                let destination = try mover(item.url)
                moved.append(Move(source: item.id, destination: destination))
            } catch {
                skipped.append(item.name + " — " + error.localizedDescription)
            }
        }
        return (moved,skipped)
    }

    private static func trash(_ url: URL) throws -> String? {
        var result: NSURL?
        try fm.trashItem(at: url, resultingItemURL: &result)
        return result?.path
    }

    /// Safely move an item recorded in the Trash log back to its original
    /// trusted personal Library location without ever overwriting existing files.
    static func restoreFromTrash(_ move: Move, scope: Scope) throws -> URL {
        guard let destPath = move.destination, !destPath.isEmpty else {
            throw ScanFailure("No Trash location was recorded for this item.")
        }
        let destURL = URL(fileURLWithPath: destPath)
        guard !destPath.contains("\0"),
              !destPath.split(separator: "/").contains(".."),
              destPath == destURL.standardizedFileURL.path else {
            throw ScanFailure("The recorded Trash path is not valid.")
        }
        guard let destStamp = try? Stamp(destPath), destStamp.directory || destStamp.regular else {
            throw ScanFailure("The item is no longer in the Trash.")
        }

        let srcPath = move.source
        let srcURL = URL(fileURLWithPath: srcPath)
        guard !srcPath.isEmpty,
              !srcPath.contains("\0"),
              !srcPath.split(separator: "/").contains(".."),
              srcPath == srcURL.standardizedFileURL.path,
              !srcURL.lastPathComponent.hasPrefix(".") else {
            throw ScanFailure("The original path is not valid.")
        }
        guard (try? Stamp(srcPath)) == nil else {
            throw ScanFailure("An item already exists at the original path.")
        }

        let parentPath = srcURL.deletingLastPathComponent().standardizedFileURL.path
        guard let location = scope.allLocations.first(where: { $0.url.standardizedFileURL.path == parentPath }),
              location.permitsReview,
              let parentStamp = try? Stamp(location.url.path), parentStamp.directory,
              Self.trusted(location, scope: scope) else {
            throw ScanFailure("The original folder is not a trusted cleanup location.")
        }

        var allowedTrash: [(raw: String, resolved: String)] = []
        let homeTrash = scope.homeURL.appendingPathComponent(".Trash").standardizedFileURL
        let expectedHomeTrash = scope.homeURL.resolvingSymlinksInPath().standardizedFileURL
            .appendingPathComponent(".Trash").standardizedFileURL.path
        if let trashStamp = try? Stamp(homeTrash.path), trashStamp.directory,
           homeTrash.resolvingSymlinksInPath().standardizedFileURL.path == expectedHomeTrash {
            allowedTrash.append((raw: homeTrash.path, resolved: expectedHomeTrash))
        }
        if scope.live,
           let sysTrash = try? fm.url(for: .trashDirectory, in: .userDomainMask, appropriateFor: srcURL, create: false).standardizedFileURL,
           let sysStamp = try? Stamp(sysTrash.path), sysStamp.directory {
            allowedTrash.append((raw: sysTrash.path, resolved: sysTrash.resolvingSymlinksInPath().standardizedFileURL.path))
        }

        let destParent = destURL.deletingLastPathComponent().standardizedFileURL.path
        let destParentResolved = destURL.deletingLastPathComponent().resolvingSymlinksInPath().standardizedFileURL.path
        let inTrash = allowedTrash.contains { trash in
            let rawMatch = destParent == trash.raw || destParent.hasPrefix(trash.raw + "/") ||
                           destParent == trash.resolved || destParent.hasPrefix(trash.resolved + "/")
            let resolvedMatch = destParentResolved == trash.resolved || destParentResolved.hasPrefix(trash.resolved + "/")
            return rawMatch && resolvedMatch
        }
        guard inTrash else {
            throw ScanFailure("The recorded path is not inside the Trash.")
        }

        try fm.moveItem(at: destURL, to: srcURL)
        return srcURL
    }
}
