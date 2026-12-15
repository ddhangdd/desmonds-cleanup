// MODIFIED for Desmond’s Cleanup from Pearcleaner Conditions.swift by Alin Lupascu (alienator88).
// Audited for reverse orphan scanning: removed forward-uninstall no-ops and unrelated
// cross-app shields, bound forced paths to scope homeURL, and added modern macOS app mappings.
// Apache 2.0 with Commons Clause. See Resources/Pearcleaner-LICENSE.txt.
//
//  Conditions.swift
//  Pearcleaner
//
//  Created by Alin Lupascu on 4/15/24.
//

import Foundation

extension String {
    func pearFormat() -> String {
        lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted).joined()
    }
}


struct Condition: Codable {
    var bundle_id: String
    var include: [String]
    var exclude: [String]
    var includeForce: [URL]?
    var excludeForce: [URL]?

    init(bundle_id: String, include: [String], exclude: [String], includeForce: [String]? = nil, excludeForce: [String]? = nil) {
        self.bundle_id = bundle_id.pearFormat()
        self.include = include.map { $0.pearFormat() }
        self.exclude = exclude.map { $0.pearFormat() }
        self.includeForce = includeForce?.map { URL(fileURLWithPath: $0).standardizedFileURL }
        self.excludeForce = excludeForce?.map { URL(fileURLWithPath: $0).standardizedFileURL }
    }
}

// Conditions for apps that store files under names or folders that differ from
// their bundle identifier or display name.
func makeConditions(homeURL: URL) -> [Condition] {
    let base = homeURL.standardizedFileURL
    func path(_ relative: String) -> String {
        base.appendingPathComponent(relative).standardizedFileURL.path
    }
    return [
        Condition(
            bundle_id: "com.apple.dt.xcode",
            include: ["com.apple.dt", "xcode", "simulator"],
            exclude: ["com.robotsandpencils.xcodesapp", "com.xcodesorg.xcodesapp", "com.oneminutegames.xcodecleaner", "io.hyperapp.xcodecleaner", "available-xcodes", "xcodes", "cleaner for xcode"],
            includeForce: [path("Library/Containers/com.apple.iphonesimulator.ShareExtension")]
        ),
        Condition(
            bundle_id: "us.zoom.xos",
            include: ["zoom"],
            exclude: [],
            includeForce: nil
        ),
        Condition(
            bundle_id: "com.brave.browser",
            include: ["brave", "bravesoftware"],
            exclude: [],
            includeForce: [
                path("Library/Application Support/BraveSoftware"),
                path("Library/Caches/BraveSoftware")
            ]
        ),
        Condition(
            bundle_id: "com.okta.mobile",
            include: ["okta"],
            exclude: [],
            includeForce: nil
        ),
        Condition(
            bundle_id: "com.google.chrome",
            include: ["google", "chrome"],
            exclude: ["iterm", "chromefeaturestate", "monochrome"],
            includeForce: nil
        ),
        Condition(
            bundle_id: "com.microsoft.edgemac",
            include: [],
            exclude: ["vscode", "rdc", "appcenter", "office", "oneauth"],
            includeForce: [
                path("Library/Application Support/Microsoft Edge"),
                path("Library/Caches/Microsoft Edge")
            ]
        ),
        Condition(
            bundle_id: "org.mozilla.firefox",
            include: ["firefox"],
            exclude: ["thunderbird"],
            includeForce: nil
        ),
        Condition(
            bundle_id: "org.mozilla.thunderbird",
            include: [],
            exclude: ["firefox"],
            includeForce: [
                path("Library/Application Support/Thunderbird"),
                path("Library/Caches/Thunderbird")
            ]
        ),
        Condition(
            bundle_id: "org.mozilla.firefox.nightly",
            include: ["mozilla", "firefox"],
            exclude: ["thunderbird"],
            includeForce: nil
        ),
        Condition(
            bundle_id: "com.logi.optionsplus",
            include: ["logi", "logipluginservice"],
            exclude: ["login", "logic"],
            includeForce: nil
        ),
        Condition(
            bundle_id: "com.microsoft.VSCode",
            include: ["vscode"],
            exclude: ["vscodeinsiders", "insiders"],
            includeForce: [
                path("Library/Application Support/Code"),
                path("Library/Caches/Code")
            ]
        ),
        Condition(
            bundle_id: "com.microsoft.VSCodeInsiders",
            include: ["vscodeinsiders", "insiders"],
            exclude: [],
            includeForce: [
                path("Library/Application Support/Code - Insiders"),
                path("Library/Caches/Code - Insiders")
            ]
        ),
        Condition(
            bundle_id: "com.facebook.archon.developerid",
            include: ["archon.loginhelper"],
            exclude: [],
            includeForce: nil
        ),
        Condition(
            bundle_id: "me.mhaeuser.BatteryToolkit",
            include: ["memhaeuser"],
            exclude: [],
            includeForce: nil
        ),
        Condition(
            bundle_id: "jetbrains",
            include: ["jcef"],
            exclude: [],
            includeForce: [
                path("Library/Application Support/JetBrains"),
                path("Library/Caches/JetBrains"),
                path("Library/Logs/JetBrains")
            ]
        ),
        Condition(
            bundle_id: "company.thebrowser.Browser",
            include: [],
            exclude: [],
            includeForce: [
                path("Library/Application Support/Arc"),
                path("Library/Caches/Arc")
            ]
        ),
        Condition(
            bundle_id: "com.1password.1password",
            include: ["agilebits", "1password"],
            exclude: [],
            includeForce: [
                path("Library/Application Support/1Password"),
                path("Library/Caches/1Password")
            ]
        ),
        Condition(
            bundle_id: "com.now.gg.BlueStacks",
            include: ["bst_boost_interprocess"],
            exclude: [],
            includeForce: nil
        ),
        Condition(
            bundle_id: "com.electron.sdm",
            include: ["strongdm"],
            exclude: [],
            includeForce: nil
        ),
        Condition(
            bundle_id: "com.github.githubclient",
            include: ["comgithubelectron"],
            exclude: [],
            includeForce: nil
        ),
        Condition(
            bundle_id: "com.native-instruments.nativeaccess",
            include: ["comnative", "nativeinstruments"],
            exclude: [],
            includeForce: nil
        ),
        Condition(
            bundle_id: "com.todesktop.230313mzl4w4u92",
            include: ["cursorupdater"],
            exclude: [],
            includeForce: [
                path("Library/Application Support/Cursor"),
                path("Library/Caches/Cursor"),
                path("Library/Caches/cursor-updater")
            ]
        ),
        Condition(
            bundle_id: "com.anthropic.claudefordesktop",
            include: [],
            exclude: [],
            includeForce: [
                path("Library/Application Support/Claude"),
                path("Library/Caches/Claude"),
                path("Library/Logs/Claude")
            ]
        ),
        Condition(
            bundle_id: "com.openai.chat",
            include: [],
            exclude: [],
            includeForce: [
                path("Library/Application Support/ChatGPT"),
                path("Library/Caches/ChatGPT")
            ]
        ),
        Condition(
            bundle_id: "com.openai.codex",
            include: [],
            exclude: [],
            includeForce: [
                path("Library/Application Support/Codex"),
                path("Library/Caches/Codex")
            ]
        ),
        Condition(
            bundle_id: "dev.zed.Zed",
            include: [],
            exclude: [],
            includeForce: [
                path("Library/Application Support/Zed"),
                path("Library/Caches/Zed"),
                path("Library/Logs/Zed")
            ]
        ),
        Condition(
            bundle_id: "dev.warp.Warp-Stable",
            include: [],
            exclude: [],
            includeForce: [
                path("Library/Application Support/Warp"),
                path("Library/Caches/Warp")
            ]
        ),
        Condition(
            bundle_id: "md.obsidian",
            include: [],
            exclude: [],
            includeForce: [
                path("Library/Application Support/obsidian"),
                path("Library/Caches/obsidian")
            ]
        ),
        Condition(
            bundle_id: "com.tinyspeck.slackmacgap",
            include: [],
            exclude: [],
            includeForce: [
                path("Library/Application Support/Slack"),
                path("Library/Caches/Slack"),
                path("Library/Logs/Slack")
            ]
        ),
        Condition(
            bundle_id: "com.spotify.client",
            include: [],
            exclude: [],
            includeForce: [
                path("Library/Application Support/Spotify"),
                path("Library/Caches/Spotify")
            ]
        ),
        Condition(
            bundle_id: "dev.kdrag0n.MacVirt",
            include: ["orbstack"],
            exclude: [],
            includeForce: [
                path("Library/Application Support/OrbStack"),
                path("Library/Caches/OrbStack")
            ]
        ),
    ]
}

