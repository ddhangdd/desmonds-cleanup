// MODIFIED for Desmond’s Cleanup from Pearcleaner ReversePathsFetch.swift by Alin Lupascu (alienator88).
// Separated matching from UI and disk access. Added explicit verdicts, history and shared-data protections.
// Apache 2.0 with Commons Clause. See Resources/Pearcleaner-LICENSE.txt.
//
//  ReversePathsFetch.swift
//  Pearcleaner
//
//  Created by Alin Lupascu on 3/20/24.
//

import Foundation

/// Adaptation of the orphan filter in Pearcleaner's ReversePathsSearcher.
/// Retain the evidence for each outcome, including files previously skipped outright.
struct ReversePathsSearcher {
    private struct CachedAppIdentifiers {
        let formattedBundleId: String
        let formattedAppName: String
        let formattedAlternateNames: [String]
        let formattedEntitlements: [String]
        let name: String
    }
    private let cachedAppIdentifiers: [CachedAppIdentifiers]
    private let activeConditions: [Condition]
    private let installed: [String:String]
    private let installedProducts: [String:String]
    private let installedTeams: Set<String>
    private let vendors: Set<String>
    private let previous: [String:String]
    private let historicalNames: [String:[String]]
    private let historicalExecutables: [String:[String]]
    private let lastSeenDates: [String:Date]
    private let keywords = Set(skipReverse)
    static let unmatchedReadOnlyReason = "This read-only location has no reliable link to a previously seen app."
    private static let genericExecutables: Set<String> = [
        "electron","applet","launcher","helper","main","app","agent","service",
        "daemon","runner","python","node","ruby","bash","zsh","sh","binary","cli"
    ]
    private static let generic: Set<String> = [
        "backup","backups","common","config","configuration","data","databases","default","defaults",
        "downloads","extensions","frameworks","helpers","images","local","localstorage","localstate",
        "logs","metadata","network","plugins","preferences","profiles","resources","scripting","scripts",
        "settings","support","temp","temporaryitems","unknown","users","updates","updater","webstorage"
    ]
    private static let genericProductLeaves: Set<String> = [
        "app","mac","macos","osx","desktop","client","helper","agent","service","extension",
        "widget","updater","launcher","browser","pro","lite","beta","nightly","developerid",
        "chat","notes","player","viewer","editor","tool","tools","daemon","manager","menu",
        "menubar","sync","cloud","drive","mail","store","shop","web","ui","core","kit","lib","sdk"
    ]
    private static let hostedVendorPrefixes: Set<String> = [
        "com.github","io.github","com.electron","net.sourceforge",
        "com.gitlab","io.gitlab","org.bitbucket","com.vercel"
    ]
    private static let sharedSDKs: Set<String> = [
        "com.crashlytics.data",
        "com.firebase.firinstallations",
        "com.plausiblelabs.crashreporter.data",
        "org.sparkle-project.sparkle",
        "sentrycrash",
        "kscrash"
    ]
    private let incomplete: Bool
    private let live: Bool
    private let includeData: Bool

