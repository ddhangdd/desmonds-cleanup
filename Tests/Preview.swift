import SwiftUI

@main struct Preview {
    @MainActor static func render<Content:View>(_ content:Content, _ name:String, _ w:CGFloat = 1100, _ h:CGFloat = 720) throws {
        let view = NSHostingView(rootView:content.frame(width:w,height:h))
        let frame = CGRect(x:0,y:0,width:w,height:h)
        let window = NSWindow(contentRect:frame,styleMask:.borderless,backing:.buffered,defer:false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        window.appearance = NSAppearance(named:.aqua)
        view.frame = frame
        window.layoutIfNeeded()
        RunLoop.current.run(until:Date().addingTimeInterval(0.18))
        view.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        guard let rep = view.bitmapImageRepForCachingDisplay(in:view.bounds) else { fatalError() }
        view.cacheDisplay(in:view.bounds,to:rep)
        try rep.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:".build/" + name + ".png"))
        window.close()
    }

    @MainActor static func main() throws {
        _ = NSApplication.shared
        let store = Store(preview:Archive())
        let scope = Scope(homeURL:URL(fileURLWithPath:"/Users/Example"))
        let stamp = try Stamp(fm.currentDirectoryPath)
        let inventory = Inventory(
            coverage: [
                CoverageRow("/Applications", .scanned, "Opened for installed app and extension discovery."),
                CoverageRow("/Users/Example/Applications", .missing, "Standard folder is absent."),
                CoverageRow("/Library/QuickLook", .scanned, "Opened for installed app and extension discovery.")
            ],
            apps: [
                AppRecord(bundleIdentifier:"org.alto.demo",appName:"Demo"),
                AppRecord(bundleIdentifier:"com.apple.Safari",appName:"Safari"),
                AppRecord(bundleIdentifier:"com.microsoft.VSCode",appName:"Visual Studio Code")
            ]
        )
        let now = Date()
        let lastSeenOrbit = now.addingTimeInterval(-45 * 86400)
        let historyRecords: [String: HistoricalApp] = [
            "com.orbit.studio": HistoricalApp(
                bundleIdentifier: "com.orbit.studio",
                appName: "Orbit Studio",
                previousNames: ["Orbit"],
                executableNames: ["OrbitStudio"],
                sourceRoots: ["/Applications"],
                firstSeen: now.addingTimeInterval(-120 * 86400),
                lastSeen: lastSeenOrbit
            ),
            "net.stone.river": HistoricalApp(
                bundleIdentifier: "net.stone.river",
                appName: "River",
                sourceRoots: ["/Applications"],
                firstSeen: now.addingTimeInterval(-90 * 86400),
                lastSeen: now.addingTimeInterval(-14 * 86400)
            )
        ]
        let matcher = ReversePathsSearcher(inventory:inventory,history:["com.orbit.studio":"Orbit Studio","net.stone.river":"River"],historyRecords:historyRecords,live:false,homeURL:scope.homeURL)
        var rows = [Finding]()
        let olderChildDate = now.addingTimeInterval(-20 * 86400)
        let newerChildDate = now.addingTimeInterval(-3600)
        for (idx,(name,kind,bytes)) in [
             ("com.orbit.studio","Caches",186000000),
             ("com.orbit.studio","Application Support",42000000),
             ("com.orbit.studio.savedState","Saved Application State",12400000),
             ("io.grove.editor","Application Support",59340000),
             ("net.stone.river","Saved Application State",24560000),("app.rainy.notes","Containers",10500000),
             ("com.copper.desk","HTTPStorages",5710000),("com.google.Chrome","Caches",350000),
             ("org.foxtail.scribe.log","Logs",80000),("org.example.helper","Preferences",1000),
             ("com.apple.demo","Containers",500),("UBF8T346G9.Office","Group Containers",2345)].enumerated() {
            let l = scope.locations.first { $0.kind == kind }!
            let u = l.url.appendingPathComponent(name)
            let v = matcher.evaluate(u,location:l,stamp:stamp)
            let latest = idx == 4 ? newerChildDate : (idx == 0 ? now : olderChildDate)
            let f = Finding(url:u, location:l,stamp:stamp,verdict:v,size:Measured(bytes:Int64(bytes),count:1,latest:latest))
            rows.append(f)
            if idx == 0 { store.mark(f) }
        }
        try render(RootView(store:store),"Welcome")
        store.report = Report(rows:rows,inventory:inventory,visited:19,entriesChecked:rows.count,coverage:[
            CoverageRow("/Library/Services",.skipped,"Shared and system scanning is off."),
            CoverageRow("/Users/Example/Library/QuickLook",.missing,"Folder was absent at scan time."),
            CoverageRow("/Users/Example/Library/Application Support",.scanned,"108 entries checked"),
            CoverageRow("/Users/Example/Library/Caches",.partial,"16 entries checked · 1 incomplete"),
            CoverageRow("/Users/Example/Library/Logs",.denied,"Permission denied.")
        ])
        store.report?.issues = ["Permission denied in Logs.","One folder was too large."]
        try render(PanelView(s:store,panel:.coverage),"Coverage",665,584)
        store.go(.candidates)
        try render(RootView(store:store),"Results",1000,650)
        store.groupByApp = true
        try render(RootView(store:store),"Results-Grouped",1000,650)
        store.groupByApp = false
        try render(PanelView(s:store,panel:.review),"Review",568,546)
        try render(PanelView(s:store,panel:.settings),"Settings",568,546)

        // Render History -> Trash log with isolated temp paths demonstrating recovery states.
        let tempRoot = URL(fileURLWithPath: ".build/preview-history-" + UUID().uuidString)
        defer { try? fm.removeItem(at: tempRoot) }
        try fm.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        let trashedSample = tempRoot.appendingPathComponent("com.orbit.studio")
        try Data("sample".utf8).write(to: trashedSample)
        let restoredSample = tempRoot.appendingPathComponent("net.stone.river")
        try Data("sample".utf8).write(to: restoredSample)
        store.archive.moves = [
            Move(date: now.addingTimeInterval(-600),
                 source: "/Users/Example/Library/Caches/com.orbit.studio",
                 destination: trashedSample.path),
            Move(date: now.addingTimeInterval(-3600),
                 source: "/Users/Example/Library/Logs/org.foxtail.scribe.log",
                 destination: "/Users/Example/.Trash/org.foxtail.scribe.log"),
            Move(date: now.addingTimeInterval(-7200),
                 source: restoredSample.path,
                 destination: tempRoot.appendingPathComponent("gone-from-trash").path)
        ]
        precondition(store.canRestore(store.archive.moves[0]))
        precondition(!store.canRestore(store.archive.moves[1]))
        precondition(!store.canRestore(store.archive.moves[2]))
        try render(PanelView(s:store,panel:.history,initialTab:1),"History",568,546)

        // Verify cached bucketCounts, visible rows, visibleGroups, relatedFindings, toggleGroupSelection, focusFinding, effectiveModified sorting, and showEligible.
        precondition(store.count(.candidates) == 10 && store.bucketCounts[.high] == 3 && store.bucketCounts[.review] == 7 && store.bucketCounts[.protected] == 2)
        precondition(store.eligibleCount == 4 && store.eligibleBytes == 186000000 + 12400000 + 24560000 + 80000)

        let orbitGroup = store.visibleGroups.first { $0.id == "com.orbit.studio" }
        precondition(orbitGroup?.title == "Orbit Studio" && orbitGroup?.subtitle == "com.orbit.studio" && orbitGroup?.rows.count == 3)
        let relatedToOrbit = store.relatedFindings(for: rows[0])
        precondition(relatedToOrbit.count == 2 && relatedToOrbit.allSatisfy { $0.verdict.groupKey == "com.orbit.studio" })

        if let orbitGroup {
            store.toggleGroupSelection(orbitGroup)
            precondition(store.selected.contains(rows[0].id) && store.selected.contains(rows[2].id) && !store.selected.contains(rows[1].id))
            store.toggleGroupSelection(orbitGroup)
            precondition(!store.selected.contains(rows[0].id) && !store.selected.contains(rows[2].id))
            store.mark(rows[0])
        }

        // focusFinding switches section when target isn't in current section
        store.go(.high)
        store.focusFinding(rows[1])
        precondition(store.section == .candidates && store.focused == rows[1].id)

        // Effective modified sorting: give rows[4] (River) a strictly newer effectiveModified than rows[2], and rows[0] newest.
        let futureDate = Date().addingTimeInterval(3600)
        let midDate = Date().addingTimeInterval(1800)
        let earlyDate = Date().addingTimeInterval(900)
        var datedRows = rows
        datedRows[0].size?.latest = futureDate
        datedRows[4].size?.latest = midDate
        datedRows[2].size?.latest = earlyDate
        store.report?.rows = datedRows
        store.go(.high)
        store.sort = .date
        precondition(store.visible.count == 3 && store.visible[0].id == datedRows[2].id && store.visible[1].id == datedRows[4].id && store.visible[2].id == datedRows[0].id)

        // showEligible must respect cleanupAvailable (inventory gaps disable eligibility).
        store.go(.candidates)
        store.showEligible = true
        precondition(store.visible.count == 4)
        store.report?.inventory.gaps = ["Offline drive"]
        precondition(!store.cleanupAvailable && store.eligibleCount == 0 && store.visible.isEmpty)
        store.report?.inventory.gaps = []
        precondition(store.cleanupAvailable && store.eligibleCount == 4 && store.visible.count == 4)
        store.showEligible = false

        store.ignore(rows[0].id)
        precondition(store.selected.isEmpty && store.list(.ignored).count == 1 && store.count(.ignored) == 1 && store.count(.candidates) == 9)
        store.go(.ignored)
        precondition(store.visible.count == 1)
        store.ignore(rows[0].id)
        precondition(store.count(.ignored) == 0 && store.count(.candidates) == 10)
        store.go(.candidates)
        store.query = "orbit"
        precondition(store.visible.count == 3 && store.visible.contains { $0.id == rows[0].id })
        store.showEligible = true
        store.query = "grove"
        precondition(store.visible.isEmpty)
        print("Selection, grouping, related items, ignored path, caching, sorting, search, Trash log and eligibility checks passed.")
    }
}
