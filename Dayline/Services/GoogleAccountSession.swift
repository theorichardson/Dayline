import Foundation
import Security

/// Public account identity for UI and RSVP routing.
struct GoogleAccount: Identifiable, Hashable {
    let id: String
    let email: String
    let profileImageURL: URL?
}

/// Persists multi-account Google OAuth credentials. GIDSignIn only keeps one user;
/// we store refresh tokens so every account can call Calendar APIs concurrently.
enum GoogleAccountStore {
    private static let service = "com.theodorerichardson.dayline.google"
    private static let indexAccount = "account-index"

    private struct AccountRecord: Codable, Equatable {
        let id: String
        let email: String
        let profileImageURL: String?
    }

    static func loadAccounts() -> [GoogleAccount] {
        loadRecords().map { record in
            GoogleAccount(
                id: record.id,
                email: record.email,
                profileImageURL: record.profileImageURL.flatMap(URL.init(string:))
            )
        }
    }

    static func saveAccount(
        id: String,
        email: String,
        profileImageURL: URL?,
        refreshToken: String
    ) {
        saveRefreshToken(refreshToken, userID: id)
        var records = loadRecords()
        let record = AccountRecord(
            id: id,
            email: email,
            profileImageURL: profileImageURL?.absoluteString
        )
        if let index = records.firstIndex(where: { $0.id == id || $0.email.lowercased() == email.lowercased() }) {
            // Drop stale refresh token if userID changed for same email.
            if records[index].id != id {
                deleteRefreshToken(userID: records[index].id)
            }
            records[index] = record
        } else {
            records.append(record)
        }
        saveRecords(records)
    }

    static func removeAccount(id: String) {
        deleteRefreshToken(userID: id)
        saveRecords(loadRecords().filter { $0.id != id })
    }

    static func removeAll() {
        for record in loadRecords() {
            deleteRefreshToken(userID: record.id)
        }
        saveRecords([])
    }

    static func refreshToken(for userID: String) -> String? {
        loadRefreshToken(userID: userID)
    }

    // MARK: - OAuth token refresh

    struct AccessTokenResponse {
        let accessToken: String
        let expiresAt: Date
        let refreshToken: String?
    }

    static func refreshAccessToken(
        refreshToken: String,
        clientID: String
    ) async throws -> AccessTokenResponse {
        var request = URLRequest(url: URL(string: "https://oauth2.googleapis.com/token")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")

        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&+=?")
        let encodedRefresh = refreshToken.addingPercentEncoding(withAllowedCharacters: allowed) ?? refreshToken
        let encodedClient = clientID.addingPercentEncoding(withAllowedCharacters: allowed) ?? clientID
        request.httpBody = "client_id=\(encodedClient)&refresh_token=\(encodedRefresh)&grant_type=refresh_token"
            .data(using: .utf8)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw GoogleCalendarError.invalidResponse
        }
        guard (200...299).contains(http.statusCode) else {
            if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let error = json["error"] as? String {
                let description = (json["error_description"] as? String) ?? error
                throw GoogleCalendarError.api(description)
            }
            throw GoogleCalendarError.api("Token refresh failed (\(http.statusCode)).")
        }

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let accessToken = json["access_token"] as? String else {
            throw GoogleCalendarError.invalidResponse
        }

        let expiresIn = (json["expires_in"] as? Double) ?? 3600
        let newRefresh = json["refresh_token"] as? String
        return AccessTokenResponse(
            accessToken: accessToken,
            expiresAt: Date().addingTimeInterval(expiresIn - 60),
            refreshToken: newRefresh
        )
    }

    // MARK: - Keychain

    private static func loadRecords() -> [AccountRecord] {
        guard let data = loadData(account: indexAccount),
              let records = try? JSONDecoder().decode([AccountRecord].self, from: data) else {
            return []
        }
        return records
    }

    private static func saveRecords(_ records: [AccountRecord]) {
        guard let data = try? JSONEncoder().encode(records) else { return }
        saveData(data, account: indexAccount)
    }

    private static func saveRefreshToken(_ token: String, userID: String) {
        guard let data = token.data(using: .utf8) else { return }
        saveData(data, account: refreshAccount(userID))
    }

    private static func loadRefreshToken(userID: String) -> String? {
        guard let data = loadData(account: refreshAccount(userID)) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func deleteRefreshToken(userID: String) {
        deleteData(account: refreshAccount(userID))
    }

    private static func refreshAccount(_ userID: String) -> String {
        "refresh.\(userID)"
    }

    private static func saveData(_ data: Data, account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)

        var add = query
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(add as CFDictionary, nil)
    }

    private static func loadData(account: String) -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess else { return nil }
        return item as? Data
    }

    private static func deleteData(account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }
}
