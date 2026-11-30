import Foundation

public struct WorkspaceStore: Sendable {
    public static let allowedExtensions: Set<String> = ["txt", "md", "json", "csv", "pdf", "png", "jpg", "jpeg", "heic"]
    public static let defaultLimit = 25 * 1024 * 1024
    private let root: URL
    private let maximumBytes: Int
    private var fm: FileManager { .default }

    public enum StoreError: LocalizedError {
        case unsupported, tooLarge, alreadyExists, invalidRoot, invalidFile
        public var errorDescription: String? {
            switch self {
            case .unsupported: return "Choose a text file, PDF, or supported image."
            case .tooLarge: return "This file exceeds the workspace size limit."
            case .alreadyExists: return "A file with the same name already exists."
            case .invalidRoot: return "The local workspace isn't available."
            case .invalidFile: return "The workspace file isn't available."
            }
        }
    }

    public init(root: URL, maximumBytes: Int = Self.defaultLimit) {
        self.root = root.standardizedFileURL
        self.maximumBytes = max(0, min(maximumBytes, Self.defaultLimit))
    }

    public func list() throws -> [URL] {
        try prepare()
        return try fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey], options: [.skipsHiddenFiles])
            .filter { (try? regular($0)) == true }
            .filter { Self.isAllowed($0.lastPathComponent) }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    public func importFile(_ source: URL) throws {
        try prepare()
        let name = source.lastPathComponent
        guard source.isFileURL, Self.isAllowed(name), try regular(source) else { throw StoreError.unsupported }
        if let size = try source.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > maximumBytes {
            throw StoreError.tooLarge
        }
        let destination = root.appendingPathComponent(name, isDirectory: false)
        guard !fm.fileExists(atPath: destination.path), (try? fm.destinationOfSymbolicLink(atPath: destination.path)) == nil else {
            throw StoreError.alreadyExists
        }
        // Read only from the user-selected URL; never keep its external URL or a bookmark.
        let file = try FileHandle(forReadingFrom: source)
        defer { try? file.close() }
        var data = Data()
        while data.count <= maximumBytes {
            guard let chunk = try file.read(upToCount: min(64 * 1024, maximumBytes + 1 - data.count)), !chunk.isEmpty else { break }
            data.append(chunk)
        }
        guard data.count <= maximumBytes else { throw StoreError.tooLarge }
        try data.write(to: destination, options: [.withoutOverwriting, .completeFileProtection])
    }

    public func remove(named name: String) throws {
        try prepare()
        guard Self.isAllowed(name) else { throw StoreError.invalidFile }
        let target = root.appendingPathComponent(name, isDirectory: false)
        guard try regular(target) else { throw StoreError.invalidFile }
        try fm.removeItem(at: target)
    }

    public static func isAllowed(_ name: String) -> Bool {
        guard !name.isEmpty, name.utf8.count <= 255, !name.hasPrefix("."),
              !name.contains("/"), !name.contains("\\"),
              name.rangeOfCharacter(from: .controlCharacters) == nil else { return false }
        return allowedExtensions.contains((name as NSString).pathExtension.lowercased())
    }

    private func prepare() throws {
        guard root.isFileURL, (try? fm.destinationOfSymbolicLink(atPath: root.path)) == nil else {
            throw StoreError.invalidRoot
        }
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        let values = try root.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard values.isDirectory == true, values.isSymbolicLink != true else { throw StoreError.invalidRoot }
    }

    private func regular(_ url: URL) throws -> Bool {
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        return values.isRegularFile == true && values.isSymbolicLink != true
    }
}
