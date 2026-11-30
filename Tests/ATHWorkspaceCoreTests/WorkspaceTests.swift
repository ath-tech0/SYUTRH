import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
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

    func testRenamedOrDamagedFilesAreNotImported() throws {
        let store = WorkspaceStore(root: root)
        for (name, data) in [
            ("renamed.pdf", Data("not a PDF".utf8)),
            ("truncated.pdf", Data("%PDF-1.7".utf8)),
            ("renamed.png", Data("not an image".utf8)),
            ("malformed.json", Data("{ broken".utf8)),
            ("binary.txt", Data([65, 0, 66]))
        ] {
            let file = fixture.appendingPathComponent(name)
            try data.write(to: file)
            XCTAssertThrowsError(try store.importFile(file)) { error in
                guard case WorkspaceStore.StoreError.invalidContents = error else { return XCTFail("Unexpected error for \(name): \(error)") }
            }
        }
        XCTAssertTrue(try store.list().isEmpty)
    }

    func testRealPDFAndImageAreAcceptedAndWrongImageExtensionIsRejected() throws {
        let pdf = fixture.appendingPathComponent("report.PDF")
        var bounds = CGRect(x: 0, y: 0, width: 100, height: 100)
        let context = try XCTUnwrap(CGContext(pdf as CFURL, mediaBox: &bounds, nil))
        context.beginPDFPage(nil)
        context.fill(bounds)
        context.endPDFPage()
        context.closePDF()

        let png = fixture.appendingPathComponent("photo.png")
        let pixels = try XCTUnwrap(CGContext(data: nil, width: 2, height: 2, bitsPerComponent: 8, bytesPerRow: 8,
                                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let image = try XCTUnwrap(pixels.makeImage())
        let output = try XCTUnwrap(CGImageDestinationCreateWithURL(png as CFURL, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(output, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(output))

        let wrong = fixture.appendingPathComponent("photo.jpeg")
        try FileManager.default.copyItem(at: png, to: wrong)
        let store = WorkspaceStore(root: root)
        try store.importFile(pdf)
        try store.importFile(png)
        XCTAssertThrowsError(try store.importFile(wrong))
        XCTAssertEqual(Set(try store.list().map(\.lastPathComponent)), ["report.PDF", "photo.png"])
    }

    func testUTF16TextWithBOMIsAccepted() throws {
        let file = fixture.appendingPathComponent("note.txt")
        try XCTUnwrap("Hello\nবাংলা".data(using: .utf16)).write(to: file)
        let store = WorkspaceStore(root: root)
        try store.importFile(file)
        XCTAssertEqual(try store.list().map(\.lastPathComponent), ["note.txt"])
    }
}
