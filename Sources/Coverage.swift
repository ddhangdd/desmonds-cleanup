import Foundation

enum ScanStatus: String, CaseIterable {
    case denied = "No access", failed = "Error", partial = "Partial", skipped = "Skipped"
    case missing = "Not found", scanned = "Scanned"

    var needsAttention: Bool { self == .denied || self == .failed || self == .partial }

    static func classify(_ error: Error) -> Self {
        var e = error as NSError
        for _ in 0..<4 {
            if e.domain == NSPOSIXErrorDomain {
                switch e.code {
                case Int(ENOENT): return .missing
                case Int(EACCES), Int(EPERM): return .denied
                default: break
                }
            }
            if e.domain == NSCocoaErrorDomain {
                switch e.code {
                case NSFileNoSuchFileError, NSFileReadNoSuchFileError: return .missing
                case NSFileReadNoPermissionError: return .denied
                default: break
                }
            }
            guard let underlying = e.userInfo[NSUnderlyingErrorKey] as? NSError else { break }
            e = underlying
        }
        return .failed
    }
}

struct CoverageRow: Identifiable {
    let path: String
    let status: ScanStatus
    let detail: String
    var id: String { path }
    var shortPath: String { (path as NSString).abbreviatingWithTildeInPath }
    init(_ path: String, _ status: ScanStatus, _ detail: String) {
        self.path = path
        self.status = status
        self.detail = detail
    }

    init(path: String, error: Error) {
        let status = ScanStatus.classify(error)
        self.init(path, status, status == .missing ? "Folder was absent at scan time." : error.localizedDescription)
    }
}

extension Report {
    var textReport: String {
        var text = ["Desmond’s Cleanup · \(date.formatted())",
                    "\(visited) Library folders opened · \(entriesChecked) entries checked · \(inventory.names.count) app identifiers",
                    "Library coverage"]
        func append(_ row: CoverageRow) {
            text.append("\(row.status.rawValue)\t\(row.path)\t\(row.detail)")
        }
        coverage.forEach(append)
        text.append("App inventory")
        inventory.coverage.forEach(append)
        if !issues.isEmpty {
            text.append("Scan issues")
            text.append(contentsOf: issues)
        }
        return text.joined(separator:"\n")
    }
}
