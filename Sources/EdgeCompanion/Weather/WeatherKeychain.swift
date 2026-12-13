import Foundation
import Security

/// The weather services' keys in the login keychain: the data.go.kr service key for KMA.
enum WeatherKeychain {
  private static let service = "pro.seol.EdgeCompanion.weather"
  /// Account of the data.go.kr service key.
  static let kmaKey = "kmaServiceKey"

  static func get(_ account: String) -> String? {
    let query: [CFString: Any] = [
      kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: account,
      kSecReturnData: true, kSecMatchLimit: kSecMatchLimitOne,
    ]
    var out: CFTypeRef?
    guard SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
    return String(data: data, encoding: .utf8)
  }

  static func set(_ value: String?, for account: String) {
    let query: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: account]
    SecItemDelete(query as CFDictionary)
    guard let value, !value.isEmpty else { return }
    var add = query
    add[kSecValueData] = Data(value.utf8)
    SecItemAdd(add as CFDictionary, nil)
  }
}
