import Foundation
import SwiftData
import Testing
@testable import GIBowlCore

private let sample = """
{"name":"Farro","gi":45,"giSource":{"title":"GI Database","url":"https://glycemicindex.com/farro"},
 "portions":[{"label":"1 cup cooked","carbs":37}],
 "carbSource":{"title":"USDA FDC","url":"https://fdc.nal.usda.gov/food/123"},"note":null}
"""

@Test func decodesTheEndpointsAnswer() throws {
    let result = try JSONDecoder().decode(LookupResult.self, from: Data(sample.utf8))
    #expect(result.name == "Farro")
    #expect(result.gi == 45)
    #expect(result.portions == [Portion(label: "1 cup cooked", carbs: 37)])
    #expect(result.canSaveDirectly)
    #expect(result.foodSource == FoodSource(note: "USDA FDC", url: "https://fdc.nal.usda.gov/food/123"))
}

@Test func decodesAnAnswerWithNothingFound() throws {
    let json = #"{"name":"zzz","gi":null,"giSource":null,"portions":[],"carbSource":null,"note":null}"#
    let result = try JSONDecoder().decode(LookupResult.self, from: Data(json.utf8))
    #expect(result.isEmpty)
    #expect(!result.canSaveDirectly)
    #expect(result.foodSource == nil)
}

@Test func gIOnlyAnswerKeepsTheGISource() {
    let result = LookupResult(name: "x", gi: 50, giSource: .init(title: "T", url: "https://a.example/x"),
                              portions: [], carbSource: nil, note: nil)
    #expect(!result.isEmpty)
    #expect(result.foodSource?.url == "https://a.example/x")
}

@Test func failureFromStatus() {
    #expect(LookupFailure(status: 503) == .notConfigured)
    #expect(LookupFailure(status: 502) == .failed)
    #expect(LookupFailure(status: 401) == .failed)
}

@Test func lookedUpFoodSaysWhereItCameFrom() {
    let food = SearchableFood(customID: "u:1", name: "Farro", gi: 45, portions: [],
                              sourceNote: "USDA FDC", sourceURL: "https://fdc.nal.usda.gov/food/123")
    #expect(food.isLookedUp)
    #expect(food.provenance == "Looked up · USDA FDC")
    #expect(food.sourceURL?.host() == "fdc.nal.usda.gov")
}

@Test func typedInFoodIsYours() {
    let food = SearchableFood(customID: "u:1", name: "Farro", gi: nil, portions: [])
    #expect(!food.isLookedUp)
    #expect(food.provenance == "Added by you")
}

@Test func nonWebSourceURLIsIgnored() {
    let food = SearchableFood(customID: "u:1", name: "x", gi: nil, portions: [], sourceNote: "n", sourceURL: "javascript:alert(1)")
    #expect(!food.isLookedUp)
    #expect(food.provenance == "Added by you")
}

@Test @MainActor func savingALookupKeepsItsSourceAndAnEditKeepsIt() throws {
    let container = try makeModelContainer(inMemory: true)
    let store = BowlStore(context: container.mainContext)
    let food = store.saveCustomFood(name: "Farro", gi: 45, portions: [Portion(label: "1 cup", carbs: 37)],
                                    source: FoodSource(note: "USDA FDC", url: "https://fdc.nal.usda.gov/food/123"))
    #expect(food.searchable.isLookedUp)
    store.saveCustomFood(name: "Farro, cooked", gi: 45, portions: food.portions, replacing: food)
    #expect(food.sourceURL == "https://fdc.nal.usda.gov/food/123")
    #expect(food.name == "Farro, cooked")
}
