import Foundation
import Security

struct LicenseVault {
    private struct KeychainError: Error {}
    private let service = (Bundle.main.bundleIdentifier ?? "com.ath.workspace.ios") + ".license"

    @MainActor
    func model() -> LicenseModel {
        LicenseModel(
            readKey: { try read("access-key") },
            saveKey: { try save($0, as: "access-key") },
            removeKey: { try remove("access-key") },
            request: { key in
                guard let raw = Bundle.main.object(forInfoDictionaryKey: "LicenseServerURL") as? String,
                      let base = URL(string: raw) else { throw LicenseClient.VerificationError.configuration }
                return try await LicenseClient(baseURL: base).verify(key: key, deviceID: try installationID())
            }
        )
    }

    private func installationID() throws -> String {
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
