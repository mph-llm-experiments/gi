import Foundation

/// Where a food's numbers came from.
public struct FoodSource: Equatable, Sendable {
    public let note: String?
    public let url: String?

    public init(note: String?, url: String?) {
        self.note = note
        self.url = url
    }
}

/// The answer from gi.puddingtime.net/api/lookup. The server has already dropped any number
/// whose source page the search didn't return.
public struct LookupResult: Decodable, Equatable, Sendable {
    public struct Source: Decodable, Equatable, Sendable {
        public let title: String
        public let url: String

        public init(title: String, url: String) {
            self.title = title
            self.url = url
        }
    }

    public let name: String
    public let gi: Int?
    public let giSource: Source?
    public let portions: [Portion]
    public let carbSource: Source?
    public let note: String?

    public init(name: String, gi: Int?, giSource: Source?, portions: [Portion], carbSource: Source?, note: String?) {
        self.name = name
        self.gi = gi
        self.giSource = giSource
        self.portions = portions
        self.carbSource = carbSource
        self.note = note
    }

    /// Nothing usable came back.
    public var isEmpty: Bool { gi == nil && portions.isEmpty }

    /// Ready to keep as one of your foods without editing: it has carbs to put in a bowl.
    public var canSaveDirectly: Bool { !portions.isEmpty }

    /// The source kept with the food: the carbs' page, since carbs are what the bowl uses; else GI's.
    public var foodSource: FoodSource? {
        guard let source = carbSource ?? giSource else { return nil }
        return FoodSource(note: source.title, url: source.url)
    }
}

/// What can go wrong looking a food up, in words the person can act on.
public enum LookupFailure: Error, Equatable, Sendable {
    case offline
    case notConfigured
    case failed

    public var message: String {
        switch self {
        case .offline: "Looking up needs a connection. Everything else works offline."
        case .notConfigured: "Looking up isn't set up on the server yet."
        case .failed: "The lookup didn't work this time. Try again, or add it yourself."
        }
    }

    /// Maps the endpoint's HTTP status to a failure.
    public init(status: Int) {
        self = status == 503 ? .notConfigured : .failed
    }
}
