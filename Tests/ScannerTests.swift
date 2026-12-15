import Foundation

@main struct ScannerTests {
    static func main() throws {
        let testDir = URL(fileURLWithPath: fm.currentDirectoryPath).appendingPathComponent(".fixtures-" + UUID().uuidString)
        defer { try? fm.removeItem(at: testDir) }
        let home = testDir.appendingPathComponent("User")
        let scope = Scope(homeURL: home, systemRoot: testDir, system: true)
        func folder(_ s: String) throws -> URL {
            let url = testDir.appendingPathComponent(s)
            try fm.createDirectory(at: url, withIntermediateDirectories: true)
            return url
        }
        func file(_ s: String, _ text: String = "abc") throws -> URL {
            let url = testDir.appendingPathComponent(s)
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: url)
            return url
        }
        func app(_ name: String, _ id: String) throws {
            let plist: [String:String] = ["CFBundleIdentifier": id, "CFBundleName": name]
            let path = try folder("Applications/Test Suite/" + name + ".app/Contents")
            try PropertyListSerialization.data(fromPropertyList: plist,format:.xml,options:0).write(to: path.appendingPathComponent("Info.plist"))
        }
        var n = 0
        func check(_ test: Bool, _ label: String) {
            guard test else { fatalError("FAIL " + label) }
            n += 1
            print("OK", label)
        }
        try app("Velvet", "com.olive.velvet")
        try app("Gone", "net.pearl.gone")
        try app("Visual Studio Code", "com.microsoft.VSCode")
        _ = try file("User/Library/Caches/com.olive.velvet/payload")
        _ = try file("User/Library/Caches/com.olive.unknown/value")
        _ = try file("User/Library/Caches/com.google.Chrome/files")
        _ = try file("User/Library/Caches/net.pearl.gone/data")
        _ = try file("User/Library/Group Containers/UBF8T346G9.Office/test")
        _ = try file("User/Library/Preferences/org.any.example.plist")
        _ = try file("User/Library/Preferences/com.apple.something.plist")
        _ = try file("User/Library/Preferences/UNKNOWN")
        _ = try file("User/Library/Logs/com.alpaca.slate.log")
        _ = try file("User/Library/Containers/32d3b15c-a97b-48c6-b8f3-289afce54faa/doc")
        _ = try file("User/Library/Application Support/Code/config")
        let recents = "User/Library/Application Support/com.apple.sharedfilelist/com.apple.LSSharedFileList.ApplicationRecentDocuments"
        _ = try file(recents + "/org.example.recent.sfl3")
        _ = try file("User/Library/Application Support/Remnants/History.json")
        _ = try file("Library/LaunchAgents/com.ghost.demo.plist")
        let target = try file("Other/important")
        let symlink = home.appendingPathComponent("Library/Caches/org.symlink.fake")
        try fm.createSymbolicLink(at: symlink, withDestinationURL: target)
        var scan = Scanner(scope: scope, history: [:])
        let first = try scan.scan()
        func row(_ name: String, _ r: Report) -> Finding {
            guard let f = r.rows.first(where: { $0.name == name }) else { fatalError("Missing \(name): \(r.issues)") }
            return f
        }
        let basic = Scope(homeURL:home,systemRoot:testDir)
        check(scope.locations.count == 34 && basic.locations.count == 21, "21 personal locations plus 13 optional shared locations")
        check(![basic,scope].flatMap(\.locations).contains { $0.url.path.contains("com.apple.sharedfilelist") },
              "neither scope opens Apple's recent documents")
        check(row("com.apple.sharedfilelist", first).verdict.bucket == .protected &&
              !first.rows.contains { $0.name == "org.example.recent.sfl3" },
              "the Apple parent remains protected without listing recent documents")
        check(row("Remnants",first).verdict.bucket == .protected && Archive.file.path.hasSuffix("/Remnants/History.json"),
              "the rename preserves and protects the original history file")
        check(first.issues.isEmpty, "fixture readable \(first.issues)")
        check(first.inventory.apps.count == 3, "nested application discovery")
        check(!first.rows.contains { $0.verdict.bucket == .high }, "no invented history")
        for name in ["com.olive.velvet","com.olive.unknown","UBF8T346G9.Office","com.apple.something.plist","UNKNOWN","32d3b15c-a97b-48c6-b8f3-289afce54faa","Code","com.ghost.demo.plist","org.symlink.fake"] {
            let f = row(name,first)
            check(f.verdict.bucket == .protected && !f.selectable, "protected " + name)
        }
        check(row("com.google.Chrome",first).verdict.bucket == .review && !row("com.google.Chrome",first).selectable, "vendor exclusion visible for manual review")
        check(!row("org.any.example.plist",first).selectable,"unverified preference is read-only")
        let log = row("com.alpaca.slate.log",first)
        check(log.selectable && log.verdict.bucket == .review, "unmatched log requires review")
        var archive = Archive()
        archive.record(first)
        try fm.removeItem(at: testDir.appendingPathComponent("Applications/Test Suite/Gone.app"))
        scan.history = archive.known
        let next = try scan.scan()
        let gone = row("net.pearl.gone",next)
        check(gone.verdict.bucket == .high && gone.selectable && gone.size?.bytes == 3,"historical exact match")
        archive.record(next)
        check(archive.scans.first?.missing == ["Gone"],"app missing since last inventory")
        archive.ignored = [log.id]
        let json = home.appendingPathComponent("Store/History.json")
        try archive.save(json)
        let saved = try Archive.read(json)
        check(saved.known["net.pearl.gone"] == "Gone" && saved.ignored.contains(log.id),"history and ignores persist")
        let never: (URL) throws -> String? = { _ in fatalError("Unsafe move") }
        let blocked = try scan.moveToTrash([log,row("org.symlink.fake",next),row("Code",next)],ignored: [log.id],mover:never)
        check(blocked.1.count == 3,"ignored and protected items cannot be moved")
        try app("Gone","net.pearl.gone")
        let reinstalled = try scan.moveToTrash([gone],ignored: [],mover:never)
        check(reinstalled.1.count == 1,"reinstalled app blocked at confirmation")
        _ = try file("User/Library/Logs/com.alpaca.slate.log","changed")
        let changed = try scan.moveToTrash([log],ignored: [],mover:never)
        check(changed.1.count == 1,"changed file blocked")
        let fresh = try scan.scan()
        let current = row(log.name,fresh)
        var offline = scan
        offline.scope.extraApps.append(testDir.appendingPathComponent("Offline").path)
        let partial = try offline.scan()
        check(!partial.inventory.gaps.isEmpty && !row(log.name,partial).selectable, "missing app drive disables cleanup")
        let stopped = Scanner(scope: scope, history: [:])
        stopped.stop.cancel()
        do { _ = try stopped.scan(); fatalError("Expected cancellation") } catch is CancellationError { check(true,"cancel works") }
        let link = testDir.appendingPathComponent("User/Library/WebKit")
        try fm.createSymbolicLink(at:link,withDestinationURL:target.deletingLastPathComponent())
        let linkedReport = try scan.scan()
        check(!linkedReport.issues.isEmpty && !linkedReport.rows.contains { $0.id == link.path + "/important" },"linked root excluded")
        let result = try scan.moveToTrash([current],ignored: []) { url in
            let dest = testDir.appendingPathComponent("MockTrash/" + url.lastPathComponent)
            try fm.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories:true)
            try fm.moveItem(at: url, to: dest)
            return dest.path
        }
        check(result.0.count == 1 && !fm.fileExists(atPath: current.id) && fm.fileExists(atPath:result.0[0].destination!), "selected item moved and logged")
        check(fm.fileExists(atPath:target.path),"symlink target remains")
        // An explicitly opted-in scan can select personal app data. The
        // default scanner must reject even a valid selection from that scan.
        var expanded = scan
        expanded.scope.includeData = true
        let broader = try expanded.scan()
        let pref = row("org.any.example.plist",broader)
        check(pref.selectable && pref.verdict.bucket == .review,"explicit opt-in for unmatched preference")
        check(!row("UBF8T346G9.Office",broader).selectable && !row("com.apple.something.plist",broader).selectable,
              "scope opt-in cannot override shared or Apple protections")
        let deny = try scan.moveToTrash([pref],ignored:[],mover:never)
        check(deny.0.isEmpty && deny.1.count == 1,"removal rechecks app data setting")
        let ent = Inventory(apps:[AppRecord(bundleIdentifier:"org.indigo.slate",appName:"Indigo",entitlements:["org.any.example"])])
        let signed = ReversePathsSearcher(inventory:ent,history:[:],live:false,includeData:true)
        check(signed.evaluate(pref.url,location:pref.location,stamp:pref.stamp).bucket == .protected,
              "shared entitlement protects otherwise unmatched item")
        let folderURL = try folder("User/Library/Caches/com.measured.folder")
        _ = try file("User/Library/Caches/com.measured.folder/one")
        _ = try file("User/Library/Caches/com.measured.folder/two")
        let limited = try scan.inspect(folderURL,location:gone.location,matcher:signed,limit:1)
        check(limited.size?.partial == true && !limited.selectable,"partial size clearly marked")
        let beforeEdit = row("com.measured.folder",try scan.scan())
        _ = try file("User/Library/Caches/com.measured.folder/one","new data")
        let afterEdit = try scan.moveToTrash([beforeEdit],ignored:[],mover:never)
        check(afterEdit.0.isEmpty && afterEdit.1.count == 1,"changed child blocks parent cleanup")

        // Registrations are often installed for several browsers by one app.
        // No test helper is launched. All manifests are local fixtures.
        let executable = try file("Other/Tools/Example Helper", "fixture")
        try fm.setAttributes([.posixPermissions:0o755],ofItemAtPath:executable.path)
        func manifest(_ path:String) throws -> String {
            let data = try JSONSerialization.data(withJSONObject:["name":"org.sample.host","type":"stdio","path":path])
            return String(decoding:data,as:UTF8.self)
        }
        let support = "User/Library/Application Support/"
        let opera = "com.operasoftware.Opera"
        let registration = "/NativeMessagingHosts/org.sample.host.json"
        let liveJSON = try manifest(executable.path)
        _ = try file(support + opera + registration,liveJSON)
        _ = try file(support + "org.profile.deep/Default" + registration,liveJSON)
        _ = try file(support + "org.profile.deep/Default/NativeMessagingHosts/broken.json","{")
        _ = try file(support + "org.profile.missing" + registration,manifest(executable.path + "-missing"))
        _ = try file(support + "org.profile.malformed" + registration,"{}")
        _ = try file(support + "org.profile.relative" + registration,manifest("relative"))
        _ = try file(support + "org.profile.huge" + registration,String(repeating:" ",count:270000) + liveJSON)
        _ = try file(support + "org.profile.ordinary" + registration,manifest(target.path))
        _ = try file(support + "org.profile.unrelated/Documents/helper.json",liveJSON)
        _ = try folder(support + "org.profile.empty/NativeMessagingHosts")
        let end = try folder(support + "org.profile.link/NativeMessagingHosts")
        let externalJSON = try file("Other/registration.json",liveJSON)
        try fm.createSymbolicLink(at:end.appendingPathComponent("hello.json"),withDestinationURL:externalJSON)
        let alias = try folder(support + "org.profile.alias")
        try fm.createSymbolicLink(at:alias.appendingPathComponent("NativeMessagingHosts"),withDestinationURL:end)
        let helperLink = testDir.appendingPathComponent("Other/helper-link")
        try fm.createSymbolicLink(at:helperLink,withDestinationURL:executable)
        _ = try file(support + "org.profile.linkedhelper" + registration,manifest(helperLink.path))
        let expandedReport = try expanded.scan()
        check(!expandedReport.rows.contains { $0.id.contains("ApplicationRecentDocuments") },
              "app data opt-in cannot enable recent documents")
        for name in [opera,"org.profile.deep","org.profile.linkedhelper"] {
            let protected = row(name,expandedReport)
            check(protected.verdict.bucket == .protected && !protected.selectable &&
                  protected.verdict.reason.contains("Example Helper"), "installed helper protects " + name)
        }
        let normalReport = try scan.scan()
        check(row(opera,normalReport).verdict.bucket == .protected,"registration protection also works with default settings")
        for suffix in ["missing","malformed","relative","huge","ordinary","link","alias"] {
            let pending = row("org.profile." + suffix,expandedReport)
            check(pending.verdict.bucket == .review && !pending.selectable &&
                  pending.verdict.reason.contains("NativeMessagingHosts"),"unverified registration locked: " + suffix)
        }
        check(row("org.profile.unrelated",expandedReport).selectable && row("org.profile.empty",expandedReport).selectable,
              "unrelated JSON and empty registration directories are unaffected")
        // A stale selection with identical size and timestamps must be blocked
        // independently of the verdict passed in by the UI.
        var stale = row(opera,expandedReport)
        stale.verdict = Verdict(.review,"outdated result",allow:true)
        check(stale.selectable,"simulated stale selection")
        let refused = try expanded.moveToTrash([stale],ignored:[],mover:never)
        check(refused.0.isEmpty && refused.1.count == 1,"registration checked again before Trash")
        if CommandLine.arguments.contains("--trash-fixture") {
            let sample = try file("User/Library/Logs/org.remnantstest." + UUID().uuidString + ".log","isolated test")
            let target = row(sample.lastPathComponent,try scan.scan())
            let (moved,skips) = try scan.moveToTrash([target],ignored:[])
            guard let result = moved.first, let dest = result.destination, result.source == sample.path else {
                throw ScanFailure("Fixture move failed: " + skips.joined())
            }
            check(!fm.fileExists(atPath:sample.path), "macOS Trash round-trip moved only the unique sample")
            try fm.moveItem(atPath:dest,toPath:sample.path)
            let bytes = try Data(contentsOf:sample)
            check(bytes == Data("isolated test".utf8),"restored the identical file from Trash")
        }
        try testExpandedScan(scope, archive.known, folder, file, check)
        try testV14Features(folder, check)
        print("\(n) checks passed.")
    }
}
