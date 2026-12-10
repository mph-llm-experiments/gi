import Foundation
import SwiftData

/// Version 1 of the saved data: your own foods and the current bowl.
/// Frozen copies of the models as they shipped, so a V1 store can be read and migrated.
public enum GIBowlSchemaV1: VersionedSchema {
    public static let versionIdentifier = Schema.Version(1, 0, 0)
    public static var models: [any PersistentModel.Type] { [CustomFood.self, BowlItem.self] }

    @Model
    public final class CustomFood {
        @Attribute(.unique) public var id: String
        public var name: String
        public var gi: Int?
        public var portions: [Portion]
        public var createdAt: Date

        public init(name: String, gi: Int?, portions: [Portion]) {
            id = "u:\(UUID().uuidString)"
            self.name = name
            self.gi = gi
            self.portions = portions
            createdAt = .now
        }
    }

    @Model
    public final class BowlItem {
        public var foodID: String
        public var source: String
        public var name: String
        public var portionLabel: String
        public var carbs: Double
        public var addedAt: Date

        public init(foodID: String, source: String, name: String, portionLabel: String, carbs: Double) {
            self.foodID = foodID
            self.source = source
            self.name = name
            self.portionLabel = portionLabel
            self.carbs = carbs
            addedAt = .now
        }
    }
}

/// Version 2: your own foods can say where they came from (a lookup's source).
public enum GIBowlSchemaV2: VersionedSchema {
    public static let versionIdentifier = Schema.Version(2, 0, 0)
    public static var models: [any PersistentModel.Type] { [GIBowlCore.CustomFood.self, GIBowlCore.BowlItem.self] }
}

/// Add a schema and a stage here whenever the models change.
public enum GIBowlMigrationPlan: SchemaMigrationPlan {
    public static var schemas: [any VersionedSchema.Type] { [GIBowlSchemaV1.self, GIBowlSchemaV2.self] }
    public static var stages: [MigrationStage] {
        [.lightweight(fromVersion: GIBowlSchemaV1.self, toVersion: GIBowlSchemaV2.self)]
    }
}

/// The app's store. `url` is for tests that need a store on disk.
public func makeModelContainer(inMemory: Bool = false, url: URL? = nil) throws -> ModelContainer {
    let configuration = if let url {
        ModelConfiguration(url: url)
    } else {
        ModelConfiguration(isStoredInMemoryOnly: inMemory)
    }
    return try ModelContainer(
        for: Schema(versionedSchema: GIBowlSchemaV2.self),
        migrationPlan: GIBowlMigrationPlan.self,
        configurations: configuration
    )
}
