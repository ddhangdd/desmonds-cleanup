import Foundation
import Darwin

/// Evidence collected during the existing walk of a candidate. A single live
/// registration protects the whole folder, including other browser profiles.
struct NativeMessagingHosts {
    private struct Manifest: Decodable {
        let path: String
    }
    private static let limit = 256 * 1024
    private static let folder = "NativeMessagingHosts"
    private var found: String?
    private var unresolved = false

    var verdict: Verdict? {
        if let found {
            return Verdict(.protected, "A NativeMessagingHosts registration points to the installed browser helper “\(found)”. Removing this folder would remove that connection even if the browser is gone.")
        }
        if unresolved {
            return Verdict(.review, "Desmond’s Cleanup couldn’t verify a NativeMessagingHosts registration. The helper may be missing or the registration may be unreadable. Inspect this folder in Finder only.")
        }
        return nil
    }

    mutating func probeStandardLocations(under root: URL, rootDevice: dev_t) {
        guard found == nil else { return }
        var probedDirectInode: ino_t?
        let direct = root.appendingPathComponent(Self.folder)
        if let directStamp = try? Stamp(direct.path), directStamp.device == rootDevice {
            probedDirectInode = directStamp.inode
            probeFolder(direct, stamp: directStamp, rootDevice: rootDevice)
            if found != nil { return }
        }
        guard let children = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [], options: []) else {
            return
        }
        for child in children {
            if found != nil { return }
            guard let childStamp = try? Stamp(child.path), childStamp.device == rootDevice else { continue }
            if child.lastPathComponent.caseInsensitiveCompare(Self.folder) == .orderedSame {
                if probedDirectInode != childStamp.inode {
                    probeFolder(child, stamp: childStamp, rootDevice: rootDevice)
                }
                continue
            }
            guard childStamp.directory else { continue }
            let nested = child.appendingPathComponent(Self.folder)
            if let nestedStamp = try? Stamp(nested.path), nestedStamp.device == rootDevice {
                probeFolder(nested, stamp: nestedStamp, rootDevice: rootDevice)
            }
        }
    }

    private mutating func probeFolder(_ dir: URL, stamp: Stamp, rootDevice: dev_t) {
        observe(dir, stamp: stamp)
        guard found == nil, stamp.directory else { return }
        guard let entries = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [], options: []) else {
            unresolved = true
            return
        }
        for entry in entries {
            if found != nil { return }
            guard let entryStamp = try? Stamp(entry.path), entryStamp.device == rootDevice else {
                if entry.pathExtension.lowercased() == "json" { unresolved = true }
                continue
            }
            observe(entry, stamp: entryStamp)
        }
    }

    mutating func observe(_ url: URL, stamp: Stamp) {
        guard found == nil else { return }
        if !stamp.directory && !stamp.regular &&
            url.lastPathComponent.caseInsensitiveCompare(Self.folder) == .orderedSame {
            // Never follow a linked registration directory.
            unresolved = true
            return
        }
        guard url.pathExtension.lowercased() == "json",
              url.deletingLastPathComponent().lastPathComponent.caseInsensitiveCompare(Self.folder) == .orderedSame else { return }
        guard stamp.regular, stamp.bytes > 0, stamp.bytes <= Self.limit,
              let manifest = Self.read(url),
              manifest.path.hasPrefix("/"), !manifest.path.contains("\0"),
              !manifest.path.split(separator: "/").contains(".."),
              let name = Self.executableName(manifest.path) else {
            unresolved = true
            return
        }
        found = name
    }

    private static func read(_ url: URL) -> Manifest? {
        // Refuse links anywhere in a manifest path and cap the actual read as
        // well as the metadata check. Nothing named by the JSON is ever run.
        let fd = open(url.path, O_RDONLY | O_NOFOLLOW_ANY | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { return nil }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: false)
        guard let data = try? file.read(upToCount: limit + 1), data.count <= limit else { return nil }
        return try? JSONDecoder().decode(Manifest.self, from: data)
    }

    private static func executableName(_ path: String) -> String? {
        // A helper may live outside an .app (for example, in a plug-in cache).
        // Resolve installed helper links, but don't treat trashed helpers as live.
        let url = URL(fileURLWithPath: path).resolvingSymlinksInPath()
        guard !url.pathComponents.contains(".Trash"), !url.pathComponents.contains(".Trashes"),
              let target = try? Stamp(url.path), target.regular, fm.isExecutableFile(atPath: url.path) else { return nil }
        let name = url.lastPathComponent.components(separatedBy: .controlCharacters).joined()
        return String(name.prefix(100))
    }
}
