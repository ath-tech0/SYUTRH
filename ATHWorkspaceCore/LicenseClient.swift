import Foundation

public struct LicenseClient {
    public struct Result: Decodable, Equatable, Sendable {
        public let valid: Bool
        public let status: String?
        public let expiresAt: String?
        private enum CodingKeys: String, CodingKey { case valid, status; case expiresAt = "expires_at" }
        public var expiration: Date? {
            guard let expiresAt else { return nil }
            let formatter = ISO8601DateFormatter()
            if let date = formatter.date(from: expiresAt) { return date }
            formatter.formatOptions.insert(.withFractionalSeconds)
            return formatter.date(from: expiresAt)
        }
        public func isActive(at now: Date = Date()) -> Bool {
            let invalid = ["expired", "banned", "invalid", "revoked", "disabled", "inactive", "suspended"]
            guard valid, !invalid.contains(status?.lowercased() ?? "") else { return false }
            return expiresAt == nil || (expiration.map { $0 > now } ?? false)
        }
    }

    public enum VerificationError: LocalizedError {
        case configuration, invalidKey, unavailable, rateLimited, unexpectedResponse
        public var errorDescription: String? {
            switch self {
            case .configuration: return "The license service hasn't been configured."
            case .invalidKey: return "Enter a valid access key."
            case .unavailable: return "The license service is unavailable. Try again later."
            case .rateLimited: return "Too many attempts. Try again shortly."
            case .unexpectedResponse: return "The license service returned an unexpected response."
            }
        }
    }

    private let baseURL: URL
    public init(baseURL: URL) { self.baseURL = baseURL }

    public func request(key: String, deviceID: String) throws -> URLRequest {
        guard baseURL.scheme?.lowercased() == "https", let host = baseURL.host, !host.isEmpty,
              baseURL.user == nil, baseURL.password == nil, baseURL.query == nil, baseURL.fragment == nil else {
            throw VerificationError.configuration
        }
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, key.utf8.count <= 512, !deviceID.isEmpty else { throw VerificationError.invalidKey }
        let endpoint = ["api", "license", "mobile-verify"].reduce(baseURL) { $0.appendingPathComponent($1) }
        var request = URLRequest(url: endpoint, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.httpBody = try JSONEncoder().encode(["key": key, "device_id": deviceID])
        return request
    }

    public func verify(key: String, deviceID: String) async throws -> Result {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
        let session = URLSession(configuration: config, delegate: NoRedirects(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let request = try request(key: key, deviceID: deviceID)
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw VerificationError.unexpectedResponse }
        return try Self.decode(data, statusCode: http.statusCode)
    }

    public static func decode(_ data: Data, statusCode: Int) throws -> Result {
        switch statusCode {
        case 429: throw VerificationError.rateLimited
        case 404, 500...599: throw VerificationError.unavailable
        case 200..<300, 400, 401, 403:
            guard let result = try? JSONDecoder().decode(Result.self, from: data),
                  (200..<300).contains(statusCode) || !result.valid else { throw VerificationError.unexpectedResponse }
            return result
        default: throw VerificationError.unexpectedResponse
        }
    }
}

private final class NoRedirects: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}
