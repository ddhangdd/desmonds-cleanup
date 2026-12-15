// MODIFIED for Desmond’s Cleanup from Pearcleaner Locations.swift by Alin Lupascu (alienator88).
// Reverse locations only. Added configurable roots, system opt-in and protected group containers.
// Apache 2.0 with Commons Clause. See Resources/Pearcleaner-LICENSE.txt.
//
//  Locations.swift
//  Pearcleaner
//
//  Created by Alin Lupascu on 11/10/23.
//

import Foundation

struct Scope {
    let homeURL: URL
    let systemRoot: URL
    var system: Bool
    var includeData: Bool = false
    var extraApps: [String]
    var live: Bool { systemRoot.path == "/" }
    init(homeURL: URL = FileManager.default.homeDirectoryForCurrentUser,
         systemRoot: URL = URL(fileURLWithPath: "/"), system: Bool = false, includeData: Bool = false, extraApps: [String] = []) {
        self.homeURL = homeURL.standardizedFileURL
        self.systemRoot = systemRoot.standardizedFileURL
        self.system = system
        self.includeData = includeData
        self.extraApps = extraApps
    }

    // Every listed root gets a coverage row, including optional roots that
    // were turned off. Only enabled roots can be read or used for cleanup.
    var locations: [Location] { allLocations.filter { $0.personal || system } }
    var allLocations: [Location] {
        let home = homeURL.path
        let paths = [
            "\(home)/Library/Application Scripts",
            "\(home)/Library/Application Support",
            "\(home)/Library/Application Support/Caches",
            // Skip macOS recent-document lists. Their parent is protected and these entries are never cleanup targets.
            "\(home)/Library/Containers",
            "\(home)/Library/Caches",
            "\(home)/Library/HTTPStorages",
            "\(home)/Library/Internet Plug-Ins",
            "\(home)/Library/LaunchAgents",
            "\(home)/Library/Logs",
            "\(home)/Library/Preferences",
            "\(home)/Library/PreferencePanes",
            "\(home)/Library/Preferences/ByHost",
            "\(home)/Library/Saved Application State",
            "\(home)/Library/WebKit",
            "\(home)/Library/Group Containers",
            "\(home)/Library/Application Support/CrashReporter",
            "\(home)/Library/Logs/DiagnosticReports",
            "\(home)/Library/QuickLook",
            "\(home)/Library/Services",
            "\(home)/Library/Spotlight",
            "\(home)/Library/Screen Savers",
            "/Users/Shared/Library/Application Support",
            "/Library/Application Support",
            "/Library/Application Support/CrashReporter",
            "/Library/Internet Plug-Ins",
            "/Library/LaunchAgents",
            "/Library/LaunchDaemons",
            "/Library/PrivilegedHelperTools",
            "/Library/Caches",
            "/Library/Logs",
            "/Library/Preferences",
            "/Library/QuickLook",
            "/Library/Services",
            "/Library/Spotlight"
        ]
        return paths.map { path in
            let personal = path.hasPrefix(home + "/Library/")
            let relative = personal ? String(path.dropFirst(home.count + 9)) : path
            let url = personal ? URL(fileURLWithPath: path) : systemRoot.appendingPathComponent(String(path.dropFirst()))
            return Location(url: url, kind: relative, personal: personal)
        }
    }

    var appRoots: [URL] {
        let personalRoots = [
            "Applications",
            "Library/QuickLook",
            "Library/Services",
            "Library/Spotlight",
            "Library/Screen Savers",
            "Library/PreferencePanes",
            "Library/Internet Plug-Ins",
            "Library/Audio/Plug-Ins",
            "Library/Input Methods",
            "Library/ColorPickers",
            "Library/Automator"
        ].map { homeURL.appendingPathComponent($0) }
        let systemRoots = [
            "Applications",
            "System/Applications",
            "System/Cryptexes/App/System/Applications",
            "System/Library/CoreServices",
            "System/Library/PreferencePanes",
            "Library/PreferencePanes",
            "Library/Internet Plug-Ins",
            "Library/SystemExtensions",
            "Library/PrivilegedHelperTools",
            "Library/QuickLook",
            "Library/Services",
            "Library/Spotlight",
            "Library/Screen Savers",
            "Library/Audio/Plug-Ins",
            "Library/Input Methods",
            "Library/ColorPickers",
            "Library/Automator"
        ].map { systemRoot.appendingPathComponent($0) }
        let roots = personalRoots + systemRoots + extraApps.map { URL(fileURLWithPath: $0) }
        var seen = Set<String>()
        return roots.filter { seen.insert($0.standardizedFileURL.path).inserted }
    }
}

struct Location: Hashable {
    let url: URL
    let kind: String
    let personal: Bool
    var label: String { url.lastPathComponent }
    var extensionRoot: Bool { ["QuickLook","Spotlight","Services","Screen Savers"].contains(label) }
    var reportsOnly: Bool { ["Application Support/CrashReporter", "Logs/DiagnosticReports", "/Library/Application Support/CrashReporter"].contains(kind) }
    var sharedAudit: Bool { ["/Library/Caches","/Library/Logs","/Library/Preferences"].contains(kind) }
    var launchAudit: Bool { ["LaunchAgents", "/Library/LaunchAgents", "/Library/LaunchDaemons"].contains(kind) }
    var byHostAudit: Bool { kind == "Preferences/ByHost" }
    var readOnlySupportAudit: Bool { ["/Library/Application Support", "/Users/Shared/Library/Application Support"].contains(kind) }
    var permitsReview: Bool {
        personal && ["Caches","Application Support","Application Support/Caches","Logs","Preferences","Saved Application State",
                     "WebKit","HTTPStorages","Application Scripts","Containers"].contains(kind)
    }
    var disposable: Bool { ["Caches","Logs","Saved Application State","Application Support/Caches"].contains(kind) }
}
