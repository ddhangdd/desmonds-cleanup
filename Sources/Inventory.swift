import AppKit
import Darwin
import Security

// Only metadata and signing information are used. No code is launched.
struct AppInventory {
    let scope: Scope
    let stop: StopFlag

    private enum QueueKind {
        case standard
        case frameworks
        case frameworkCurrent
        case launchPlists(appName: String?, teamId: String?)
    }

    private let bundleTypes: Set<String> = [
        "app", "appex", "xpc", "service", "plugin", "bundle", "prefpane",
        "systemextension", "dext", "qlgenerator", "saver", "mdimporter", "workflow",
        "component", "vst", "vst3", "clap", "action", "colorpicker", "audioplugin"
    ]
    private let insideBundle = [
        "PlugIns", "Extensions", "Library/LoginItems", "Library/LaunchServices",
        "Library/SystemExtensions", "XPCServices", "Helpers", "Frameworks",
        "Library/Spotlight", "Library/QuickLook", "Library/Automator",
        "Library/LaunchAgents", "Library/LaunchDaemons"
    ]
    private static let launchPlistLimit = 256 * 1024
    private static let infoPlistLimit = 2 * 1024 * 1024

    private static func nonEmpty(_ value: Any?) -> String? {
        guard let raw = value as? String else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func isReverseDNS(_ name: String) -> Bool {
        name.range(of: #"^[A-Za-z][A-Za-z0-9-]*(\.[A-Za-z0-9_-]+){2,}$"#, options: .regularExpression) != nil
    }

    private static func readPlist(_ url: URL, maxBytes: Int) -> [String: Any]? {
        let fd = open(url.path, O_RDONLY | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        return readPlist(fd: fd, maxBytes: maxBytes)
    }

    private static func readLaunchPlist(in dir: URL, filename: String, maxBytes: Int) -> [String: Any]? {
        let dirfd = open(dir.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard dirfd >= 0 else { return nil }
        defer { close(dirfd) }
        let fd = openat(dirfd, filename, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        return readPlist(fd: fd, maxBytes: maxBytes)
    }

    private static func readPlist(fd: Int32, maxBytes: Int) -> [String: Any]? {
        var info = stat()
        guard fstat(fd, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG else { return nil }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: false)
        guard let data = try? file.read(upToCount: maxBytes + 1), data.count <= maxBytes else { return nil }
        return (try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)) as? [String: Any]
    }

    private static func readInfoPlist(for bundle: URL) -> [String: Any] {
        let resolvedBundle = bundle.resolvingSymlinksInPath().standardizedFileURL.path
        let candidates = [
            bundle.appendingPathComponent("Contents/Info.plist"),
            bundle.appendingPathComponent("WrappedBundle/Info.plist"),
            bundle.appendingPathComponent("Info.plist")
        ]
        var fallback: [String: Any] = [:]
        for candidate in candidates {
            let resolvedCandidate = candidate.resolvingSymlinksInPath().standardizedFileURL.path
            guard resolvedCandidate.hasPrefix(resolvedBundle + "/") else { continue }
            if let dict = readPlist(candidate, maxBytes: infoPlistLimit) {
                if nonEmpty(dict["CFBundleIdentifier"]) != nil {
                    return dict
                }
                if fallback.isEmpty && !dict.isEmpty {
                    fallback = dict
                }
            }
        }
        return fallback
    }

    private static func realSubdirectory(_ base: URL, _ relativePath: String) -> URL? {
        var current = base
        guard (try? Stamp(current.path))?.directory == true else { return nil }
        for part in relativePath.split(separator: "/") {
            current = current.appendingPathComponent(String(part))
            guard (try? Stamp(current.path))?.directory == true else { return nil }
        }
        return current
    }

    private func signingInfo(_ url: URL) -> [String: Any] {
        guard scope.live else { return [:] }
        var code: SecStaticCode?
        var details: CFDictionary?
        guard SecStaticCodeCreateWithPath(url as CFURL, SecCSFlags(), &code) == errSecSuccess, let code,
              SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &details) == errSecSuccess,
              let signing = details as? [String: Any] else { return [:] }
        return signing
    }

    private func groups(_ signing: [String: Any]) -> [String] {
        guard let rights = signing[kSecCodeInfoEntitlementsDict as String] as? [String: Any] else { return [] }
        return (rights["com.apple.security.application-groups"] as? [String] ?? []) +
               (rights["com.apple.security.temporary-exception.shared-preference.read-only"] as? [String] ?? []) +
               (rights["com.apple.security.temporary-exception.shared-preference.read-write"] as? [String] ?? [])
    }

    private func expectedResolvedPath(for root: URL) -> String {
        let std = root.standardizedFileURL.path
        let homePrefix = scope.homeURL.path + "/"
        if std.hasPrefix(homePrefix) {
            let rel = String(std.dropFirst(homePrefix.count))
            return scope.homeURL.resolvingSymlinksInPath().standardizedFileURL.appendingPathComponent(rel).path
        }
        if scope.systemRoot.path == "/" {
            return std
        }
        let sysPrefix = scope.systemRoot.path + "/"
        if std.hasPrefix(sysPrefix) {
            let rel = String(std.dropFirst(sysPrefix.count))
            return scope.systemRoot.resolvingSymlinksInPath().standardizedFileURL.appendingPathComponent(rel).path
        }
        return std
    }

    func collect() throws -> Inventory {
        var result = Inventory()
        var seen = Set<String>()
        var seenBundles = Set<String>()
        let roots = scope.appRoots
        let extraSet = Set(scope.extraApps.map { URL(fileURLWithPath: $0).standardizedFileURL.path })
        var queue: [(URL, Int, QueueKind, String)] = roots.map { ($0, 0, .standard, $0.standardizedFileURL.path) }
        var cursor = 0
        var rootsSeen = Set<String>()
        func record(_ path: String, _ status: ScanStatus, _ detail: String) {
            result.coverage.append(CoverageRow(path, status, detail))
            rootsSeen.insert(path)
        }
        func note(_ path: String, _ error: Error) {
            let status = ScanStatus.classify(error)
            let stdPath = URL(fileURLWithPath: path).standardizedFileURL.path
            let optional = status == .missing && !extraSet.contains(stdPath)
            record(path, status, optional ? "Standard folder is absent." : error.localizedDescription)
            if !optional { result.gaps.append(path + " — " + error.localizedDescription) }
        }
        func inspectBundle(_ item: URL, ext: String, depth: Int, rootPath: String) {
            let resolvedBundle = item.resolvingSymlinksInPath().standardizedFileURL.path
            guard seenBundles.insert(resolvedBundle).inserted else { return }
            let contents = item.appendingPathComponent("Contents")
            let signature = signingInfo(item)
            let info = Self.readInfoPlist(for: item)
            var discoveredName: String?
            let teamId = Self.nonEmpty(signature[kSecCodeInfoTeamIdentifier as String])
            // Some Apple bundles have no Info.plist at all. Their signing
            // identifier still lets us protect their files.
            if let id = Self.nonEmpty(info["CFBundleIdentifier"]) ?? Self.nonEmpty(signature[kSecCodeInfoIdentifier as String]) {
                let bundleName = Self.nonEmpty(info["CFBundleName"])
                let displayName = Self.nonEmpty(info["CFBundleDisplayName"])
                let executableName = Self.nonEmpty(info["CFBundleExecutable"])
                let fileName = Self.nonEmpty(item.deletingPathExtension().lastPathComponent)
                let name = bundleName ?? displayName ?? fileName ?? id
                discoveredName = name
                var seenNames: Set<String> = [name]
                var alternateNames: [String] = []
                for candidate in [displayName, executableName, bundleName, fileName].compactMap({ $0 }) {
                    if seenNames.insert(candidate).inserted {
                        alternateNames.append(candidate)
                    }
                }
                let access = groups(signature)
                result.apps.append(AppRecord(
                    bundleIdentifier: id,
                    appName: name,
                    entitlements: access,
                    alternateNames: alternateNames,
                    teamIdentifier: teamId,
                    executableName: executableName,
                    sourceRoot: rootPath
                ))
            } else if ext == "app" {
                record(item.path, .partial, "Could not identify this app.")
                result.gaps.append("Could not identify " + item.path)
            }
            if ext == "app" || ext == "appex" || ext == "xpc" {
                for path in insideBundle {
                    guard let folder = Self.realSubdirectory(contents, path) else { continue }
                    let nextKind: QueueKind
                    switch path {
                    case "Frameworks":
                        nextKind = .frameworks
                    case "Library/LaunchAgents", "Library/LaunchDaemons":
                        nextKind = .launchPlists(appName: discoveredName, teamId: teamId)
                    default:
                        nextKind = .standard
                    }
                    queue.append((folder, depth + 1, nextKind, rootPath))
                }
                let wrapped = item.appendingPathComponent("WrappedBundle")
                let resolvedWrapped = wrapped.resolvingSymlinksInPath().standardizedFileURL.path
                if resolvedWrapped.hasPrefix(resolvedBundle + "/") {
                    let wrappedURL = URL(fileURLWithPath: resolvedWrapped)
                    for path in ["PlugIns", "Extensions"] {
                        if let folder = Self.realSubdirectory(wrappedURL, path) {
                            queue.append((folder, depth + 1, .standard, rootPath))
                        }
                    }
                }
            }
        }

        while cursor < queue.count {
            let (dir, depth, kind, rootPath) = queue[cursor]
            cursor += 1
            try stop.check()
            let key = dir.resolvingSymlinksInPath().standardizedFileURL.path
            if depth == 0 {
                let stdDir = dir.standardizedFileURL.path
                let isSystemCryptex = scope.live &&
                    stdDir == "/System/Cryptexes/App/System/Applications" &&
                    key == "/System/Volumes/Preboot/Cryptexes/App/System/Applications"
                if key != expectedResolvedPath(for: dir) && !extraSet.contains(stdDir) && !isSystemCryptex {
                    record(dir.path, .skipped, "This app folder is redirected.")
                    continue
                }
            }
            guard seen.insert(key).inserted else {
                if depth == 0 { record(dir.path, .skipped, "Already covered by another app folder.") }
                continue
            }
            if depth > 12 || seen.count > 30000 {
                record(dir.path, .partial, "App folder traversal limit reached.")
                result.gaps.append("Application directory limit reached in " + dir.path)
                if seen.count > 30000 { break }
                continue
            }
            let items: [URL]
            do {
                items = try fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey], options: [.skipsHiddenFiles])
            } catch {
                note(dir.path, error)
                continue
            }
            if depth == 0 { record(dir.path, .scanned, "Opened for installed app and extension discovery.") }

            switch kind {
            case .launchPlists(let parentAppName, let parentTeamId):
                for item in items {
                    try stop.check()
                    guard item.pathExtension.lowercased() == "plist",
                          !item.lastPathComponent.hasPrefix("."),
                          let itemStamp = try? Stamp(item.path), itemStamp.regular,
                          itemStamp.bytes > 0, itemStamp.bytes <= Self.launchPlistLimit,
                          let plist = Self.readLaunchPlist(
                              in: dir,
                              filename: item.lastPathComponent,
                              maxBytes: Self.launchPlistLimit
                          ) else { continue }
                    var associated: [String] = []
                    if let single = Self.nonEmpty(plist["AssociatedBundleIdentifiers"]) {
                        associated = [single]
                    } else if let list = plist["AssociatedBundleIdentifiers"] as? [String] {
                        associated = list.compactMap { Self.nonEmpty($0) }
                    }
                    if let label = Self.nonEmpty(plist["Label"]) {
                        result.apps.append(AppRecord(
                            bundleIdentifier: label,
                            appName: parentAppName ?? label,
                            entitlements: associated,
                            alternateNames: [],
                            teamIdentifier: parentTeamId,
                            sourceRoot: rootPath
                        ))
                    } else if !associated.isEmpty {
                        for assoc in associated {
                            result.apps.append(AppRecord(
                                bundleIdentifier: assoc,
                                appName: parentAppName ?? assoc,
                                entitlements: [],
                                alternateNames: [],
                                teamIdentifier: parentTeamId,
                                sourceRoot: rootPath
                            ))
                        }
                    }
                }

            case .frameworkCurrent:
                for item in items {
                    try stop.check()
                    let name = item.lastPathComponent
                    let ext = item.pathExtension.lowercased()
                    if (name == "Helpers" || name == "XPCServices") && (try? Stamp(item.path))?.directory == true {
                        queue.append((item, depth + 1, .standard, rootPath))
                    } else if ext == "app" || ext == "xpc" {
                        inspectBundle(item, ext: ext, depth: depth, rootPath: rootPath)
                    }
                }

            case .standard, .frameworks:
                let isHelperDir = dir.lastPathComponent == "PrivilegedHelperTools" || dir.lastPathComponent == "LaunchServices"
                let inspectFrameworks: Bool
                if case .frameworks = kind { inspectFrameworks = true } else { inspectFrameworks = false }
                for item in items {
                    try stop.check()
                    if isHelperDir,
                       !item.lastPathComponent.hasPrefix("."),
                       let itemStamp = try? Stamp(item.path), itemStamp.regular {
                        let helperFileName = item.lastPathComponent
                        if scope.live {
                            let signature = signingInfo(item)
                            if let id = Self.nonEmpty(signature[kSecCodeInfoIdentifier as String]) {
                                let embedded = signature[kSecCodeInfoPList as String] as? [String: Any]
                                let helperName = Self.nonEmpty(embedded?["CFBundleName"]) ??
                                    Self.nonEmpty(embedded?["CFBundleDisplayName"]) ??
                                    helperFileName
                                let alternates = helperName == helperFileName ? [] : [helperFileName]
                                let access = groups(signature)
                                let teamId = Self.nonEmpty(signature[kSecCodeInfoTeamIdentifier as String])
                                result.apps.append(AppRecord(
                                    bundleIdentifier: id,
                                    appName: helperName,
                                    entitlements: access,
                                    alternateNames: alternates,
                                    teamIdentifier: teamId,
                                    executableName: helperFileName,
                                    sourceRoot: rootPath
                                ))
                            }
                        } else if Self.isReverseDNS(helperFileName) {
                            result.apps.append(AppRecord(
                                bundleIdentifier: helperFileName,
                                appName: helperFileName,
                                executableName: helperFileName,
                                sourceRoot: rootPath
                            ))
                        }
                        continue
                    }

                    let ext = item.pathExtension.lowercased()
                    if bundleTypes.contains(ext) {
                        inspectBundle(item, ext: ext, depth: depth, rootPath: rootPath)
                        continue
                    }

                    if inspectFrameworks && ext == "framework" {
                        if (try? Stamp(item.path))?.directory == true {
                            let resolvedFramework = item.resolvingSymlinksInPath().standardizedFileURL.path
                            let current = item.appendingPathComponent("Versions/Current")
                            let resolvedCurrent = current.resolvingSymlinksInPath().standardizedFileURL.path
                            if resolvedCurrent.hasPrefix(resolvedFramework + "/"),
                               (try? Stamp(resolvedCurrent))?.directory == true {
                                queue.append((URL(fileURLWithPath: resolvedCurrent), depth + 1, .frameworkCurrent, rootPath))
                            }
                        }
                        continue
                    }

                    let props = try? item.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
                    if props?.isDirectory == true && props?.isSymbolicLink != true &&
                        !["framework", "kext", "lproj", "dsym", "photoslibrary", "playground", "xcodeproj"].contains(ext) {
                        queue.append((item, depth + 1, .standard, rootPath))
                    }
                }
            }
        }
        for dir in roots where !rootsSeen.contains(dir.path) {
            record(dir.path, .skipped, "Inventory stopped before this root was reached.")
        }
        if scope.live {
            for app in NSWorkspace.shared.runningApplications {
                guard let id = app.bundleIdentifier, !id.isEmpty else { continue }
                let appName = Self.nonEmpty(app.localizedName) ?? id
                if let bundleURL = app.bundleURL {
                    let resolved = bundleURL.resolvingSymlinksInPath().standardizedFileURL.path
                    if !seenBundles.contains(resolved) && !seen.contains(resolved) {
                        seenBundles.insert(resolved)
                        let signature = signingInfo(bundleURL)
                        let access = groups(signature)
                        let teamId = Self.nonEmpty(signature[kSecCodeInfoTeamIdentifier as String])
                        let fileName = Self.nonEmpty(bundleURL.deletingPathExtension().lastPathComponent)
                        let alternates = fileName.flatMap { $0 == appName ? nil : [$0] } ?? []
                        result.apps.append(AppRecord(
                            bundleIdentifier: id,
                            appName: appName,
                            entitlements: access,
                            alternateNames: alternates,
                            teamIdentifier: teamId
                        ))
                        continue
                    }
                }
                result.apps.append(AppRecord(bundleIdentifier: id, appName: appName))
            }
        }
        if result.apps.isEmpty { result.gaps.append("No applications could be identified. Check the app folders.") }
        return result
    }

    static func registered(_ id: String) -> String? {
        let urls = NSWorkspace.shared.urlsForApplications(withBundleIdentifier: id)
        return urls.first { !$0.pathComponents.contains(".Trash") && !$0.pathComponents.contains(".Trashes") && fm.fileExists(atPath: $0.path) }?.lastPathComponent
    }
}
