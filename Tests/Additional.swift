import Foundation

// Exercise the 1.3 scanner in the existing sandbox of disposable files.
func testExpandedScan(
    _ scope: Scope, _ saved: [String:String],
    _ makeFolder: (String) throws -> URL,
    _ makeFile: (String,String) throws -> URL,
    _ check: (Bool,String) -> Void
) throws {
    let support = "User/Library/Application Support/"
    let cache = "User/Library/Caches/"
    let prefs = "User/Library/Preferences/"
    let root = scope.systemRoot
    var history = saved
    history["org.removed.canvas"] = "Silver Canvas"
    history["net.fable.long"] = "Vivid Pages"
    history["net.fable.pro"] = "Vivid Pages"
    history["net.pearl.gone"] = "Gone"
    let emptyApp = try makeFolder("User/Library/QuickLook/QuickPreview.qlgenerator/Contents")
    try PropertyListSerialization.data(fromPropertyList:["CFBundleIdentifier":"dev.example.QuickPreview","CFBundleName":"QuickPreview"],format:.xml,options:0)
        .write(to:emptyApp.appendingPathComponent("Info.plist"))
    for dir in ["Silver Canvas","Vivid Pages","Velvet","Ink Pad","Two Places","Simply Unmatched","Profiles","Faint Echo","QuickPreview"] {
        _ = try makeFolder(support+dir)
    }
    for dir in ["Two Places","Profiles","com.seabird.Pineapple","org.sample.Logical","org.sample.Logi",
                "org.test.Velvetine","org.test.Velvet.extra","com.apple.Important","org.sample.SyncThing",
                "org.sample.sync.tool","org.sample.notgoogle","org.sample.Pythonic"] {
        _ = try makeFolder(cache+dir)
    }
    _ = try makeFile(prefs + "com.writer.InkPad.plist","")
    _ = try makeFile(prefs + "net.diff.FaintEcho.plist","")
    _ = try makeFile(prefs + "org.else.FaintEcho.plist","")
    _ = try makeFile("User/Library/Logs/DiagnosticReports/Silver Canvas-2026-01-01-171331.ips","")
    _ = try makeFile("Library/Preferences/org.removed.canvas.plist","")
    _ = try makeFolder("Library/Caches/org.removed.canvas")
    let appleCache = try makeFolder("Library/Caches/com.apple.Fixture")
    _ = try makeFolder("Library/Caches/com.applepie.studio")
    _ = try makeFolder(support + "OldBrand")
    _ = try makeFolder(cache + "OldBrand")
    let renamed = try makeFolder("Applications/NewName.app/Contents")
    try PropertyListSerialization.data(fromPropertyList:["CFBundleIdentifier":"org.renamed.OldBrand","CFBundleName":"NewName"],format:.xml,options:0)
        .write(to:renamed.appendingPathComponent("Info.plist"))
    _ = try makeFolder(cache+"com.crashlytics.data")
    _ = try makeFile(prefs+"com.firebase.FIRInstallations.plist","")
    _ = try makeFolder("User/Library/Application Support/CrashReporter")
    _ = try makeFolder("User/Library/Screen Savers")
    let link = try makeFolder("TestingLink")
    let linkURL = scope.homeURL.appendingPathComponent("Library/Services")
    try fm.createSymbolicLink(at:linkURL,withDestinationURL:link)

    var scan = Scanner(scope:scope, history:history)
    scan.scope.includeData = true
    let full = try scan.scan()
    func item(_ suffix: String) throws -> Finding {
        let expected = root.appendingPathComponent(suffix).path
        guard let row = full.rows.first(where: { $0.id == expected }) else { throw ScanFailure("No row for \(suffix)") }
        return row
    }
    let named = try item(support+"Silver Canvas")
    check(named.verdict.reason.contains("org.removed.canvas") && named.verdict.bucket == .review && !named.selectable,
          "prior app name is evidence, never a deletion grant")
    for name in ["Profiles","Vivid Pages","Velvet","Simply Unmatched","Faint Echo","QuickPreview"] {
        let r = try item(support+name)
        check(r.verdict.bucket == .protected,"generic, ambiguous, lone, or installed name protected: " + name)
    }
    let linked = try item(support+"Ink Pad")
    check(linked.verdict.bucket == .review && linked.verdict.reason.contains("com.writer.InkPad") && !linked.selectable,
          "folder linked to separate unmatched preference identifier")
    for directory in [support,cache] {
        let r = try item(directory+"Two Places")
        check(r.verdict.bucket == .review && !r.selectable,"corroborating name match in " + directory)
    }
    for dir in ["com.seabird.Pineapple","org.sample.Logical","org.sample.Logi","org.test.Velvetine","org.sample.SyncThing","org.sample.notgoogle","org.sample.Pythonic"] {
        let r = try item(cache+dir)
        check(r.verdict.bucket == .review && !r.selectable,"partial or vendor exclusion matches become review-only: " + dir)
    }
    for dir in ["com.apple.Important","org.test.Velvet.extra","org.sample.sync.tool"] {
        let r = try item(cache+dir)
        check(r.verdict.bucket == .protected,"whole exclusion component protected: " + dir)
    }
    for name in ["User/Library/Logs/DiagnosticReports/Silver Canvas-2026-01-01-171331.ips",
                 "Library/Preferences/org.removed.canvas.plist","Library/Caches/org.removed.canvas"] {
        let r = try item(name)
        check(r.verdict.bucket == .review && !r.selectable,"historical detection in read-only location: " + name)
    }
    check(full.inventory.names["dev.example.quickpreview"] != nil,"new extension inventory root")
    check(full.coverage.count == scope.allLocations.count+2 && Set(full.coverage.map(\.path)).count == full.coverage.count,
          "each Library location reported once, including intentional exclusions")
    check(full.coverage.contains { $0.path == appleCache.path && $0.status == .skipped } &&
          !full.rows.contains { $0.id == appleCache.path } && full.rows.contains { $0.name == "com.applepie.studio" },
          "Apple caches are individually skipped without swallowing similarly named third-party entries")
    for dir in [support,cache] {
        let entry = try item(dir+"OldBrand")
        check(entry.verdict.bucket == .protected && entry.verdict.reason.contains("NewName"),
              "renamed installed app protected by whole identifier suffix in " + dir)
    }
    for sdk in [cache+"com.crashlytics.data",prefs+"com.firebase.FIRInstallations.plist"] {
        let r = try item(sdk)
        check(r.verdict.bucket == .protected && !r.selectable,"shared SDK exact match " + sdk)
    }
    check(full.coverage.contains { $0.path == linkURL.path && $0.status == .skipped },"redirected location is listed individually")
    check(full.coverage.contains { $0.path.hasSuffix("/Library/Screen Savers") && $0.status == .scanned && $0.detail.contains("0 entries") },
          "empty folder was opened")
    check(full.coverage.contains { $0.path.hasSuffix("/Library/Spotlight") && $0.status == .missing },"missing location identified")
    check(full.textReport.contains("Skipped") && full.textReport.contains("ApplicationRecentDocuments") && full.textReport.contains("App inventory"),
          "copyable report includes scope and reasons")
    check(ScanStatus.classify(NSError(domain:NSPOSIXErrorDomain,code:Int(EACCES))) == .denied &&
          ScanStatus.classify(CocoaError(.fileReadNoPermission)) == .denied,"both permission-error forms recognized")
    check(ScanStatus.classify(NSError(domain:NSPOSIXErrorDomain,code:Int(ENOENT))) == .missing &&
          ScanStatus.classify(CocoaError(.fileReadUnknown)) == .failed,"missing folder distinguished from other errors")
    scan.scope.system = false
    let basic = try scan.scan()
    check(basic.coverage.filter { $0.detail.contains("system scanning is off") }.count == 13 &&
          !basic.rows.contains { !$0.location.personal },"disabled shared roots explicitly reported and left unscanned")
    check(basic.inventory.coverage.contains { $0.path == emptyApp.deletingLastPathComponent().deletingLastPathComponent().path && $0.status == .scanned },"app discovery coverage reported")
    check(full.coverage.filter { $0.status == .scanned || $0.status == .partial }.count == full.visited,"opened folder count consistent")
    let forced = try scan.moveToTrash([linked,named], ignored:[]) { _ in fatalError("Unexpected Trash move") }
    check(forced.0.isEmpty && forced.1.count == 2,"locked match excluded during recheck")

    // Simulate a denied root and an inaccessible descendant only inside this
    // disposable fixture tree. Restore the modes before removing the fixture.
    if getuid() != 0 {
        let denied = try makeFolder("User/Library/HTTPStorages")
        let nested = try makeFolder(cache + "org.cedar.puzzle/private")
        _ = try makeFile(cache + "org.cedar.puzzle/private/data","data")
        defer {
            for path in [denied,nested] {
                try? fm.setAttributes([.posixPermissions:0o700],ofItemAtPath:path.path)
            }
        }
        for path in [denied,nested] {
            try fm.setAttributes([.posixPermissions:0o000],ofItemAtPath:path.path)
        }
        let deniedReport = try scan.scan()
        check(deniedReport.coverage.contains { $0.path == denied.path && $0.status == .denied },
              "denied folder is reported with its path")
        check(deniedReport.coverage.contains { $0.path == nested.deletingLastPathComponent().deletingLastPathComponent().path && $0.status == .partial }
              && deniedReport.issues.contains(where: { $0.contains(nested.path) }), "partial scans identify the inaccessible descendant")
        check(deniedReport.rows.contains { $0.name == "org.cedar.puzzle" && !$0.selectable && $0.size?.partial == true },
              "unreadable content prevents cleanup")
    }
}