    init(inventory: Inventory, history: [String:String], historyRecords: [String:HistoricalApp] = [:],
         live: Bool, includeData: Bool = false,
         homeURL: URL = FileManager.default.homeDirectoryForCurrentUser) {
        let cached = inventory.apps.map { app in
            CachedAppIdentifiers(
                formattedBundleId: app.bundleIdentifier.pearFormat(),
                formattedAppName: app.appName.pearFormat(),
                formattedAlternateNames: Array(Set(app.alternateNames.map { $0.pearFormat() }.filter { !$0.isEmpty })),
                formattedEntitlements: app.entitlements.map { $0.pearFormat() }.filter { !$0.isEmpty },
                name: app.appName
            )
        }
        cachedAppIdentifiers = cached
        activeConditions = makeConditions(homeURL: homeURL).filter { condition in
            cached.contains { $0.formattedBundleId == condition.bundle_id || $0.formattedBundleId.contains(condition.bundle_id) }
        }
        installed = inventory.names
        installedTeams = Set(inventory.apps.compactMap { app -> String? in
            guard let team = app.teamIdentifier?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
                  !team.isEmpty else { return nil }
            return team
        })
        // A displayed product may be renamed while its old on-disk name
        // remains the last component of the bundle identifier.
        var products: [String:String] = [:]
        for app in inventory.apps {
            let parts = app.bundleIdentifier.split(separator: ".")
            guard parts.count >= 3, let leaf = parts.last else { continue }
            var candidate = String(leaf).pearFormat()
            if Self.genericProductLeaves.contains(candidate) {
                guard parts.count >= 4 else { continue }
                candidate = String(parts[parts.count - 2]).pearFormat()
                guard !Self.genericProductLeaves.contains(candidate) else { continue }
            }
            if candidate.count >= 3 {
                products[candidate] = "\(app.appName) (\(app.bundleIdentifier))"
            }
        }
        installedProducts = products
        vendors = Set(inventory.apps.compactMap { Self.vendor($0.bundleIdentifier.lowercased()) })
        var mergedPrevious = history
        for (rawKey, record) in historyRecords {
            let key = rawKey.lowercased()
            if mergedPrevious[key] == nil, !record.appName.isEmpty {
                mergedPrevious[key] = record.appName
            }
        }
        previous = mergedPrevious
        var namesMap = [String: Set<String>]()
        for (rawKey, name) in mergedPrevious {
            let key = rawKey.lowercased()
            let norm = name.pearFormat()
            if !norm.isEmpty { namesMap[norm, default: []].insert(key) }
        }
        var execMap = [String: Set<String>]()
        var seenDates = [String: Date]()
        for (rawKey, record) in historyRecords {
            let key = rawKey.lowercased()
            if let lastSeen = record.lastSeen { seenDates[key] = lastSeen }
            for name in [record.appName] + record.previousNames {
                let norm = name.pearFormat()
                if !norm.isEmpty { namesMap[norm, default: []].insert(key) }
            }
            for exec in record.executableNames {
                let norm = exec.pearFormat()
                if norm.count >= 4,
                   !Self.genericExecutables.contains(norm),
                   !Self.genericProductLeaves.contains(norm),
                   !Self.generic.contains(norm) {
                    execMap[norm, default: []].insert(key)
                }
            }
        }
        historicalNames = namesMap.mapValues { Array($0).sorted() }
        historicalExecutables = execMap.mapValues { Array($0).sorted() }
        lastSeenDates = seenDates
        incomplete = !inventory.gaps.isEmpty || inventory.apps.isEmpty
        self.includeData = includeData
        self.live = live
    }

    private static func vendor(_ id: String) -> String? {
        let parts = id.lowercased().split(separator: ".")
        guard parts.count >= 3 else { return nil }
        let two = parts.prefix(2).joined(separator: ".")
        if hostedVendorPrefixes.contains(two) {
            return parts.count >= 4 ? parts.prefix(3).joined(separator: ".") : nil
        }
        return two
    }

    // Match whole components and adjacent components, including multi-part
    // app names. Do not let e.g. "logi" in "logical" or "apple" in "pineapple"
    // stand in for an app, a system domain or an exclusion rule.
    private static func terms(_ base: String) -> Set<String> {
        let parts = base.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
        var terms: Set<String> = [base.pearFormat()]
        for i in parts.indices {
            var phrase = ""
            for j in i..<min(i+6,parts.count) {
                phrase += parts[j]
                terms.insert(phrase)
            }
        }
        return terms
    }

