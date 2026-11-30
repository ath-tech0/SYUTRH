import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

public struct WorkspaceStore: Sendable {
    public static let allowedExtensions: Set<String> = ["txt", "md", "json", "csv", "pdf", "png", "jpg", "jpeg", "heic"]
    public static let defaultLimit = 25 * 1024 * 1024
    private let root: URL
    private let maximumBytes: Int
    private var fm: FileManager { .default }

    public enum StoreError: LocalizedError {
        case unsupported, invalidContents, tooLarge, alreadyExists, invalidRoot, invalidFile
        public var errorDescription: String? {
            switch self {
            case .unsupported: return "Choose a text file, PDF, or supported image."
            case .invalidContents: return "The file is damaged or its contents don’t match its file type."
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
        guard Self.matchesContents(data, extension: source.pathExtension.lowercased()) else { throw StoreError.invalidContents }
        try data.write(to: destination, options: [.withoutOverwriting, .completeFileProtection])
    }

    private static func matchesContents(_ data: Data, extension ext: String) -> Bool {
        switch ext {
        case "pdf":
            guard data.starts(with: Data("%PDF-".utf8)), let provider = CGDataProvider(data: data as CFData),
                  let document = CGPDFDocument(provider) else { return false }
            return !document.isUnlocked || (document.numberOfPages > 0 && document.page(at: 1) != nil)
        case "png", "jpg", "jpeg", "heic":
            guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                  let identifier = CGImageSourceGetType(source), let actualType = UTType(identifier as String),
                  CGImageSourceGetCount(source) > 0,
                  CGImageSourceGetStatus(source) == .statusComplete,
                  CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete else { return false }
            let expected: UTType = ext == "png" ? .png : ext == "heic" ? .heic : .jpeg
            return actualType.conforms(to: expected)
        case "json":
            return (try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])) != nil
        case "txt", "md", "csv":
            // CSV dialects vary; verify the bytes are text without enforcing a particular delimiter.
            let encoding: String.Encoding = data.starts(with: [0xff, 0xfe, 0, 0]) || data.starts(with: [0, 0, 0xfe, 0xff]) ? .utf32
                : data.starts(with: [0xff, 0xfe]) || data.starts(with: [0xfe, 0xff]) ? .utf16 : .utf8
            guard let text = String(data: data, encoding: encoding) else { return false }
            return !text.unicodeScalars.contains { scalar in
                switch scalar.value {
                case 0x09, 0x0a, 0x0c, 0x0d: return false
                case 0x00...0x1f, 0x7f...0x9f: return true
                default: return false
                }
            }
        default: return false
        }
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
