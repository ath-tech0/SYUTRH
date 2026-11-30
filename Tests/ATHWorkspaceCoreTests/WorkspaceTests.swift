import Foundation
import XCTest
@testable import ATHWorkspaceCore

final class WorkspaceTests: XCTestCase {
    private var fixture: URL!
    private var root: URL { fixture.appendingPathComponent("workspace") }

    override func setUpWithError() throws {
        fixture = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: fixture, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try FileManager.default.removeItem(at: fixture) }

    func testImportIsAnIndependentCopy() throws {
        let source = fixture.appendingPathComponent("note.txt")
        try Data("message".utf8).write(to: source)
        let store = WorkspaceStore(root: root)
        try store.importFile(source)
        let files = try store.list()
        XCTAssertEqual(files.map(\.lastPathComponent), ["note.txt"])
        XCTAssertEqual(try Data(contentsOf: XCTUnwrap(files.first)), Data("message".utf8))
        try store.remove(named: "note.txt")
        XCTAssertTrue(try store.list().isEmpty)
        XCTAssertTrue(FileManager.default.fileExists(atPath: source.path))
    }

    func testDuplicateDoesNotOverwrite() throws {
        let source = fixture.appendingPathComponent("report.csv")
        try Data("first".utf8).write(to: source)
        let store = WorkspaceStore(root: root)
        try store.importFile(source)
        try Data("second".utf8).write(to: source)
        XCTAssertThrowsError(try store.importFile(source))
        XCTAssertEqual(try Data(contentsOf: XCTUnwrap(try store.list().first)), Data("first".utf8))
    }

    func testSizeLimitAndUnsupportedTypes() throws {
        let store = WorkspaceStore(root: root, maximumBytes: 3)
        let large = fixture.appendingPathComponent("note.txt")
        let unsupported = fixture.appendingPathComponent("unsupported.zip")
        try Data(repeating: 65, count: 4).write(to: large)
        try Data().write(to: unsupported)
        XCTAssertThrowsError(try store.importFile(large))
        XCTAssertThrowsError(try store.importFile(unsupported))
        XCTAssertTrue(try store.list().isEmpty)
    }

    func testTraversalAndSymlinksAreRejected() throws {
        let source = fixture.appendingPathComponent("outside.txt")
        try Data().write(to: source)
        let store = WorkspaceStore(root: root)
        _ = try store.list()
        let link = root.appendingPathComponent("linked.txt")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: source)
        XCTAssertThrowsError(try store.importFile(link))
        XCTAssertThrowsError(try store.remove(named: "../outside.txt"))
        XCTAssertThrowsError(try store.remove(named: "linked.txt"))
        XCTAssertTrue(try store.list().isEmpty)
        XCTAssertTrue(FileManager.default.fileExists(atPath: source.path))
    }

    func testSymbolicLinkRootRejected() throws {
        let path = fixture.appendingPathComponent("other", isDirectory: true)
        try FileManager.default.createDirectory(at: path, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: root, withDestinationURL: path)
        XCTAssertThrowsError(try WorkspaceStore(root: root).list())
    }
}