let conditions: [Condition] = makeConditions(homeURL: FileManager.default.homeDirectoryForCurrentUser)

let skipReverse = ["apple", "temporary", "btserver", "proapps", "scripteditor", "ilife", "livefsd", "siritoday", "addressbook", "animoji", "appstore", "askpermission", "callhistory", "clouddocs", "diskimages", "dock", "facetime", "fileprovider", "instruments", "knowledge", "mobilesync", "syncservices", "homeenergyd", "icloud", "icdd", "networkserviceproxy", "familycircle", "geoservices", "installation", "passkit", "sharedimagecache", "desktop", "mbuseragent", "swiftpm", "baseband", "coresimulator", "photoslegacyupgrade", "photosupgrade", "siritts", "ipod", "globalpreferences", "apmanalytics", "apmexperiment", "avatarcache", "byhost", "contextstoreagent", "mobilemeaccounts", "mobiledocuments", "mobile", "intentbuilderc", "loginwindow", "momc", "replayd", "sharedfilelistd", "clang", "audiocomponent", "csexattrcryptoservice", "livetranscriptionagent", "sandboxhelper", "statuskitagent", "betaenrollmentd", "contentlinkingd", "diagnosticextensionsd", "gamed", "heard", "homed", "itunescloudd", "lldb", "mds", "mediaanalysisd", "metrickitd", "mobiletimerd", "proactived", "ptpcamerad", "studentd", "talagent", "watchlistd", "apptranslocation", "xcrun", "caches", "crashreporter", "trash", "pearcleaner", "amsdatamigratortool", "arfilecache", "assistant", "chromium", "cloudkit", "webkit", "databases", "diagnostic", "cache", "gamekit", "homebrew", "logi", "microsoft", "mozilla", "sync", "google", "sentinel", "hexnode", "sentry", "tvappservices", "reminders", "pbs", "notarytool", "differentialprivacy", "storeassetd", "webpush", "storedownloadd", "fsck", "crash", "python", "discrecording", "photossearch", "pylint", "jamf", "scopedbookmarkagent", "anonymous", "identifier", "isolated", "nobackup", "privacypreservingmeasurement", "symbols", "stickersd", "privatecloudcomputed", "tipsd", "controlcenter", "contactsd", "staticcheck", "index", "segment", "sparkle", "summaryevents", "launchdarkly", "identityservicesd", "embeddedbinaryvalidationutility", "comalienator88", "aaprofilepicture", "minilauncher", "jna", "automator", "locationaccessstored", "spotlight", "cef"]
