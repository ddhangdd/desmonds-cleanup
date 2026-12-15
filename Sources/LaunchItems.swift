import Foundation
import Darwin

/// Safe, read-only LaunchAgent and LaunchDaemon property list inspector.
/// Reads bounded regular files without following links or executing binaries.
enum LaunchItems {
    enum Status: Equatable {
        case live(executableName: String, label: String?)
        case missing(executablePath: String, label: String?)
        case unverified(label: String?)
    }

    private static let limit = 256 * 1024

    static func inspect(_ url: URL, stamp: Stamp) -> Status {
        guard stamp.regular, stamp.links == 1, stamp.bytes > 0, stamp.bytes <= limit,
              let plist = read(url) else {
            return .unverified(label: nil)
        }
        let rawLabel = (plist["Label"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let label = rawLabel.flatMap { value -> String? in
            let cleaned = sanitize(value, maxLength: 200)
            return cleaned.isEmpty ? nil : cleaned
        }

        let program: String? = {
            if let direct = plist["Program"] as? String, !direct.isEmpty {
                return direct
            }
            if let args = plist["ProgramArguments"] as? [String], let first = args.first, !first.isEmpty {
                return first
            }
            return nil
        }()

        guard let execPath = program,
              execPath.hasPrefix("/"),
              !execPath.contains("\0"),
              !execPath.split(separator: "/").contains("..") else {
            return .unverified(label: label)
        }

        let rawURL = URL(fileURLWithPath: execPath)
        let resolvedURL = rawURL.resolvingSymlinksInPath()
        if rawURL.pathComponents.contains(".Trash") || rawURL.pathComponents.contains(".Trashes") ||
           resolvedURL.pathComponents.contains(".Trash") || resolvedURL.pathComponents.contains(".Trashes") {
            return .missing(executablePath: sanitize(execPath, maxLength: 256), label: label)
        }

        do {
            let target = try Stamp(resolvedURL.path)
            if target.regular && fm.isExecutableFile(atPath: resolvedURL.path) {
                let name = sanitize(resolvedURL.lastPathComponent, maxLength: 100)
                return .live(executableName: name, label: label)
            }
            var info = stat()
            if stat(resolvedURL.path, &info) != 0 && (errno == ENOENT || errno == ENOTDIR) {
                return .missing(executablePath: sanitize(execPath, maxLength: 256), label: label)
            }
            return .unverified(label: label)
        } catch let error as NSError
            where error.domain == NSPOSIXErrorDomain && (error.code == Int(ENOENT) || error.code == Int(ENOTDIR)) {
            return .missing(executablePath: sanitize(execPath, maxLength: 256), label: label)
        } catch {
            return .unverified(label: label)
        }
    }

    private static func read(_ url: URL) -> [String: Any]? {
        // Refuse links anywhere in a launch plist path and cap the actual read
        // as well as the metadata check. Nothing named by the plist is ever run.
        let fd = open(url.path, O_RDONLY | O_NOFOLLOW_ANY | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { return nil }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: false)
        guard let data = try? file.read(upToCount: limit + 1), !data.isEmpty, data.count <= limit else { return nil }
        return try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any]
    }

    private static func sanitize(_ text: String, maxLength: Int) -> String {
        let cleaned = text.components(separatedBy: .controlCharacters).joined()
        return String(cleaned.prefix(maxLength))
    }
}