    private func relatedApp(_ terms: Set<String>, normalized: String, loose: inout Bool) -> String? {
        for cached in cachedAppIdentifiers {
            let bid = cached.formattedBundleId
            let name = cached.formattedAppName
            if bid.count >= 5 && terms.contains(bid) {
                return "Its name includes the identifier of \(cached.name)."
            }
            if !name.isEmpty && (normalized == name || (name.count >= 5 && terms.contains(name))) {
                return "Its name matches \(cached.name), which is installed."
            }
            for alt in cached.formattedAlternateNames {
                if normalized == alt {
                    return "Its name matches \(cached.name), which is installed."
                }
                if alt.count >= 5 && !Self.genericProductLeaves.contains(alt) && alt != "electron" {
                    if terms.contains(alt) {
                        return "Its name matches \(cached.name), which is installed."
                    }
                    if !loose && normalized.contains(alt) {
                        loose = true
                    }
                }
            }
            for group in cached.formattedEntitlements where group.count >= 5 {
                if terms.contains(group) { return "\(cached.name) claims a matching name or shared data group." }
                if normalized.contains(group) { loose = true }
            }
            // Retain v1.2's conservative removal boundary for substring-only hits.
            if !loose && ((bid.count >= 5 && normalized.contains(bid)) || (name.count >= 5 && normalized.contains(name))) {
                loose = true
            }
        }
        return nil
    }

    private func excludedByConditions(_ terms: Set<String>, normalized: String, url: URL, loose: inout Bool) -> Bool {
        let itemPath = url.standardizedFileURL.path
        for condition in activeConditions {
            if condition.includeForce?.contains(where: {
                let target = $0.standardizedFileURL.path
                return itemPath == target || itemPath.hasPrefix(target + "/")
            }) == true { return true }
            let matched = condition.include.contains(where: { !$0.isEmpty && terms.contains($0) })
            if matched && !condition.exclude.contains(where: terms.contains) { return true }
            if condition.include.contains(where: { !$0.isEmpty && normalized.contains($0) }) { loose = true }
        }
        return false
    }

    private func oldName(_ key: String) -> Verdict? {
        guard let ids = historicalNames[key] else { return nil }
        guard ids.count == 1, let bid = ids.first, let name = previous[bid] else {
            return Verdict(.protected,"Several apps in your scan history used this name.")
        }
        if installed[bid] != nil || (live && AppInventory.registered(bid) != nil) {
            return Verdict(.protected,"The app previously called \(name) is still installed.")
        }
        if let vendor = Self.vendor(bid), vendors.contains(vendor) {
            return Verdict(.protected,"This name matches \(name), but another app by the same developer is installed.")
        }
        let renamed = name.pearFormat() != key
        let prefix = renamed
            ? "The name matches a previous name of \(name) (\(bid)) from an earlier scan."
            : "The name matches \(name) (\(bid)) from a previous scan."
        return Verdict(.review, prefix + " That app is no longer visible. A name alone cannot prove ownership. Inspect in Finder only.",
                       groupKey: bid, groupLabel: name, lastSeen: lastSeenDates[bid])
    }

    private func oldExecutable(_ key: String) -> Verdict? {
        guard let ids = historicalExecutables[key] else { return nil }
        guard ids.count == 1, let bid = ids.first, let name = previous[bid] else {
            return nil
        }
        if installed[bid] != nil || (live && AppInventory.registered(bid) != nil) {
            return Verdict(.protected,"The executable belongs to \(name), which is still installed.")
        }
        if let vendor = Self.vendor(bid), vendors.contains(vendor) {
            return Verdict(.protected,"This executable matches \(name), but another app by the same developer is installed.")
        }
        return Verdict(.review,"This report matches the executable name of \(name) (\(bid)) from a previous scan. That app is no longer visible. Inspect in Finder only.",
                       groupKey: bid, groupLabel: name, lastSeen: lastSeenDates[bid])
    }

    struct Corroboration {
        let reason: String
        let groupKey: String
        let groupLabel: String
        let lastSeen: Date?
    }

