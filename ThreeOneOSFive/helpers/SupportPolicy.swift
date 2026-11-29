import Foundation

enum ExploitSupportPolicy {
    static let verifiedIOS17Range = "17.0–17.7.x"
    static let verifiedIOS18Range = "18.0–18.7.1"
    static let ios18KernelPatchedAt = "18.7.2"

    /// bad_query range on iOS 26.
    static let verifiedIOS26BadQueryRange = "26.0–26.6.1"
    /// worse_query range on iOS 26.7.x.
    static let verifiedIOS26WorseQueryRange = "26.7–26.7.2"
    /// Combined label for settings / onboarding.
    static let verifiedIOS26Range = "26.0–26.6.1 · 26.7–26.7.2"

    /// Every 27.0–27.2 build is accepted (including 27.2.1).
    static let verifiedIOS27Range = "27.0–27.2"
    /// 27.3 is build-gated only.
    static let verifiedIOS27BuildGatedRange = "27.3 beta 1 · 24C5037i"

    /// 27.3 builds where worse_query was verified. Apple patched it in beta 2.
    static let verifiedIOS27Builds: [String] = [
        "24C5037i" // iOS 27.3 beta 1
    ]

    static func supportsKernelExploit(
        major: Int,
        minor: Int,
        patch: Int,
        isA10: Bool = false
    ) -> Bool {
        guard minor >= 0, patch >= 0 else { return false }
        if isA10 && major == 17 { return false }

        if major == 17 {
            return minor <= 7
        }
        if major == 18 {
            return minor < 7 || (minor == 7 && patch <= 1)
        }
        return false
    }

    static func supportsBadQuery(major: Int, minor: Int, patch: Int) -> Bool {
        guard major == 26, minor >= 0, patch >= 0 else { return false }
        return minor < 6 || (minor == 6 && patch <= 1)
    }

    /// worse_query: iOS 26.7–26.7.2 and 27.0–27.2 unconditionally.
    /// 27.3 only for verified builds (beta 1 / 24C5037i).
    static func supportsWorseQuery(
        major: Int,
        minor: Int,
        patch: Int,
        build: String = ""
    ) -> Bool {
        guard minor >= 0, patch >= 0 else { return false }
        if major == 26 {
            return minor == 7 && patch <= 2
        }
        if major == 27 {
            if minor <= 2 {
                // 27.0, 27.1, 27.2.x (includes 27.2.1)
                return true
            }
            if minor == 3 {
                return patch == 0 && verifiedIOS27Builds.contains(build)
            }
        }
        return false
    }

    static func isIOS18KernelPatched(major: Int, minor: Int, patch: Int) -> Bool {
        guard major == 18 else { return false }
        if minor > 7 { return true }
        return minor == 7 && patch >= 2
    }

    static func isSupported(
        major: Int,
        minor: Int,
        patch: Int,
        build: String,
        isA10: Bool = false
    ) -> Bool {
        if supportsKernelExploit(major: major, minor: minor, patch: patch, isA10: isA10) {
            return true
        }
        if supportsBadQuery(major: major, minor: minor, patch: patch) {
            return true
        }
        if supportsWorseQuery(major: major, minor: minor, patch: patch, build: build) {
            return true
        }
        return false
    }
}
