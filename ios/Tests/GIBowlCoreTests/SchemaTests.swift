import Foundation
import SwiftData
import Testing
@testable import GIBowlCore

@Test @MainActor func containerBuildsWithMigrationPlan() throws {
    let container = try makeModelContainer(inMemory: true)
    #expect(container.schema.entities.count == 2)
}

/// A store written by the shipped app (V1) opens in V2 with its foods and bowl intact.
@Test @MainActor func v1StoreMigratesToV2() throws {
    let dir = FileManager.default.temporaryDirectory.appending(path: "gibowl-migration-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let url = dir.appending(path: "store.sqlite")

    do {
        let v1 = try ModelContainer(for: Schema(versionedSchema: GIBowlSchemaV1.self),
                                    configurations: ModelConfiguration(url: url))
        let context = v1.mainContext
        context.insert(GIBowlSchemaV1.CustomFood(name: "Granola", gi: 55, portions: [Portion(label: "1/2 cup", carbs: 30)]))
        context.insert(GIBowlSchemaV1.BowlItem(foodID: "c:apple", source: "dataset", name: "Apple", portionLabel: "1 medium", carbs: 21))
        try context.save()
    }

    let v2 = try makeModelContainer(url: url)
    let foods = try v2.mainContext.fetch(FetchDescriptor<CustomFood>())
    #expect(foods.count == 1)
    #expect(foods.first?.name == "Granola")
    #expect(foods.first?.portions == [Portion(label: "1/2 cup", carbs: 30)])
    #expect(foods.first?.sourceURL == nil)
    #expect(foods.first?.searchable.provenance == "Added by you")
    #expect(try v2.mainContext.fetch(FetchDescriptor<BowlItem>()).count == 1)
}
