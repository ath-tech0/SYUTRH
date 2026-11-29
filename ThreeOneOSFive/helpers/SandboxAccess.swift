import Foundation

enum SandboxBackend: String {
    case kernel
    case badQuery
    case worseQuery
    case unsupported

    var displayName: String {
        switch self {
        case .kernel: return "kernel"
        case .badQuery: return "bad_query"
        case .worseQuery: return "worse_query"
        case .unsupported: return "unsupported"
        }
    }
}

/// Single entry point for container grants. On iOS 27.x / 26.7+ this routes
/// through worse_query (needs an App Group at signing time).
enum SandboxAccess {
    static var backend: SandboxBackend {
        let v = AppInfo.versionTuple
        if ExploitSupportPolicy.supportsKernelExploit(
            major: v.major,
            minor: v.minor,
            patch: v.patch
        ) {
            return .kernel
        }
        if ExploitSupportPolicy.supportsWorseQuery(
            major: v.major,
            minor: v.minor,
            patch: v.patch,
            build: AppInfo.osBuild
        ) {
            return .worseQuery
        }
        if ExploitSupportPolicy.supportsBadQuery(
            major: v.major,
            minor: v.minor,
            patch: v.patch
        ) {
            return .badQuery
        }
        return .unsupported
    }

    static var hasAppGroup: Bool {
        worse_query_app_group() != nil
    }

    static func recoverIfNeeded() {
        guard backend == .worseQuery else { return }
        _ = worse_query_recover()
    }

    static func grant(path: String, writable: Bool = false) -> Int64 {
        switch backend {
        case .kernel:
            return -1
        case .badQuery:
            let clean = path.hasSuffix("/") ? String(path.dropLast()) : path
            var pathC = clean.utf8CString.map { Int8($0) }
            return bad_query(&pathC, true, nil, false)
        case .worseQuery:
            let clean = path.hasSuffix("/") ? String(path.dropLast()) : path
            return clean.withCString { cPath in
                if writable {
                    return worse_query_grant_ex(cPath, 1)
                }
                return worse_query_grant(cPath)
            }
        case .unsupported:
            return -1
        }
    }

    static func release(_ handle: Int64) {
        guard handle >= 0 else { return }
        switch backend {
        case .kernel, .unsupported:
            break
        case .badQuery:
            bad_query_release(handle)
        case .worseQuery:
            worse_query_release(handle)
        }
    }
}
