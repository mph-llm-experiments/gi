import Foundation
import GIBowlCore

/// Asks gi.puddingtime.net to look a food up. Only the typed name leaves the phone.
struct LookupClient: Sendable {
    static let endpoint = URL(string: "https://gi.puddingtime.net/api/lookup")!

    let token: String
    var session: URLSession = .shared
    /// UI tests and screenshots (-stubLookup): a fixed answer, no network.
    var stubbed = false

    static let stubResult = LookupResult(
        name: "Farro, cooked",
        gi: 45,
        giSource: .init(title: "Glycemic Index Research Service", url: "https://glycemicindex.com/"),
        portions: [Portion(label: "1 cup", carbs: 37), Portion(label: "1/2 cup", carbs: 18)],
        carbSource: .init(title: "USDA FoodData Central", url: "https://fdc.nal.usda.gov/"),
        note: "GI is for farro boiled in water."
    )

    /// The client built with this app's token, or nil when the build has none (then lookup is hidden).
    static let configured: LookupClient? = {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-stubLookup") { return LookupClient(token: "", stubbed: true) }
        #endif
        guard let token = Bundle.main.object(forInfoDictionaryKey: "GILookupToken") as? String,
              !token.isEmpty, !token.hasPrefix("$(") else { return nil }
        return LookupClient(token: token)
    }()

    func lookUp(_ name: String) async throws(LookupFailure) -> LookupResult {
        if stubbed {
            try? await Task.sleep(for: .milliseconds(300))
            return Self.stubResult
        }
        var request = URLRequest(url: Self.endpoint, timeoutInterval: 90)
        request.httpMethod = "POST"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONEncoder().encode(["name": name])

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError where [.notConnectedToInternet, .networkConnectionLost, .dataNotAllowed].contains(error.code) {
            throw .offline
        } catch {
            throw .failed
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw LookupFailure(status: status) }
        guard let result = try? JSONDecoder().decode(LookupResult.self, from: data) else { throw .failed }
        return result
    }
}
