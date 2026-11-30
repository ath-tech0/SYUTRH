import Foundation
import XCTest
@testable import ATHWorkspaceCore

final class LicenseModelTests: XCTestCase {
    @MainActor private final class Fixture {
        var savedKey: String? = "previous-key"
        var offline = false
        var failRemoval = false
        var time = Date()
        var requests: [String] = []
        var reply = #"{"valid":true,"status":"active"}"#

        func model() -> LicenseModel {
            LicenseModel(readKey: { self.savedKey }, saveKey: { self.savedKey = $0 }, removeKey: {
                if self.failRemoval { throw CocoaError(.fileWriteNoPermission) }
                self.savedKey = nil
            }, request: { key in
                self.requests.append(key)
                if self.offline { throw URLError(.notConnectedToInternet) }
                return try LicenseClient.decode(Data(self.reply.utf8), statusCode: 200)
            }, now: { self.time })
        }
    }

    @MainActor private func wait(_ model: LicenseModel) async throws {
        for _ in 0..<200 {
            if model.phase != .checking { return }
            try await Task.sleep(nanoseconds: 5_000_000)
        }
        XCTFail("Verification did not finish")
    }

    @MainActor func testSavedKeyCanBeRetriedAfterOfflineLaunch() async throws {
        let fixture = Fixture()
        fixture.offline = true
        let model = fixture.model()
        model.restore()
        try await wait(model)
        guard case .unavailable = model.phase else { return XCTFail("Expected offline state") }
        XCTAssertTrue(model.hasSavedKey)
        fixture.offline = false
        model.retrySavedKey()
        try await wait(model)
        XCTAssertEqual(model.phase, .active(until: nil))
        XCTAssertEqual(fixture.requests, ["previous-key", "previous-key"])
    }

    @MainActor func testRememberOffClearsPreviousKeyEvenWhenVerificationFails() async throws {
        let fixture = Fixture()
        fixture.offline = true
        let model = fixture.model()
        model.verify("new-key", remember: false)
        XCTAssertNil(fixture.savedKey)
        try await wait(model)
        fixture.offline = false
        fixture.reply = #"{"valid":false,"status":"invalid"}"#
        fixture.savedKey = "another-saved-key"
        model.verify("rejected-key", remember: false)
        try await wait(model)
        XCTAssertEqual(model.phase, .invalid)
        XCTAssertNil(fixture.savedKey)
        XCTAssertFalse(model.hasSavedKey)
    }

    @MainActor func testFailedOptOutDoesNotSendARequest() {
        let fixture = Fixture()
        fixture.failRemoval = true
        let model = fixture.model()
        model.verify("new-key", remember: false)
        guard case .unavailable = model.phase else { return XCTFail("Expected Keychain error") }
        XCTAssertTrue(fixture.requests.isEmpty)
    }

    @MainActor func testActiveLicenseExpiresWhileModelIsAlive() async throws {
        let fixture = Fixture()
        // ISOFormatter writes fractional seconds so this does not depend on crossing a second boundary.
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions.insert(.withFractionalSeconds)
        let expiry = formatter.string(from: fixture.time.addingTimeInterval(0.1))
        fixture.reply = "{\"valid\":true,\"status\":\"active\",\"expires_at\":\"\(expiry)\"}"
        let model = fixture.model()
        model.restore()
        try await wait(model)
        guard case .active = model.phase else { return XCTFail("Expected active license") }
        fixture.time.addTimeInterval(1)
        for _ in 0..<100 {
            if model.phase == .expired { return }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTFail("Expired status did not replace the active status")
    }
}
