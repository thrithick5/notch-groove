import Foundation
import Security

/// Two free days, then a one-time code. Codes are validated offline with a
/// checksum, so a code works without a network round trip.
final class License {
    static let shared = License()

    private let firstLaunchKey = "needle.firstLaunch"
    private let codeKey = "needle.licenceCode"
    private let disabledKey = "needle.turnedOff"

    private init() {
        let d = UserDefaults.standard
        if d.object(forKey: firstLaunchKey) == nil {
            d.set(Date(), forKey: firstLaunchKey)
        }
    }

    private var start: Date {
        UserDefaults.standard.object(forKey: firstLaunchKey) as? Date ?? Date()
    }

    var trialHoursLeft: Double {
        max(0, 48 - Date().timeIntervalSince(start) / 3600)
    }

    var daysLeft: Int {
        Int(ceil(trialHoursLeft / 24))
    }

    var isLicensed: Bool {
        if UserDefaults.standard.bool(forKey: disabledKey) { return false }
        guard let code = storedCode else { return false }
        return License.validate(code)
    }

    var trialExpired: Bool { !isLicensed && trialHoursLeft <= 0 }

    var canUse: Bool { isLicensed || trialHoursLeft > 0 }

    var storedCode: String? {
        Keychain.get(codeKey)
    }

    @discardableResult
    func activate(_ raw: String) -> Bool {
        let code = License.normalise(raw)
        guard License.validate(code) else { return false }
        Keychain.set(code, for: codeKey)
        UserDefaults.standard.set(false, forKey: disabledKey)
        AppModel.shared.refreshTrialState()
        return true
    }

    func deactivate() {
        UserDefaults.standard.set(true, forKey: disabledKey)
        AppModel.shared.refreshTrialState()
    }

    func forget() {
        Keychain.remove(codeKey)
        UserDefaults.standard.set(false, forKey: disabledKey)
        AppModel.shared.refreshTrialState()
    }

    // MARK: Code maths

    static let alphabet = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")

    static func normalise(_ raw: String) -> String {
        raw.uppercased().filter { alphabet.contains($0) }
    }

    static func validate(_ raw: String) -> Bool {
        let c = Array(normalise(raw))
        guard c.count == 16 else { return false }
        let payload = Array(c.prefix(12))
        let check = String(c.suffix(4))
        return checksum(payload) == check
    }

    static func makeCode() -> String {
        let payload = (0..<12).map { _ in alphabet[Int.random(in: 0..<alphabet.count)] }
        let code = String(payload) + checksum(payload)
        return stride(from: 0, to: 16, by: 4).map { i in
            let s = Array(code)
            return String(s[i..<min(i + 4, 16)])
        }.joined(separator: "-")
    }

    private static func checksum(_ payload: [Character]) -> String {
        var h: UInt32 = 2166136261
        for ch in payload {
            let idx = UInt32(alphabet.firstIndex(of: ch) ?? 0)
            h = (h ^ idx) &* 16777619
        }
        var out = ""
        for i in 0..<4 {
            let shift = UInt32((3 - i) * 5)
            out.append(alphabet[Int((h >> shift) & 31)])
        }
        return out
    }
}

enum Keychain {
    private static let service = "com.needleapp.needle"

    static func set(_ value: String, for key: String) {
        let data = Data(value.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key
        ]
        SecItemDelete(query as CFDictionary)
        var add = query
        add[kSecValueData as String] = data
        SecItemAdd(add as CFDictionary, nil)
    }

    static func get(_ key: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func remove(_ key: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key
        ]
        SecItemDelete(query as CFDictionary)
    }
}
