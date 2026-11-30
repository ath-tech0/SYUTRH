import Foundation
import Security
import SwiftUI

@MainActor
final class LicenseModel: ObservableObject {
    enum Phase: Equatable { case notVerified, checking, active(until: Date?), invalid, unavailable(String) }
    @Published private(set) var phase = Phase.notVerified
    @Published private(set) var hasSavedKey = false
    @Published private(set) var storageMessage: String?
    private var task: Task<Void, Never>?
    private var didStart = false
    private let vault = LicenseVault()

    func restore() {
        guard !didStart else { return }
        didStart = true
        if let key = try? vault.read("access-key") {
            hasSavedKey = true
            verify(key, remember: true)
        }
    }

    func verify(_ key: String, remember: Bool) {
        guard phase != .checking else { return }
        guard let raw = Bundle.main.object(forInfoDictionaryKey: "LicenseServerURL") as? String,
              let base = URL(string: raw) else { phase = .unavailable("The license service isn't configured."); return }
        storageMessage = nil
        phase = .checking
        task = Task {
            do {
                let result = try await LicenseClient(baseURL: base).verify(key: key, deviceID: try vault.installationID())
                try Task.checkCancellation()
                guard result.isActive() else { phase = .invalid; return }
                phase = .active(until: result.expiration)
                do {
                    if remember { try vault.save(key.trimmingCharacters(in: .whitespacesAndNewlines), as: "access-key") }
                    else { try vault.remove("access-key") }
                    hasSavedKey = remember
                } catch {
                    hasSavedKey = (try? vault.read("access-key")) != nil
                    storageMessage = "Couldn't update the saved key on this device."
                }
            } catch {
                guard !Task.isCancelled else { return }
                phase = .unavailable((error as? LicenseClient.VerificationError)?.localizedDescription
                    ?? "Couldn't verify the key. Check your connection or unlock this device, then retry.")
            }
        }
    }

    func forgetKey() {
        task?.cancel()
        do {
            try vault.remove("access-key")
            hasSavedKey = false
            storageMessage = nil
            phase = .notVerified
        } catch {
            phase = .unavailable("Couldn't clear the saved key. Unlock this device, then retry.")
        }
    }
}

private struct LicenseVault {
    private struct KeychainError: Error {}
    private let service = (Bundle.main.bundleIdentifier ?? "com.ath.workspace.ios") + ".license"

    func installationID() throws -> String {
        if let id = try read("installation-id") { return id }
        let id = UUID().uuidString.lowercased()
        try save(id, as: "installation-id")
        return id
    }

    func read(_ account: String) throws -> String? {
        var query = identity(account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = item as? Data,
              let value = String(data: data, encoding: .utf8) else { throw KeychainError() }
        return value
    }

    func save(_ value: String, as account: String) throws {
        var attributes = identity(account)
        let data = Data(value.utf8)
        let update = SecItemUpdate(attributes as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if update == errSecSuccess { return }
        guard update == errSecItemNotFound else { throw KeychainError() }
        attributes[kSecValueData as String] = data
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        guard SecItemAdd(attributes as CFDictionary, nil) == errSecSuccess else { throw KeychainError() }
    }

    func remove(_ account: String) throws {
        let status = SecItemDelete(identity(account) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw KeychainError() }
    }

    private func identity(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account]
    }
}