    static func isIdentifier(_ name: String) -> Bool {
        name.range(of: #"^[A-Za-z][A-Za-z0-9-]*(\.[A-Za-z0-9_-]+){2,}$"#, options: .regularExpression) != nil
    }

    // Corroboration only runs on names that passed every protection above.
    // A match never confers permission to move a file to the Trash.
    static func matchedNames(_ rows: [Finding]) -> [Int: Corroboration] {
        var plain = [String:[Int]]()
        var identifiers = [String:[Int]]()
        for (i, row) in rows.enumerated() {
            if let key = row.verdict.unclaimedName { plain[key,default:[]].append(i) }
            else if row.verdict.bucket.candidate && row.location.permitsReview {
                let base = baseID(row.name)
                if isIdentifier(base), let suffix = base.split(separator:".").last {
                    identifiers[String(suffix).pearFormat(),default:[]].append(i)
                }
            }
        }
        var result = [Int:Corroboration]()
        for (key, indexes) in plain where key.count >= 5 {
            let ids = identifiers[key] ?? []
            let owners = Set(ids.map { baseID(rows[$0].name).lowercased() })
            guard owners.count <= 1 else { continue }
            for i in indexes where rows[i].stamp.directory {
                if let other = ids.first(where: { rows[$0].location != rows[i].location }) {
                    let otherRow = rows[other]
                    let otherBase = baseID(otherRow.name)
                    result[i] = Corroboration(
                        reason: "Its name matches part of the unmatched identifier \(otherBase) in \(otherRow.location.kind).",
                        groupKey: otherRow.verdict.groupKey ?? otherBase.lowercased(),
                        groupLabel: otherRow.verdict.groupLabel ?? otherBase,
                        lastSeen: otherRow.verdict.lastSeen
                    )
                } else if let other = indexes.first(where: {
                    let a = rows[$0].location.kind, b = rows[i].location.kind
                    return a != b && (a == "Application Support" || b == "Application Support")
                }) {
                    result[i] = Corroboration(
                        reason: "The same unclaimed name appears in \(rows[other].location.kind) and \(rows[i].location.kind).",
                        groupKey: "name:" + key,
                        groupLabel: rows[i].name,
                        lastSeen: nil
                    )
                }
            }
        }
        return result
    }

    static func baseID(_ name: String) -> String {
        let suffixes = [
            ".plist.lockfile",
            ".lssharedfilelist.plist",
            ".plist",
            ".savedstate",
            ".log",
            ".binarycookies",
            ".cache",
            ".shipit"
        ]
        var current = name
        while true {
            let lower = current.lowercased()
            var stripped = false
            for suffix in suffixes {
                if lower.hasSuffix(suffix) && current.count > suffix.count {
                    current = String(current.dropLast(suffix.count))
                    stripped = true
                    break
                }
            }
            if !stripped { break }
        }
        return current
    }

    private func hasInstalledTeamPrefix(_ id: String) -> Bool {
        guard let dot = id.firstIndex(of: ".") else { return false }
        let prefix = String(id[..<dot])
        let rest = id[id.index(after: dot)...]
        return !rest.isEmpty && installedTeams.contains(prefix)
    }

    func launchLabelProtected(_ label: String) -> Bool {
        let base = Self.baseID(label)
        let id = base.lowercased()
        let normalized = base.pearFormat()
        if id.hasPrefix("com.apple.") || id.hasPrefix("apple.") || normalized == "apple" ||
            id.hasPrefix("group.") || id.hasPrefix("system.") || id.hasPrefix("com.local.remnants") {
            return true
        }
        if installed[id] != nil || hasInstalledTeamPrefix(id) || Self.sharedSDKs.contains(id) {
            return true
        }
        if installedProducts[normalized] != nil { return true }
        var loose = false
        let terms = Self.terms(base)
        if relatedApp(terms, normalized: normalized, loose: &loose) != nil { return true }
        if live && Self.isIdentifier(base) && AppInventory.registered(base) != nil { return true }
        if let vendor = Self.vendor(id), vendors.contains(vendor) { return true }
        return false
    }

    func evaluate(_ url: URL, location: Location, stamp: Stamp) -> Verdict {
        let raw = url.lastPathComponent
        var base = Self.baseID(raw)
        if location.reportsOnly && stamp.regular {
            let stem = raw.lowercased().hasSuffix(".plist.lockfile")
                ? String(raw.dropLast(".plist.lockfile".count))
                : url.deletingPathExtension().lastPathComponent
            base = stem
                .replacingOccurrences(of: #"[-_]\d{4}[-_]\d{2}[-_]\d{2}.*$"#, with: "", options: .regularExpression)
                .replacingOccurrences(of: #"_[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}$"#, with: "", options: .regularExpression)
            base = Self.baseID(base)
        } else if location.byHostAudit && stamp.regular {
            base = base.replacingOccurrences(of: #"\.[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}$"#, with: "", options: .regularExpression)
            base = Self.baseID(base)
        }
        let id = base.lowercased()
        let normalized = base.pearFormat()
        let readOnlyAudit = location.reportsOnly || location.sharedAudit || location.launchAudit || location.byHostAudit || location.readOnlySupportAudit
        func protect(_ why: String) -> Verdict { Verdict(.protected, why) }

        guard stamp.directory || (stamp.regular && stamp.links == 1) else {
            return protect("A link or special file may point to data used elsewhere.")
        }
        if !location.personal && !readOnlyAudit { return protect("This location is shared by users or managed by macOS.") }
        if location.kind == "Group Containers" { return protect("A group container can hold shared data for several apps.") }
        if !location.permitsReview && !readOnlyAudit { return protect("This location can contain startup items, plug-ins or system-managed settings.") }
        if (location.personal && stamp.owner != getuid()) || raw.hasPrefix(".") || normalized.isEmpty ||
            ["app","pkg","bundle","appex","dmg","sparsebundle","framework","plugin","photoslibrary","xpc"].contains(url.pathExtension.lowercased()) {
            return protect("This entry is hidden, belongs to another user or may contain installed software.")
        }
        if id.hasPrefix("com.apple.") || id.hasPrefix("apple.") || normalized == "apple" ||
            ["remnants","desmondscleanup","diagnosticreports","crashreporter","caches","groupcontainers","containers","shared","icloud","cloudkit","cloudstorage","google","microsoft","mozilla","adobe","dropbox","mobilebackup","mobilesync","fileprovider","onedrive","webkit","system","library","code","steam","docker"].contains(normalized)
            || id.hasPrefix("group.") || id.hasPrefix("system.") || id.hasPrefix("com.local.remnants") {
            return protect("This name is reserved for macOS, shared data or a protected service.")
        }
        if UUID(uuidString: raw) != nil ||
            (normalized.count == 32 && normalized.allSatisfy(\.isHexDigit)) {
            return protect("An opaque container identifier cannot be attributed safely.")
        }

        if let name = installed[id] { return protect("Exact match for \(name), which is installed or running.") }
        if hasInstalledTeamPrefix(id) {
            return protect("This entry uses the developer Team ID of an installed app.")
        }
        if let product = installedProducts[normalized] {
            return protect("The whole name matches the product identifier of \(product). Apps can keep older folder names after a rename.")
        }
        // These are shared SDK identifiers. Do not match arbitrary names
        // containing fragments such as "crash" or "installation".
        if Self.sharedSDKs.contains(id) {
            return protect("This identifier belongs to a shared app library. Several installed apps may use it.")
        }
        let terms = Self.terms(base)
        var loose = false
        if let why = relatedApp(terms, normalized: normalized, loose: &loose) { return protect(why) }
        if excludedByConditions(terms, normalized: normalized, url: url, loose: &loose) {
            return protect("An application-specific rule links this to installed software.")
        }
        let looksLikeID = Self.isIdentifier(base)
        if live && looksLikeID, let app = AppInventory.registered(base) {
            return protect("macOS can still locate \(app) on this Mac.")
        }
        let former = previous[id]
        let seenDate = lastSeenDates[id]
        let ownerKey: String? = (looksLikeID || former != nil) ? id : nil
        let ownerLabel: String? = former ?? (looksLikeID ? base : nil)
        let sameVendor = Self.vendor(id).map { vendors.contains($0) } ?? false
        if sameVendor && (former == nil || !location.disposable) {
            return protect("An installed app uses this developer prefix. This data could be shared.")
        }
        let hits = terms.intersection(keywords)
        let vendorWords: Set<String> = ["google","microsoft","mozilla","logi","chromium"]
        if let word = hits.subtracting(vendorWords).sorted().first {
            return protect("The full name component “\(word)” is on the shared-service exclusion list.")
        }
        if let vendor = hits.sorted().first {
            if looksLikeID && !sameVendor && (location.disposable || former != nil) {
                return Verdict(.review,"The developer name “\(vendor)” matches an exclusion, but this identifier has no current app match. Inspect in Finder only.",
                               groupKey: ownerKey, groupLabel: ownerLabel, lastSeen: seenDate)
            }
            return protect("A shared developer name matches “\(vendor)”.")
        }
        if Self.generic.contains(normalized) { return protect("This common folder name cannot establish ownership.") }
        if readOnlyAudit {
            if let former {
                return Verdict(.review,"This read-only location contains the historical identifier of \(former). Inspect in Finder only.",
                               groupKey: id, groupLabel: former, lastSeen: seenDate)
            }
            if let verdict = oldName(normalized) { return verdict }
            if location.reportsOnly, let verdict = oldExecutable(normalized) { return verdict }
            return protect(Self.unmatchedReadOnlyReason)
        }
        if !looksLikeID && former == nil {
            var unknown = protect("No reliable link to a removed app was found for this name.")
            let folder = stamp.directory && ["Caches","Application Support","Logs","Saved Application State"].contains(location.kind)
            let supportingFile = stamp.regular && ((location.kind == "Preferences" && raw.lowercased().hasSuffix(".plist")) ||
                (location.kind == "Logs" && raw.lowercased().hasSuffix(".log")))
            guard (folder || supportingFile), normalized.count >= 3,
                  normalized.contains(where: \.isLetter) else { return unknown }
            if let verdict = oldName(normalized) { return verdict }
            if !loose && historicalNames[normalized] == nil { unknown.unclaimedName = normalized }
            return unknown
        }
        let partialExclusion = skipReverse.contains { word in
            if former != nil && word.count <= 4 { return false }
            return normalized.contains(word)
        }
        if loose || partialExclusion {
            return Verdict(.review,"Only part of the name matches an installed app or exclusion. No exact owner was found for \(base). Inspect in Finder only.",
                           groupKey: ownerKey, groupLabel: ownerLabel, lastSeen: seenDate)
        }
        if incomplete {
            return Verdict(.review, "The app inventory is incomplete. This name has no match, but some apps could be missing from the scan. Removal is disabled.",
                           groupKey: ownerKey, groupLabel: ownerLabel, lastSeen: seenDate)
        }
        if let former, location.disposable && !sameVendor {
            return Verdict(.high, "An earlier scan saw \(former) with the exact identifier \(base). It is absent now, and this is a cache, log or saved state. Check disconnected drives before removal.",
                           allow: true, groupKey: id, groupLabel: former, lastSeen: seenDate)
        }
        let why = former.map { "An earlier scan saw \($0) with this identifier. It is missing now." }
            ?? "No installed app matched \(base). Desmond’s Cleanup has no prior record of that identifier."
        if !location.disposable {
            let pref = location.kind == "Preferences" && stamp.regular && raw.lowercased().hasSuffix(".plist")
            let dataFolder = stamp.directory && raw == base && ["Application Support","Containers","HTTPStorages","WebKit"].contains(location.kind)
            let canOptIn = looksLikeID && (pref || dataFolder) && !sameVendor
            let risk = " This may contain settings, documents or account data."
            if canOptIn && includeData {
                return Verdict(.review, why + risk + " App data selection is on. Inspect in Finder and back up anything you need.",
                               allow: true, groupKey: ownerKey, groupLabel: ownerLabel, lastSeen: seenDate)
            }
            let hint = canOptIn ? " App data selection is off in Scan settings." : " Inspect it in Finder only."
            return Verdict(.review, why + risk + hint,
                           groupKey: ownerKey, groupLabel: ownerLabel, lastSeen: seenDate)
        }
        if sameVendor {
            return Verdict(.review, why + " Another app uses the same developer prefix. Inspect it in Finder only.",
                           groupKey: ownerKey, groupLabel: ownerLabel, lastSeen: seenDate)
        }
        return Verdict(.review, why + " This is a possible leftover. Check the contents and any other app drives before removing it.",
                       allow: true, groupKey: ownerKey, groupLabel: ownerLabel, lastSeen: seenDate)
    }
}
