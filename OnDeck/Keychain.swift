//
//  Keychain.swift
//  On Deck
//
//  A minimal wrapper around the macOS login keychain. On Deck stores exactly one secret
//  there: the Google OAuth refresh token. Access tokens are short-lived and kept only in
//  memory (see GoogleAuth.swift).
//
//  Note: because builds are signed ad hoc, macOS treats every rebuild as a new app and
//  asks once more for keychain access. Click "Always Allow".
//

import Foundation
import Security

/// Stores the Google refresh token in the login keychain.
enum Keychain {
    private static let service = "OnDeck.GoogleOAuth"

    /// Saves (or replaces) a value. Readable after the first unlock following a restart.
    static func set(_ value: String, for account: String) {
        delete(account)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecValueData as String: Data(value.utf8),
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock,
        ]
        let status = SecItemAdd(query as CFDictionary, nil)
        if status != errSecSuccess {
            NSLog("OnDeck: keychain write failed (\(status))")
        }
    }

    /// Returns the stored value, or nil if there is none or access was refused.
    static func get(_ account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// Removes the value. Safe to call when nothing is stored.
    static func delete(_ account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
    }
}
