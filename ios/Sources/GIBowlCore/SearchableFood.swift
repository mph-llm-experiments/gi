import Foundation

/// A food the user can search for and add: from the bundled data or their own.
public struct SearchableFood: Identifiable, Hashable, Sendable {
    public enum Source: String, Sendable {
        case dataset
        case custom
    }

    public let id: String
    public let source: Source
    /// Search ordering: 0 for everyday and your own foods, 1 for GI study rows.
    public let tier: Int
    public let name: String
    public let category: String?
    public let gi: Int?
    public let gl: Int?
    public let portions: [Portion]
    /// Where this food's numbers came from, for the detail screen's footnote.
    public let provenance: String?
    /// The page a looked-up food's numbers came from.
    public let sourceURL: URL?

    /// One of your foods that came from a lookup rather than being typed in.
    public var isLookedUp: Bool { source == .custom && sourceURL != nil }

    /// A study row the app can't price: it was never weighed as eaten.
    public var hasNoCarbData: Bool { source == .dataset && portions.isEmpty }

    public init(food: Food) {
        id = food.id
        source = .dataset
        tier = food.kind == .canonical ? 0 : 1
        name = food.name
        category = food.category
        gi = food.gi
        gl = food.gl
        portions = food.portions
        provenance = Self.provenance(for: food)
        sourceURL = nil
    }

    private static func provenance(for food: Food) -> String? {
        if let fdcId = food.fdcId { return "USDA FoodData Central · #\(fdcId)" }
        let digits = food.id.dropFirst()
        if food.kind == .study, food.id.hasPrefix("s"), !digits.isEmpty, digits.allSatisfy(\.isNumber), let row = Int(digits) {
            return "GI study 2021 · row \(row)"
        }
        return nil
    }

    public init(customID: String, name: String, gi: Int?, portions: [Portion], sourceNote: String? = nil, sourceURL: String? = nil) {
        id = customID
        source = .custom
        tier = 0
        self.name = name
        category = nil
        self.gi = gi
        gl = nil
        self.portions = portions
        let url = sourceURL.flatMap(URL.init(string:)).flatMap { ["https", "http"].contains($0.scheme) ? $0 : nil }
        self.sourceURL = url
        if let url {
            let note = sourceNote.flatMap { $0.isEmpty ? nil : $0 } ?? url.host() ?? url.absoluteString
            provenance = "Looked up · \(note)"
        } else {
            provenance = "Added by you"
        }
    }
}
