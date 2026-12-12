import Foundation

// Prints a licence code that Needle accepts. Codes carry their own checksum,
// so they work offline with no server.
let alphabet = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")

func checksum(_ payload: [Character]) -> String {
    var h: UInt32 = 2166136261
    for ch in payload {
        let idx = UInt32(alphabet.firstIndex(of: ch) ?? 0)
        h = (h ^ idx) &* 16777619
    }
    var out = ""
    for i in 0..<4 {
        out.append(alphabet[Int((h >> UInt32((3 - i) * 5)) & 31)])
    }
    return out
}

let payload = (0..<12).map { _ in alphabet[Int.random(in: 0..<alphabet.count)] }
let code = Array(String(payload) + checksum(payload))
let grouped = stride(from: 0, to: 16, by: 4).map { String(code[$0..<min($0 + 4, 16)]) }.joined(separator: "-")
print(grouped)