// Regression suite covering every v1.4 Tier 1 & Tier 2 capability in an
// isolated fixture tree (never touching the real user home or real Trash).
func testV14Features(
    _ makeFolder: (String) throws -> URL,
    _ check: (Bool, String) -> Void
) throws {
    let root = try makeFolder("V14Fixture")
    let home = root.appendingPathComponent("User")
    try fm.createDirectory(at: home, withIntermediateDirectories: true)

    func dir(_ rel: String) throws -> URL {
        let u = root.appendingPathComponent(rel)
        try fm.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }
    func file(_ rel: String, _ text: String = "abc") throws -> URL {
        let u = root.appendingPathComponent(rel)
        try fm.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: u)
        return u
    }
    func writePlist(_ rel: String, _ obj: [String: Any]) throws -> URL {
        let u = root.appendingPathComponent(rel)
        try fm.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try PropertyListSerialization.data(fromPropertyList: obj, format: .xml, options: 0)
        try data.write(to: u)
        return u
    }
    func makeApp(_ rel: String, _ info: [String: Any]) throws {
        _ = try writePlist(rel + "/Contents/Info.plist", info)
    }

    // (a) System extension roots & ~/Library/PreferencePanes discovered even when system == false
    _ = try writePlist("Library/QuickLook/SysQuick.qlgenerator/Contents/Info.plist",
                       ["CFBundleIdentifier": "dev.example.sysquick", "CFBundleName": "SysQuick"])
    _ = try writePlist("Library/Audio/Plug-Ins/Components/SynthUnit.component/Contents/Info.plist",
                       ["CFBundleIdentifier": "dev.example.synthunit", "CFBundleName": "SynthUnit"])
    _ = try writePlist("User/Library/PreferencePanes/UserPane.prefPane/Contents/Info.plist",
                       ["CFBundleIdentifier": "dev.example.userpane", "CFBundleName": "UserPane"])
    _ = try dir("User/Library/Caches/dev.example.sysquick")
    _ = try dir("User/Library/Caches/dev.example.synthunit")
    _ = try dir("User/Library/Caches/dev.example.userpane")

    // (b) Standalone helpers in PrivilegedHelperTools/LaunchServices & SMAppService plists
    _ = try file("Library/PrivilegedHelperTools/com.vendor.privhelper", "macho-fixture")
    let outsideHelper = try file("Other/com.vendor.linkhelper", "macho-fixture")
    try fm.createSymbolicLink(
        at: root.appendingPathComponent("Library/PrivilegedHelperTools/com.vendor.linkhelper"),
        withDestinationURL: outsideHelper
    )
    try makeApp("Applications/HelperHost.app", ["CFBundleIdentifier": "com.helperhost.app", "CFBundleName": "HelperHost"])
    _ = try file("Applications/HelperHost.app/Contents/Library/LaunchServices/com.helperhost.lshelper", "macho-fixture")
    _ = try writePlist("Applications/HelperHost.app/Contents/Library/LaunchAgents/com.helperhost.smagent.plist", [
        "Label": "com.helperhost.smagent",
        "AssociatedBundleIdentifiers": ["com.helperhost.companion"]
    ])
    let outsideSM = try writePlist("Other/outside-sm.plist", ["Label": "com.outside.smagent"])
    try fm.createSymbolicLink(
        at: root.appendingPathComponent("Applications/HelperHost.app/Contents/Library/LaunchAgents/com.outside.smagent.plist"),
        withDestinationURL: outsideSM
    )
    _ = try dir("User/Library/Caches/com.vendor.privhelper")
    _ = try dir("User/Library/Caches/com.helperhost.lshelper")
    _ = try dir("User/Library/Caches/com.helperhost.smagent")
    _ = try dir("User/Library/Caches/com.helperhost.companion")

    // (c) CFBundleDisplayName, CFBundleExecutable, empty CFBundleName fallback, WrappedBundle, flat bundle, framework Helpers
    try makeApp("Applications/AltMeta.app", [
        "CFBundleIdentifier": "com.alt.meta",
        "CFBundleName": "",
        "CFBundleDisplayName": "Aurora Studio",
        "CFBundleExecutable": "AuroraEngine"
    ])
    _ = try dir("User/Library/Application Support/Aurora Studio")
    _ = try dir("User/Library/Caches/AuroraEngine")
    _ = try file("User/Library/Logs/DiagnosticReports/AuroraEngine-2026-01-01-120000.ips", "")
    _ = try writePlist("Applications/WrappedApp.app/WrappedBundle/Info.plist", [
        "CFBundleIdentifier": "com.ios.wrapped",
        "CFBundleName": "WrappedApp"
    ])
    _ = try dir("User/Library/Caches/com.ios.wrapped")
    _ = try writePlist("Applications/FlatTool.bundle/Info.plist", [
        "CFBundleIdentifier": "com.flat.tool",
        "CFBundleName": "FlatTool"
    ])
    try makeApp("Applications/SparkleHost.app", ["CFBundleIdentifier": "com.host.sparkle", "CFBundleName": "SparkleHost"])
    _ = try writePlist("Applications/SparkleHost.app/Contents/Frameworks/Sparkle.framework/Versions/B/Helpers/Autoupdate.app/Contents/Info.plist", [
        "CFBundleIdentifier": "org.sparkle.autoupdate", "CFBundleName": "Autoupdate"
    ])
    _ = try writePlist("Applications/SparkleHost.app/Contents/Frameworks/Sparkle.framework/Versions/B/Updater.app/Contents/Info.plist", [
        "CFBundleIdentifier": "org.sparkle.updater", "CFBundleName": "Updater"
    ])
    _ = try writePlist("Applications/SparkleHost.app/Contents/Frameworks/Sparkle.framework/Versions/B/XPCServices/Downloader.xpc/Contents/Info.plist", [
        "CFBundleIdentifier": "org.sparkle.downloader", "CFBundleName": "Downloader"
    ])
    try fm.createSymbolicLink(
        atPath: root.appendingPathComponent("Applications/SparkleHost.app/Contents/Frameworks/Sparkle.framework/Versions/Current").path,
        withDestinationPath: "B"
    )
    let escapedTarget = try dir("Other/EscapeTarget")
    _ = try writePlist("Other/EscapeTarget/Escaped.app/Contents/Info.plist", [
        "CFBundleIdentifier": "org.escape.outside", "CFBundleName": "Escaped"
    ])
    _ = try dir("Applications/SparkleHost.app/Contents/Frameworks/Escape.framework/Versions")
    try fm.createSymbolicLink(
        at: root.appendingPathComponent("Applications/SparkleHost.app/Contents/Frameworks/Escape.framework/Versions/Current"),
        withDestinationURL: escapedTarget
    )

    // (d) Conditions includeForce against isolated fixture scope.homeURL
    try makeApp("Applications/TheBrowser.app", ["CFBundleIdentifier": "company.thebrowser.Browser", "CFBundleName": "The Browser"])
    try makeApp("Applications/IntelliJ.app", ["CFBundleIdentifier": "com.jetbrains.intellij", "CFBundleName": "IntelliJ IDEA"])
    try makeApp("Applications/Visual Studio Code - Insiders.app", [
        "CFBundleIdentifier": "com.microsoft.VSCodeInsiders",
        "CFBundleName": "Visual Studio Code - Insiders"
    ])
    _ = try dir("User/Library/Application Support/Arc")
    _ = try dir("User/Library/Caches/Arc")
    _ = try dir("User/Library/Application Support/JetBrains")
    _ = try dir("User/Library/Caches/JetBrains")
    _ = try dir("User/Library/Application Support/Code - Insiders")

    // (e) CrashReporter _<UUID>.plist, ByHost .<UUID>.plist, /Library/Application Support read-only audit
    try makeApp("Applications/Velvet.app", ["CFBundleIdentifier": "com.olive.velvet", "CFBundleName": "Velvet"])
    let uuid = "12345678-1234-1234-1234-1234567890AB"
    _ = try file("User/Library/Application Support/CrashReporter/Silver Canvas_\(uuid).plist", "")
    _ = try file("Library/Application Support/CrashReporter/org.removed.canvas_\(uuid).plist", "")
    _ = try file("User/Library/Preferences/ByHost/org.removed.canvas.\(uuid).plist", "")
    _ = try file("User/Library/Preferences/ByHost/com.olive.velvet.\(uuid).plist", "")
    _ = try file("User/Library/Preferences/ByHost/org.unknown.byhost.\(uuid).plist", "")
    _ = try dir("Library/Application Support/org.removed.canvas")
    _ = try dir("Library/Application Support/RandomUnmatched")

    // (f) .ShipIt, .plist.lockfile, .LSSharedFileList.plist normalization
    _ = try dir("User/Library/Caches/com.olive.velvet.ShipIt")
    _ = try file("User/Library/Preferences/com.olive.velvet.plist.lockfile", "")
    _ = try file("User/Library/Preferences/com.olive.velvet.LSSharedFileList.plist", "")
    _ = try dir("User/Library/Caches/org.removed.canvas.ShipIt")
    _ = try file("User/Library/Preferences/org.removed.canvas.LSSharedFileList.plist", "")
    _ = try file("User/Library/Preferences/org.removed.canvas.plist.lockfile", "")

    // (g) .cache files & short skipReverse substrings for exact historical matches
    _ = try file("User/Library/Caches/com.acme.foobar.cache", "cached")
    _ = try file("User/Library/Caches/com.acme.unseen.cache", "cached")
    _ = try dir("User/Library/Caches/com.example.syncmaster")
    _ = try dir("User/Library/Caches/com.example.dockmate")
    _ = try dir("User/Library/Caches/org.nonhist.SyncThing")

    // (h) 3-part vendor prefix for hosted platforms vs 2-part normal vendors
    try makeApp("Applications/AliceOne.app", ["CFBundleIdentifier": "com.github.alice.One", "CFBundleName": "AliceOne"])
    try makeApp("Applications/AlphaApp.app", ["CFBundleIdentifier": "com.electron.alpha.App", "CFBundleName": "AlphaApp"])
    _ = try dir("User/Library/Caches/com.github.alice.Extra")
    _ = try dir("User/Library/Caches/com.github.bob.Two")
    _ = try dir("User/Library/Caches/com.electron.beta.Tool")
    _ = try dir("User/Library/Caches/com.olive.unknown")

    // (i) installedProducts generic leaves & 4-part fallback
    try makeApp("Applications/Raycast.app", ["CFBundleIdentifier": "com.raycast.macos", "CFBundleName": "Raycast"])
    try makeApp("Applications/ModernCraft.app", ["CFBundleIdentifier": "com.company.legacycraft.macos", "CFBundleName": "ModernCraft"])
    try makeApp("Applications/NimbusApp.app", ["CFBundleIdentifier": "com.nimbus.app.client", "CFBundleName": "NimbusApp"])
    _ = try dir("User/Library/Application Support/LegacyCraft")
    _ = try dir("User/Library/Application Support/MacOS")
    _ = try dir("User/Library/Application Support/Browser")
    _ = try dir("User/Library/Application Support/Client")

    // (j) Expanded shared SDK protections
    _ = try dir("User/Library/Caches/com.plausiblelabs.crashreporter.data")
    _ = try dir("User/Library/Caches/org.sparkle-project.Sparkle")
    _ = try dir("User/Library/Caches/SentryCrash")
    _ = try dir("User/Library/Caches/KSCrash")

    // (k) LaunchItems audit
    let liveExec = try file("Other/LiveLaunchHelper", "#!/bin/sh\n")
    try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: liveExec.path)
    _ = try writePlist("User/Library/LaunchAgents/org.removed.canvas.plist", [
        "Label": "org.removed.canvas",
        "ProgramArguments": [liveExec.path]
    ])
    _ = try writePlist("User/Library/LaunchAgents/org.orphan.daemon.plist", [
        "Label": "org.orphan.daemon",
        "Program": root.appendingPathComponent("Other/MissingDaemon").path
    ])
    let trashedExec = try file("User/.Trash/TrashedAgent", "#!/bin/sh\n")
    try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: trashedExec.path)
    _ = try writePlist("User/Library/LaunchAgents/org.trashed.agent.plist", [
        "Label": "org.trashed.agent",
        "Program": trashedExec.path
    ])
    _ = try writePlist("User/Library/LaunchAgents/org.disguised.agent.plist", [
        "Label": "com.olive.hidden",
        "Program": root.appendingPathComponent("Other/MissingOlive").path
    ])
    _ = try file("Library/LaunchAgents/org.malformed.demo.plist", "not-a-plist")
    let linkedAgentTarget = try writePlist("Other/linked-agent.plist", [
        "Label": "org.symlink.agent",
        "Program": root.appendingPathComponent("Other/MissingLinked").path
    ])
    try fm.createSymbolicLink(
        at: root.appendingPathComponent("User/Library/LaunchAgents/org.symlink.agent.plist"),
        withDestinationURL: linkedAgentTarget
    )

    // (o) Finding.effectiveModified with recursive child mtime newer than folder mtime
    let nestedMtimeDir = try dir("User/Library/Caches/org.nested.mtime")
    _ = try file("User/Library/Caches/org.nested.mtime/recent.dat", "fresh")
    let thirtyDaysAgo = Date().addingTimeInterval(-30 * 86400)
    try fm.setAttributes([.modificationDate: thirtyDaysAgo], ofItemAtPath: nestedMtimeDir.path)
    let flatMtimeDir = try dir("User/Library/Caches/org.flat.mtime")
    let oldChild = try file("User/Library/Caches/org.flat.mtime/old.dat", "stale")
    try fm.setAttributes([.modificationDate: thirtyDaysAgo], ofItemAtPath: oldChild.path)
    try fm.setAttributes([.modificationDate: thirtyDaysAgo], ofItemAtPath: flatMtimeDir.path)

    let history: [String: String] = [
        "org.removed.canvas": "Silver Canvas",
        "com.acme.foobar": "Foobar",
        "com.example.syncmaster": "SyncMaster",
        "com.example.dockmate": "DockMate",
        "org.former.arc": "Arc",
        "org.former.jb": "JetBrains",
        "org.former.insiders": "Code - Insiders",
        "org.former.macosapp": "MacOS",
        "org.former.browserapp": "Browser",
        "org.former.clientapp": "Client"
    ]

    // First scan with system == false to verify (a)
    let personalScope = Scope(homeURL: home, systemRoot: root, system: false, includeData: false)
    let personalReport = try Scanner(scope: personalScope, history: history).scan()
    func find(_ rel: String, in report: Report) throws -> Finding {
        let expected = root.appendingPathComponent(rel).standardizedFileURL.path
        guard let row = report.rows.first(where: { $0.id == expected }) else {
            throw ScanFailure("Missing v1.4 row for \(rel)")
        }
        return row
    }

    check(personalReport.inventory.names["dev.example.sysquick"] != nil &&
          personalReport.inventory.names["dev.example.synthunit"] != nil &&
          personalReport.inventory.names["dev.example.userpane"] != nil,
          "v1.4(a): system extension roots & ~/Library/PreferencePanes discovered even when system == false")
    for id in ["dev.example.sysquick", "dev.example.synthunit", "dev.example.userpane"] {
        check(try find("User/Library/Caches/" + id, in: personalReport).verdict.bucket == .protected,
              "v1.4(a): extension inventory protects personal cache for " + id)
    }
    check(try !find("User/Library/Preferences/org.removed.canvas.LSSharedFileList.plist", in: personalReport).selectable,
          "v1.4(f): LSSharedFileList.plist stays locked when includeData == false")

    // Full scan with system == true and includeData == true
    let fullScope = Scope(homeURL: home, systemRoot: root, system: true, includeData: true)
    let fullScanner = Scanner(scope: fullScope, history: history)
    let fullReport = try fullScanner.scan()

    // (b) assertions
    check(fullReport.inventory.names["com.vendor.privhelper"] != nil &&
          fullReport.inventory.names["com.helperhost.lshelper"] != nil &&
          fullReport.inventory.names["com.helperhost.smagent"] != nil,
          "v1.4(b): PrivilegedHelperTools, LaunchServices & SMAppService plists discovered")
    check(fullReport.inventory.names["com.vendor.linkhelper"] == nil &&
          fullReport.inventory.names["com.outside.smagent"] == nil,
          "v1.4(b): symlinked helper binary and symlinked SMAppService plist ignored safely")
    for id in ["com.vendor.privhelper", "com.helperhost.lshelper", "com.helperhost.smagent", "com.helperhost.companion"] {
        check(try find("User/Library/Caches/" + id, in: fullReport).verdict.bucket == .protected,
              "v1.4(b): discovered helper protects " + id)
    }

    // (c) assertions
    let altRecord = fullReport.inventory.apps.first { $0.bundleIdentifier == "com.alt.meta" }
    check(fullReport.inventory.names["com.alt.meta"] == "Aurora Studio" &&
          altRecord?.alternateNames.contains("AuroraEngine") == true &&
          altRecord?.alternateNames.contains("AltMeta") == true,
          "v1.4(c): empty CFBundleName falls back to CFBundleDisplayName and captures alternateNames")
    for rel in ["User/Library/Application Support/Aurora Studio",
                "User/Library/Caches/AuroraEngine",
                "User/Library/Logs/DiagnosticReports/AuroraEngine-2026-01-01-120000.ips"] {
        check(try find(rel, in: fullReport).verdict.bucket == .protected,
              "v1.4(c): alternateName protects " + rel)
    }
    let wrappedCache = try find("User/Library/Caches/com.ios.wrapped", in: fullReport)
    check(fullReport.inventory.names["com.ios.wrapped"] == "WrappedApp" &&
          fullReport.inventory.names["com.flat.tool"] == "FlatTool" &&
          wrappedCache.verdict.bucket == .protected,
          "v1.4(c): WrappedBundle/Info.plist and flat Info.plist discovered and protected")
    check(fullReport.inventory.names["org.sparkle.autoupdate"] != nil &&
          fullReport.inventory.names["org.sparkle.updater"] != nil &&
          fullReport.inventory.names["org.sparkle.downloader"] != nil &&
          fullReport.inventory.names["org.escape.outside"] == nil,
          "v1.4(c): .framework/Versions/Current Helpers/XPCServices/apps discovered without escaping framework")

    // (d) assertions
    for rel in ["User/Library/Application Support/Arc", "User/Library/Caches/Arc",
                "User/Library/Application Support/JetBrains", "User/Library/Caches/JetBrains",
                "User/Library/Application Support/Code - Insiders"] {
        let f = try find(rel, in: fullReport)
        check(f.verdict.bucket == .protected && f.verdict.reason.contains("application-specific rule"),
              "v1.4(d): Conditions includeForce resolves against fixture homeURL for " + rel)
    }

    // (e) assertions
    for rel in ["User/Library/Application Support/CrashReporter/Silver Canvas_\(uuid).plist",
                "Library/Application Support/CrashReporter/org.removed.canvas_\(uuid).plist",
                "User/Library/Preferences/ByHost/org.removed.canvas.\(uuid).plist",
                "Library/Application Support/org.removed.canvas"] {
        let f = try find(rel, in: fullReport)
        check(f.verdict.bucket == .review && !f.selectable,
              "v1.4(e): historical match surfaced read-only in " + rel)
    }
    for rel in ["User/Library/Preferences/ByHost/com.olive.velvet.\(uuid).plist",
                "User/Library/Preferences/ByHost/org.unknown.byhost.\(uuid).plist",
                "Library/Application Support/RandomUnmatched"] {
        let f = try find(rel, in: fullReport)
        check(f.verdict.bucket == .protected && !f.selectable,
              "v1.4(e): installed or unmatched read-only entry stays protected: " + rel)
    }

    // (f) assertions
    for rel in ["User/Library/Caches/com.olive.velvet.ShipIt",
                "User/Library/Preferences/com.olive.velvet.plist.lockfile",
                "User/Library/Preferences/com.olive.velvet.LSSharedFileList.plist"] {
        check(try find(rel, in: fullReport).verdict.bucket == .protected,
              "v1.4(f): normalized suffix protects installed app entry " + rel)
    }
    let shipItGone = try find("User/Library/Caches/org.removed.canvas.ShipIt", in: fullReport)
    check(shipItGone.verdict.bucket == .high && shipItGone.selectable,
          "v1.4(f): removed app .ShipIt cache matches history as high confidence")
    let sflGone = try find("User/Library/Preferences/org.removed.canvas.LSSharedFileList.plist", in: fullReport)
    check(sflGone.verdict.bucket == .review && sflGone.selectable,
          "v1.4(f): removed app LSSharedFileList.plist matches history and opts in with includeData")
    let lockfileGone = try find("User/Library/Preferences/org.removed.canvas.plist.lockfile", in: fullReport)
    check(lockfileGone.verdict.bucket == .review && !lockfileGone.selectable,
          "v1.4(f): removed app .plist.lockfile matches history and stays read-only")

    // (g) assertions
    let cacheFile = try find("User/Library/Caches/com.acme.foobar.cache", in: fullReport)
    check(cacheFile.verdict.bucket == .high && cacheFile.selectable,
          "v1.4(g): .cache file is not locked by \"cache\" in skipReverse")
    let unseenCacheFile = try find("User/Library/Caches/com.acme.unseen.cache", in: fullReport)
    check(unseenCacheFile.verdict.bucket == .review && unseenCacheFile.selectable,
          "v1.4(g): unseen .cache file is not locked by \"cache\" in skipReverse")
    for id in ["com.example.syncmaster", "com.example.dockmate"] {
        let f = try find("User/Library/Caches/" + id, in: fullReport)
        check(f.verdict.bucket == .high && f.selectable,
              "v1.4(g): short skipReverse substring does not block exact historical match " + id)
    }
    let nonHistSync = try find("User/Library/Caches/org.nonhist.SyncThing", in: fullReport)
    check(nonHistSync.verdict.bucket == .review && !nonHistSync.selectable,
          "v1.4(g): non-historical substring match remains locked")

    // (h) assertions
    check(try find("User/Library/Caches/com.github.alice.Extra", in: fullReport).verdict.bucket == .protected,
          "v1.4(h): same 3-part com.github.alice vendor protects sibling")
    let bobTwo = try find("User/Library/Caches/com.github.bob.Two", in: fullReport)
    check(bobTwo.verdict.bucket == .review && bobTwo.selectable,
          "v1.4(h): installed com.github.alice.One does not protect com.github.bob.Two")
    let betaTool = try find("User/Library/Caches/com.electron.beta.Tool", in: fullReport)
    check(betaTool.verdict.bucket == .review && betaTool.selectable,
          "v1.4(h): installed com.electron.alpha.App does not protect com.electron.beta.Tool")
    check(try find("User/Library/Caches/com.olive.unknown", in: fullReport).verdict.bucket == .protected,
          "v1.4(h): normal 2-part vendor com.olive still protects com.olive.unknown")

    // (i) assertions
    check(try find("User/Library/Application Support/LegacyCraft", in: fullReport).verdict.bucket == .protected,
          "v1.4(i): 4-part com.company.legacycraft.macos protects LegacyCraft via parent segment")
    for name in ["MacOS", "Browser", "Client"] {
        let f = try find("User/Library/Application Support/" + name, in: fullReport)
        check(f.verdict.bucket == .review && !f.selectable,
              "v1.4(i): generic product leaf does not falsely protect " + name)
    }
    let teamInv = Inventory(apps: [AppRecord(bundleIdentifier: "com.dev.tool", appName: "DevTool", teamIdentifier: "ZX98YQ7654")])
    let teamMatcher = ReversePathsSearcher(inventory: teamInv, history: [:], live: false, includeData: true, homeURL: home)
    let teamDir = try dir("User/Library/Caches/ZX98YQ7654.com.dev.shared")
    let cacheLoc = fullScope.allLocations.first { $0.kind == "Caches" }!
    check(teamMatcher.evaluate(teamDir, location: cacheLoc, stamp: try Stamp(teamDir.path)).bucket == .protected,
          "v1.4(i): installed Team ID protects <TeamID>.<rest> entry")

    // (j) assertions
    for sdk in ["com.plausiblelabs.crashreporter.data", "org.sparkle-project.Sparkle", "SentryCrash", "KSCrash"] {
        let f = try find("User/Library/Caches/" + sdk, in: fullReport)
        check(f.verdict.bucket == .protected && !f.selectable,
              "v1.4(j): shared SDK protected: " + sdk)
    }

    // (k) LaunchItems audit assertions
    let liveAgent = try find("User/Library/LaunchAgents/org.removed.canvas.plist", in: fullReport)
    check(liveAgent.verdict.bucket == .protected && !liveAgent.selectable && liveAgent.verdict.reason.contains("LiveLaunchHelper"),
          "v1.4(k): live executable protects LaunchAgent even when historical")
    let missingAgent = try find("User/Library/LaunchAgents/org.orphan.daemon.plist", in: fullReport)
    check(missingAgent.verdict.bucket == .review && !missingAgent.selectable && missingAgent.verdict.reason.contains("missing executable"),
          "v1.4(k): missing executable surfaces LaunchAgent as locked review")
    let trashedAgent = try find("User/Library/LaunchAgents/org.trashed.agent.plist", in: fullReport)
    check(trashedAgent.verdict.bucket == .review && !trashedAgent.selectable,
          "v1.4(k): LaunchAgent pointing into .Trash surfaces as locked review")
    let disguisedAgent = try find("User/Library/LaunchAgents/org.disguised.agent.plist", in: fullReport)
    check(disguisedAgent.verdict.bucket == .protected && !disguisedAgent.selectable,
          "v1.4(k): LaunchAgent with installed vendor Label stays protected")
    let malformedAgent = try find("Library/LaunchAgents/org.malformed.demo.plist", in: fullReport)
    check(malformedAgent.verdict.bucket == .protected && !malformedAgent.selectable,
          "v1.4(k): malformed LaunchAgent plist stays protected")
    let symlinkAgent = try find("User/Library/LaunchAgents/org.symlink.agent.plist", in: fullReport)
    check(symlinkAgent.verdict.bucket == .protected && !symlinkAgent.selectable,
          "v1.4(k): symlinked LaunchAgent plist stays protected")

    // (l) NativeMessagingHosts detected in folder exceeding limit via top-level probe
    let nmManifestData = try JSONSerialization.data(withJSONObject: ["name": "org.sample.host", "type": "stdio", "path": liveExec.path])
    let nmManifest = String(decoding: nmManifestData, as: UTF8.self)
    for prefix in ["org.huge.browser", "org.huge.direct"] {
        for idx in 1...8 {
            _ = try file("User/Library/Application Support/\(prefix)/Cache/item-\(idx).dat", "payload")
        }
    }
    _ = try file("User/Library/Application Support/org.huge.browser/Default/NativeMessagingHosts/org.sample.host.json", nmManifest)
    _ = try file("User/Library/Application Support/org.huge.direct/NativeMessagingHosts/org.sample.host.json", nmManifest)
    let supportLoc = fullScope.allLocations.first { $0.kind == "Application Support" }!
    let probeMatcher = ReversePathsSearcher(inventory: fullReport.inventory, history: history, live: false, includeData: true, homeURL: home)
    for prefix in ["org.huge.browser", "org.huge.direct"] {
        let folderURL = root.appendingPathComponent("User/Library/Application Support/" + prefix)
        let inspected = try fullScanner.inspect(folderURL, location: supportLoc, matcher: probeMatcher, limit: 2)
        check(inspected.size?.partial == true &&
              inspected.verdict.bucket == .protected && !inspected.selectable &&
              inspected.verdict.reason.contains("LiveLaunchHelper"),
              "v1.4(l): NativeMessagingHosts probe protects huge folder beyond limit: " + prefix)
    }

    // (m) Archive backward-compatible decoding of v1.3 and partial History.json payloads
    let v13JSON = """
    {
      "known": {"com.legacy.app": "Legacy"},
      "previous": {"com.legacy.app": "Legacy"},
      "ignored": ["/Users/Test/Library/Caches/com.legacy.app"],
      "scans": [{"id":"11111111-1111-1111-1111-111111111111","date":789000000,"count":42,"candidates":3,"missing":["Old"],"issues":1}],
      "moves": [{"id":"22222222-2222-2222-2222-222222222222","date":789000100,"source":"/Users/Test/Library/Caches/com.old.app","destination":"/Users/Test/.Trash/com.old.app"}],
      "includeData": true,
      "system": true,
      "extraApps": ["/Volumes/Apps"]
    }
    """
    let decodedV13 = try JSONDecoder().decode(Archive.self, from: Data(v13JSON.utf8))
    check(decodedV13.known["com.legacy.app"] == "Legacy" &&
          decodedV13.ignored.count == 1 &&
          decodedV13.scans.first?.count == 42 &&
          decodedV13.scans.first?.missing == ["Old"] &&
          decodedV13.moves.first?.destination == "/Users/Test/.Trash/com.old.app" &&
          decodedV13.includeData && decodedV13.system && decodedV13.extraApps == ["/Volumes/Apps"],
          "v1.4(m): v1.3 History.json decodes cleanly with all fields preserved")
    let decodedEmpty = try JSONDecoder().decode(Archive.self, from: Data("{}".utf8))
    check(decodedEmpty.known.isEmpty && !decodedEmpty.includeData && !decodedEmpty.system &&
          decodedEmpty.scans.isEmpty && decodedEmpty.moves.isEmpty && decodedEmpty.extraApps.isEmpty,
          "v1.4(m): empty History.json payload decodes with safe defaults")
    let decodedPartial = try JSONDecoder().decode(Archive.self, from: Data(#"{"scans":[{}],"moves":[{"source":"/tmp/x"}]}"#.utf8))
    check(decodedPartial.scans.count == 1 && decodedPartial.scans[0].count == 0 &&
          decodedPartial.moves.count == 1 && decodedPartial.moves[0].source == "/tmp/x" && decodedPartial.moves[0].destination == nil,
          "v1.4(m): partial Snapshot and Move payloads decode with safe defaults")

    // (n) Scanner.restoreFromTrash safe restore & rejections
    let trashDir = try dir("User/.Trash")
    let trashItem = try file("User/.Trash/org.restore.target", "restorable-payload")
    let restoreDest = home.appendingPathComponent("Library/Caches/org.restore.target")
    let validMove = Move(source: restoreDest.path, destination: trashItem.path)
    let restoredURL = try Scanner.restoreFromTrash(validMove, scope: fullScope)
    check(restoredURL.path == restoreDest.path &&
          !fm.fileExists(atPath: trashItem.path) &&
          (try? Data(contentsOf: restoreDest)) == Data("restorable-payload".utf8),
          "v1.4(n): restoreFromTrash restores item safely from fixture Trash")

    // Reject existing destination without overwriting
    let duplicateTrash = try file("User/.Trash/org.restore.target", "new-payload")
    var rejectedExisting = false
    do { _ = try Scanner.restoreFromTrash(Move(source: restoreDest.path, destination: duplicateTrash.path), scope: fullScope) }
    catch { rejectedExisting = true }
    check(rejectedExisting && (try? Data(contentsOf: restoreDest)) == Data("restorable-payload".utf8) && fm.fileExists(atPath: duplicateTrash.path),
          "v1.4(n): restoreFromTrash rejects existing destination without overwriting")

    // Reject non-Trash source
    let nonTrashFile = try file("Other/not-in-trash.dat", "keep-me")
    var rejectedNonTrash = false
    do {
        _ = try Scanner.restoreFromTrash(
            Move(source: home.appendingPathComponent("Library/Caches/not-in-trash.dat").path, destination: nonTrashFile.path),
            scope: fullScope
        )
    } catch { rejectedNonTrash = true }
    check(rejectedNonTrash && fm.fileExists(atPath: nonTrashFile.path),
          "v1.4(n): restoreFromTrash rejects non-Trash source path")

    // Reject symlinked parent location
    let realWebKit = try dir("Other/RealWebKit")
    let linkedWebKit = home.appendingPathComponent("Library/WebKit")
    try fm.createSymbolicLink(at: linkedWebKit, withDestinationURL: realWebKit)
    let webKitTrash = try file("User/.Trash/org.linked.webkit", "data")
    var rejectedSymlinkParent = false
    do {
        _ = try Scanner.restoreFromTrash(
            Move(source: linkedWebKit.appendingPathComponent("org.linked.webkit").path, destination: webKitTrash.path),
            scope: fullScope
        )
    } catch { rejectedSymlinkParent = true }
    check(rejectedSymlinkParent && fm.fileExists(atPath: webKitTrash.path),
          "v1.4(n): restoreFromTrash rejects symlinked parent directory")

    // Reject non-permitsReview parent location (LaunchAgents)
    let agentTrash = try file("User/.Trash/org.blocked.plist", "data")
    var rejectedReadOnlyParent = false
    do {
        _ = try Scanner.restoreFromTrash(
            Move(source: home.appendingPathComponent("Library/LaunchAgents/org.blocked.plist").path, destination: agentTrash.path),
            scope: fullScope
        )
    } catch { rejectedReadOnlyParent = true }
    check(rejectedReadOnlyParent && fm.fileExists(atPath: agentTrash.path),
          "v1.4(n): restoreFromTrash rejects non-permitsReview location")

    // Reject symlink escape inside .Trash
    let escapeLink = trashDir.appendingPathComponent("escape")
    try fm.createSymbolicLink(at: escapeLink, withDestinationURL: root.appendingPathComponent("Other"))
    var rejectedTrashEscape = false
    do {
        _ = try Scanner.restoreFromTrash(
            Move(source: home.appendingPathComponent("Library/Caches/escaped.dat").path,
                 destination: escapeLink.appendingPathComponent("not-in-trash.dat").path),
            scope: fullScope
        )
    } catch { rejectedTrashEscape = true }
    check(rejectedTrashEscape && fm.fileExists(atPath: nonTrashFile.path),
          "v1.4(n): restoreFromTrash rejects symlink escape inside .Trash")

    // (o) Finding.effectiveModified reflects recursive child mtime newer than folder mtime
    let nestedFinding = try find("User/Library/Caches/org.nested.mtime", in: fullReport)
    check(nestedFinding.hasNewerContents &&
          nestedFinding.effectiveModified > nestedFinding.stamp.modified.addingTimeInterval(20 * 86400),
          "v1.4(o): effectiveModified reflects recursive child mtime newer than folder mtime")
    let flatFinding = try find("User/Library/Caches/org.flat.mtime", in: fullReport)
    check(!flatFinding.hasNewerContents &&
          abs(flatFinding.effectiveModified.timeIntervalSince(flatFinding.stamp.modified)) < 2,
          "v1.4(o): hasNewerContents is false when children are not newer than folder")

    try testV15Improvements(check)
}

func testV15Improvements(_ check: (Bool, String) -> Void) throws {
    let root = URL(fileURLWithPath: fm.currentDirectoryPath).appendingPathComponent(".fixtures-v15-" + UUID().uuidString)
    defer { try? fm.removeItem(at: root) }
    let home = root.appendingPathComponent("User")
    let extraDir = root.appendingPathComponent("ExternalDrive/Apps")

    @discardableResult
    func dir(_ rel: String) throws -> URL {
        let u = root.appendingPathComponent(rel)
        try fm.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }
    @discardableResult
    func file(_ rel: String, _ text: String = "abc") throws -> URL {
        let u = root.appendingPathComponent(rel)
        try fm.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: u)
        return u
    }
    func bundle(_ rel: String, _ plist: [String: Any]) throws {
        let u = try dir(rel + "/Contents")
        try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
            .write(to: u.appendingPathComponent("Info.plist"))
    }
    func find(_ rel: String, in report: Report) throws -> Finding {
        let expected = root.appendingPathComponent(rel).standardizedFileURL.path
        guard let row = report.rows.first(where: { $0.id == expected }) else {
            throw ScanFailure("Missing v1.5 row for \(rel)")
        }
        return row
    }

    // 1. Rich History v2: track renames, executable names, timestamps, and scoped extraApps removal.
    try bundle("Applications/OldBrand.app", [
        "CFBundleIdentifier": "com.studio.morph",
        "CFBundleName": "OldBrand",
        "CFBundleExecutable": "MorphEngine"
    ])
    try bundle("Applications/StayApp.app", [
        "CFBundleIdentifier": "com.keepco.stay",
        "CFBundleName": "StayApp",
        "CFBundleExecutable": "StayBinary"
    ])
    try bundle("ExternalDrive/Apps/DriveOnly.app", [
        "CFBundleIdentifier": "com.external.driveonly",
        "CFBundleName": "DriveOnly",
        "CFBundleExecutable": "DriveOnlyExec"
    ])
    try bundle("Applications/ElectronDemo.app", [
        "CFBundleIdentifier": "com.demo.electronapp",
        "CFBundleName": "ElectronDemo",
        "CFBundleExecutable": "Electron"
    ])
    _ = try dir("User/Library/Caches")
    _ = try dir("User/Library/Application Support")
    _ = try dir("User/Library/Logs/DiagnosticReports")

    var scope = Scope(homeURL: home, systemRoot: root, system: false, includeData: true, extraApps: [extraDir.path])
    var archive = Archive(known: ["com.legacy.only": "LegacyOnly"], previous: ["com.legacy.only": "LegacyOnly"], extraApps: [extraDir.path])

    // Scan 1: baseline with OldBrand, StayApp, DriveOnly, ElectronDemo
    var scan1 = try Scanner(scope: scope, history: archive.known, historyRecords: archive.appHistory).scan()
    let t1 = Date(timeIntervalSince1970: 1_760_000_000)
    scan1.date = t1
    archive.record(scan1)
    check(archive.appHistory["com.studio.morph"]?.appName == "OldBrand" &&
          archive.appHistory["com.studio.morph"]?.executableNames == ["MorphEngine"] &&
          archive.appHistory["com.studio.morph"]?.firstSeen == t1 &&
          archive.appHistory["com.studio.morph"]?.lastSeen == t1 &&
          archive.appHistory["com.studio.morph"]?.sourceRoots == [root.appendingPathComponent("Applications").standardizedFileURL.path],
          "v1.5(#1): Archive.record stores History v2 metadata and sourceRoots")

    // Rename OldBrand -> NewBrand (same bundle ID) and scan 2
    try fm.removeItem(at: root.appendingPathComponent("Applications/OldBrand.app"))
    try bundle("Applications/NewBrand.app", [
        "CFBundleIdentifier": "com.studio.morph",
        "CFBundleName": "NewBrand",
        "CFBundleExecutable": "MorphEngineV2"
    ])
    var scan2 = try Scanner(scope: scope, history: archive.known, historyRecords: archive.appHistory).scan()
    let t2 = Date(timeIntervalSince1970: 1_765_000_000)
    scan2.date = t2
    archive.record(scan2)
    let morphHist = archive.appHistory["com.studio.morph"]
    check(morphHist?.appName == "NewBrand" &&
          morphHist?.previousNames.contains("OldBrand") == true &&
          morphHist?.executableNames.contains("MorphEngine") == true &&
          morphHist?.executableNames.contains("MorphEngineV2") == true &&
          morphHist?.firstSeen == t1 && morphHist?.lastSeen == t2,
          "v1.5(#1): renamed app retains previousNames, executableNames, firstSeen and lastSeen")

    // Round-trip History v2 JSON encoding/decoding
    let encodedV2 = try JSONEncoder().encode(archive)
    let decodedV2 = try JSONDecoder().decode(Archive.self, from: encodedV2)
    check(decodedV2.appHistory["com.studio.morph"] == morphHist &&
          decodedV2.known["com.studio.morph"] == "NewBrand",
          "v1.5(#1): History v2 round-trips cleanly while keeping legacy known synced")

    // Uninstall NewBrand and ElectronDemo, leave remnants behind
    try fm.removeItem(at: root.appendingPathComponent("Applications/NewBrand.app"))
    try fm.removeItem(at: root.appendingPathComponent("Applications/ElectronDemo.app"))
    _ = try file("User/Library/Caches/com.studio.morph/cache.dat", "data")
    _ = try file("User/Library/Application Support/OldBrand/settings.dat", "data")
    _ = try file("User/Library/Saved Application State/com.studio.morph.savedState/state", "data")
    _ = try file("User/Library/Logs/DiagnosticReports/MorphEngine-2026-12-01-120000.ips", "crash")
    _ = try file("User/Library/Logs/DiagnosticReports/Electron-2026-12-01-120000.ips", "crash")

    let scan3 = try Scanner(scope: scope, history: archive.known, historyRecords: archive.appHistory).scan()
    let morphCache = try find("User/Library/Caches/com.studio.morph", in: scan3)
    let morphOldFolder = try find("User/Library/Application Support/OldBrand", in: scan3)
    let morphState = try find("User/Library/Saved Application State/com.studio.morph.savedState", in: scan3)
    let morphReport = try find("User/Library/Logs/DiagnosticReports/MorphEngine-2026-12-01-120000.ips", in: scan3)
    let genericExecReport = try find("User/Library/Logs/DiagnosticReports/Electron-2026-12-01-120000.ips", in: scan3)

    check(morphOldFolder.verdict.bucket == .review && !morphOldFolder.selectable &&
          morphOldFolder.verdict.reason.contains("previous name of NewBrand"),
          "v1.5(#1): uninstalled renamed app matches legacy folder via previousNames")
    check(morphReport.verdict.bucket == .review && !morphReport.selectable &&
          morphReport.verdict.reason.contains("executable name of NewBrand"),
          "v1.5(#1): DiagnosticReports matches uninstalled app via historical executableNames")
    check(genericExecReport.verdict.bucket == .protected,
          "v1.5(#1): generic executable name Electron is never matched historically")
    check(morphCache.verdict.lastSeen == t2 && morphOldFolder.verdict.lastSeen == t2 &&
          morphReport.verdict.lastSeen == t2,
          "v1.5(#1): historical findings carry lastSeen timestamp")

    // Grouping keys (#3): all 4 remnants of com.studio.morph share identical groupKey and groupLabel
    check(morphCache.verdict.groupKey == "com.studio.morph" &&
          morphOldFolder.verdict.groupKey == "com.studio.morph" &&
          morphState.verdict.groupKey == "com.studio.morph" &&
          morphReport.verdict.groupKey == "com.studio.morph" &&
          morphCache.verdict.groupLabel == "NewBrand" &&
          morphOldFolder.verdict.groupLabel == "NewBrand",
          "v1.5(#3): remnants across Caches, Application Support, Saved State and DiagnosticReports share groupKey & groupLabel")

    // Corroboration grouping (#3): plain folder corroborated by unmatched identifier inherits its groupKey
    _ = try file("User/Library/Application Support/QuillBox/note.txt", "n")
    _ = try file("User/Library/Preferences/com.writer.QuillBox.plist", "p")
    let scanCorr = try Scanner(scope: scope, history: archive.known, historyRecords: archive.appHistory).scan()
    let quillFolder = try find("User/Library/Application Support/QuillBox", in: scanCorr)
    let quillPlist = try find("User/Library/Preferences/com.writer.QuillBox.plist", in: scanCorr)
    check(quillFolder.verdict.bucket == .review &&
          quillFolder.verdict.groupKey == "com.writer.quillbox" &&
          quillPlist.verdict.groupKey == "com.writer.quillbox",
          "v1.5(#3): corroborated plain-name folder inherits identifier groupKey")

    // Scoped extraApps removal (#1): forgets DriveOnly and legacy-without-root, preserves StayApp & Morph
    archive.removeExtraAppFolder(extraDir.path)
    check(archive.extraApps.isEmpty &&
          archive.known["com.external.driveonly"] == nil &&
          archive.appHistory["com.external.driveonly"] == nil &&
          archive.known["com.legacy.only"] == nil &&
          archive.known["com.keepco.stay"] == "StayApp" &&
          archive.appHistory["com.keepco.stay"] != nil &&
          archive.known["com.studio.morph"] == "NewBrand" &&
          archive.appHistory["com.studio.morph"] != nil,
          "v1.5(#1): removing extra app folder forgets only its apps + unrooted legacy entries while preserving /Applications baseline")

    // 2. Audited Conditions.swift (#2): removed cross-app shields & added modern reverse-scan app rules
    try bundle("Applications/1Password.app", ["CFBundleIdentifier": "com.1password.1password", "CFBundleName": "1Password"])
    try bundle("Applications/Arc.app", ["CFBundleIdentifier": "company.thebrowser.Browser", "CFBundleName": "Arc"])
    try bundle("Applications/Cursor.app", ["CFBundleIdentifier": "com.todesktop.230313mzl4w4u92", "CFBundleName": "Cursor"])
    try bundle("Applications/OrbStack.app", ["CFBundleIdentifier": "dev.kdrag0n.MacVirt", "CFBundleName": "OrbStack"])
    try bundle("Applications/Claude.app", ["CFBundleIdentifier": "com.anthropic.claudefordesktop", "CFBundleName": "Claude"])
    try bundle("Applications/Brave Browser.app", ["CFBundleIdentifier": "com.brave.browser", "CFBundleName": "Brave Browser"])
    try bundle("Applications/Zed.app", ["CFBundleIdentifier": "dev.zed.Zed", "CFBundleName": "Zed"])

    _ = try file("User/Library/Caches/com.wavebox.waveboxapp/d", "x")
    _ = try file("User/Library/Caches/com.sidekick.browser/d", "x")
    _ = try file("User/Library/Caches/com.other.firestore/d", "x")
    _ = try file("User/Library/Caches/com.agilebits.onepassword7/d", "x")
    _ = try file("User/Library/Application Support/1Password/d", "x")
    _ = try file("User/Library/Application Support/Arc/d", "x")
    _ = try file("User/Library/Application Support/Cursor/d", "x")
    _ = try file("User/Library/Caches/cursor-updater/d", "x")
    _ = try file("User/Library/Application Support/OrbStack/d", "x")
    _ = try file("User/Library/Application Support/Claude/d", "x")
    _ = try file("User/Library/Application Support/BraveSoftware/d", "x")
    _ = try file("User/Library/Application Support/Zed/d", "x")

    scope.extraApps = []
    let condReport = try Scanner(scope: scope, history: [:]).scan()
    for unshielded in ["User/Library/Caches/com.wavebox.waveboxapp",
                       "User/Library/Caches/com.sidekick.browser",
                       "User/Library/Caches/com.other.firestore"] {
        let f = try find(unshielded, in: condReport)
        check(f.verdict.bucket == .review && f.selectable,
              "v1.5(#2): audited Conditions no longer falsely shield " + unshielded)
    }
    for protectedPath in ["User/Library/Caches/com.agilebits.onepassword7",
                          "User/Library/Application Support/1Password",
                          "User/Library/Application Support/Arc",
                          "User/Library/Application Support/Cursor",
                          "User/Library/Caches/cursor-updater",
                          "User/Library/Application Support/OrbStack",
                          "User/Library/Application Support/Claude",
                          "User/Library/Application Support/BraveSoftware",
                          "User/Library/Application Support/Zed"] {
        let f = try find(protectedPath, in: condReport)
        check(f.verdict.bucket == .protected && !f.selectable,
              "v1.5(#2): modern reverse-scan Conditions protect " + protectedPath)
    }
}
