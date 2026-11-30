import Combine
import Foundation

@MainActor
final class LicenseModel: ObservableObject {
    enum Phase: Equatable { case notVerified, checking, active(until: Date?), expired, invalid, unavailable(String) }
    @Published private(set) var phase = Phase.notVerified
    @Published private(set) var hasSavedKey = false
    @Published private(set) var storageMessage: String?
    private var task: Task<Void, Never>?
    private var expiryTask: Task<Void, Never>?
    private var didStart = false
    private let readKey: () throws -> String?
    private let saveKey: (String) throws -> Void
    private let removeKey: () throws -> Void
    private let request: (String) async throws -> LicenseClient.Result
    private let now: () -> Date

    init(readKey: @escaping () throws -> String?, saveKey: @escaping (String) throws -> Void,
         removeKey: @escaping () throws -> Void, request: @escaping (String) async throws -> LicenseClient.Result,
         now: @escaping () -> Date = { Date() }) {
        self.readKey = readKey
        self.saveKey = saveKey
        self.removeKey = removeKey
        self.request = request
        self.now = now
    }

    func restore() {
        guard !didStart else { return }
        didStart = true
        retrySavedKey()
    }

    func retrySavedKey() {
        guard phase != .checking else { return }
        do {
            let key = try readKey()
            hasSavedKey = key != nil
            storageMessage = nil
            if let key { verify(key, remember: true, isSavedRetry: true) }
        } catch {
            storageMessage = "Couldn't read the saved key. Unlock this device, then retry."
        }
    }

    func verify(_ key: String, remember: Bool) { verify(key, remember: remember, isSavedRetry: false) }

    private func verify(_ key: String, remember: Bool, isSavedRetry: Bool) {
        guard phase != .checking else { return }
        expiryTask?.cancel()
        storageMessage = nil
        if !remember {
            // Opt-out is local and must not depend on the server accepting a new key.
            do {
                try removeKey()
                hasSavedKey = false
            } catch {
                phase = .unavailable("Couldn't clear the saved key. Unlock this device, then retry.")
                return
            }
        }
        phase = .checking
        task = Task { [weak self] in
            guard let self else { return }
            do {
                let result = try await request(key)
                try Task.checkCancellation()
                guard result.isActive(at: now()) else {
                    let expired = result.status?.lowercased() == "expired" || (result.expiration.map { $0 <= self.now() } ?? false)
                    phase = expired ? .expired : .invalid
                    return
                }
                phase = .active(until: result.expiration)
                refreshExpiry()
                if remember && !isSavedRetry {
                    do {
                        try saveKey(key.trimmingCharacters(in: .whitespacesAndNewlines))
                        hasSavedKey = true
                    } catch {
                        storageMessage = "Couldn't update the saved key on this device."
                    }
                }
            } catch {
                guard !Task.isCancelled else { return }
                phase = .unavailable((error as? LicenseClient.VerificationError)?.localizedDescription
                    ?? "Couldn't verify the key. Check your connection, then retry.")
            }
        }
    }

    func refreshExpiry() {
        expiryTask?.cancel()
        guard case .active(let until?) = phase else { return }
        let remaining = until.timeIntervalSince(now())
        guard remaining > 0 else { phase = .expired; return }
        // Recheck wall-clock time after sleeping, including after device suspension or clock changes.
        let nanoseconds = UInt64(min(remaining, 60) * 1_000_000_000)
        expiryTask = Task { [weak self] in
            do { try await Task.sleep(nanoseconds: nanoseconds) } catch { return }
            guard !Task.isCancelled else { return }
            self?.refreshExpiry()
        }
    }

    func forgetKey() {
        task?.cancel()
        expiryTask?.cancel()
        do {
            try removeKey()
            hasSavedKey = false
            storageMessage = nil
            phase = .notVerified
        } catch {
            phase = .unavailable("Couldn't clear the saved key. Unlock this device, then retry.")
        }
    }

    deinit { task?.cancel(); expiryTask?.cancel() }
}
