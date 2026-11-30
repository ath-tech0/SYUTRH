import Foundation
import XCTest
@testable import ATHWorkspaceCore

final class LicenseTests: XCTestCase {
    func testRequestUsesHTTPSAndMinimumFields() throws {
        let client = LicenseClient(baseURL: URL(string: "https://example.com/")!)
        let request = try client.request(key: " key ", deviceID: "install")
        XCTAssertEqual(request.url?.absoluteString, "https://example.com/api/license/mobile-verify")
        XCTAssertEqual(request.httpMethod, "POST")
        let body = try JSONDecoder().decode([String: String].self, from: XCTUnwrap(request.httpBody))
        XCTAssertEqual(body, ["key": "key", "device_id": "install"])
    }

    func testPlaintextURLsAndEmptyKeysAreRejected() {
        let insecure = LicenseClient(baseURL: URL(string: "http://example.com/")!)
        let secure = LicenseClient(baseURL: URL(string: "https://example.com/")!)
        XCTAssertThrowsError(try insecure.request(key: "key", deviceID: "install"))
        XCTAssertThrowsError(try secure.request(key: "  ", deviceID: "install"))
    }

    func testDenialsServerErrorsAndRedirectsNeverActivate() throws {
        func parse(_ json: String, _ code: Int) throws -> LicenseClient.Result {
            try LicenseClient.decode(Data(json.utf8), statusCode: code)
        }
        XCTAssertFalse(try parse(#"{"valid":false,"status":"invalid"}"#, 400).isActive())
        XCTAssertFalse(try parse(#"{"valid":true,"status":"revoked"}"#, 200).isActive())
        XCTAssertThrowsError(try parse(#"{"valid":true}"#, 401))
        XCTAssertThrowsError(try parse(#"{"valid":true}"#, 307))
        XCTAssertThrowsError(try parse(#"{"valid":true}"#, 429))
        XCTAssertThrowsError(try parse(#"{"valid":true}"#, 503))
    }

    func testLicenseExpirationIsCheckedLocally() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let active = try LicenseClient.decode(Data(#"{"valid":true,"status":"active","expires_at":"2030-01-01T00:00:00.999Z"}"#.utf8), statusCode: 200)
        let expired = try LicenseClient.decode(Data(#"{"valid":true,"status":"active","expires_at":"2020-01-01T00:00:00Z"}"#.utf8), statusCode: 200)
        let malformed = try LicenseClient.decode(Data(#"{"valid":true,"status":"active","expires_at":"banana"}"#.utf8), statusCode: 200)
        XCTAssertTrue(active.isActive(at: now))
        XCTAssertFalse(expired.isActive(at: now))
        XCTAssertFalse(malformed.isActive(at: now))
    }
}
