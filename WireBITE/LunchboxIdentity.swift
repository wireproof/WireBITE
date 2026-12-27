import Foundation

/// Discovery hints only. Names cannot establish protocol compatibility.
struct LunchboxIdentity {
    static func advertisedID(_ bytes: Data) -> Data? {
        guard bytes.count == 26, (bytes.starts(with: "SH".utf8) || bytes.starts(with: "HS".utf8)),
              bytes.dropFirst(2).dropLast(6).allSatisfy({ (48...57).contains($0) }) else { return nil }
        let id = Data(bytes.suffix(6))
        return Set(id).count > 1 ? id : nil
    }
    static func matches(_ packet: Data, id: Data?) -> Bool {
        guard let id, id.count == 6, packet.count == 26, packet.starts(with:"HS3".utf8),
              packet.last == 0 else { return false }
        return packet.dropFirst(19).dropLast().elementsEqual(id)
    }
    enum Family: String {
        case syncker = "Syncker · SK-LunchBox"
        case possible = "Possible lunchbox · compatibility unknown"
    }
    let family: Family
    let name: String
    let suffix: String?

    init?(advertised: String?, cached: String? = nil) {
        let trim = CharacterSet.whitespacesAndNewlines.union(.controlCharacters)
        guard let label = [advertised, cached].compactMap({ $0?.trimmingCharacters(in: trim) })
            .first(where: { !$0.isEmpty }) else { return nil }
        let key = label.lowercased().filter { $0.isLetter || $0.isNumber }
        guard !["sock","stocking","warmingtray","pail","glove","jacket","vest","petbed","petpad","hoodie","speaker","headphone","earbud"].contains(where: key.contains) else { return nil }
        name = label
        if let range = label.range(of: #"^sk[\s_-]*lunch[\s_-]*box(?=$|[\s._#-]|[0-9])"#,
                                   options: [.regularExpression, .caseInsensitive]) {
            let tail = label[range.upperBound...].trimmingCharacters(in: CharacterSet(charactersIn: " ._-#"))
            suffix = tail.isEmpty ? nil : tail
            family = .syncker
        } else {
            // Do not promote other SK categories or broad terms like "heater".
            guard !label.lowercased().hasPrefix("sk-"),
                  key.contains("lunchbox") || key.contains("饭盒") || key.contains("飯盒") ||
                  key.contains("bentobox") || key.contains("heatedbento") || key.contains("mealbox") ||
                  key.contains("lunchwarmer") || key.contains("lunchheater") else { return nil }
            family = .possible
            suffix = nil
        }
    }
}

extension LunchboxIdentity {
    static func shouldResume(_ saved: UUID?, _ found: UUID, verified: Bool) -> Bool {
        verified && saved == found
    }
}
