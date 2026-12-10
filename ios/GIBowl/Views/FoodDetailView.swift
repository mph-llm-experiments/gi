import GIBowlCore
import SwiftData
import SwiftUI

extension Portion: @retroactive Identifiable {
    public var id: String { label }
}

struct FoodDetailView: View {
    let food: SearchableFood
    let onAdded: () -> Void
    let onShow: (SearchableFood) -> Void
    let onDeleted: () -> Void

    @Environment(\.modelContext) private var context
    @Query private var bowl: [BowlItem]
    @AppStorage("targetMeal") private var targetMeal = 0
    @AppStorage("targetSnack") private var targetSnack = 0
    @AppStorage("bowlMode") private var bowlMode = BowlMode.snack.rawValue
    @AppStorage("askedForTargets") private var askedForTargets = false

    @State private var pendingPortion: Portion?
    @State private var formFor: FormTarget?
    @State private var confirmingDelete = false
    @Query private var customFoods: [CustomFood]

    private enum FormTarget: Identifiable {
        case addCarbs
        case edit(CustomFood)
        var id: String {
            switch self {
            case .addCarbs: "add"
            case .edit(let food): food.id
            }
        }
    }

    private var customFood: CustomFood? {
        food.source == .custom ? customFoods.first { $0.id == food.id } : nil
    }

    private var targets: Targets { Targets(meal: targetMeal, snack: targetSnack) }
    private var mode: BowlMode { BowlMode(rawValue: bowlMode) ?? .snack }
    private var bowlTotal: Double { bowl.reduce(0) { $0 + $1.carbs } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(food.name)
                        .font(Theme.display)
                        .fixedSize(horizontal: false, vertical: true)
                    if let category = food.category {
                        Text(category.capitalized)
                            .font(.caption.smallCaps())
                            .foregroundStyle(.secondary)
                    }
                }

                HStack(alignment: .top, spacing: 24) {
                    VStack(alignment: .leading, spacing: 2) {
                        stat("GI", food.gi.map(String.init) ?? "—")
                        if let band = giBand(food.gi) {
                            Text(band.title)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Theme.textColor(band.state))
                                .accessibilityIdentifier("detail.band")
                        }
                    }
                    stat("GL", food.gl.map(String.init) ?? "—")
                }

                if food.portions.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(food.hasNoCarbData
                             ? "This food comes from a GI study that didn't weigh it as eaten, so it has no carb amounts. Add your own carbs to use it in a bowl."
                             : "This food doesn't have carb amounts.")
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Button("Add carbs for this") { formFor = .addCarbs }
                            .accessibilityIdentifier("own.addCarbs")
                    }
                } else {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Add to the bowl")
                            .font(Theme.title)
                        Group {
                            if let target = targets.target(for: mode) {
                                Text("Against your \(mode.rawValue) number: \(target)g")
                            } else {
                                Text("Set your \(mode.rawValue) number to see where you'd land.")
                            }
                        }
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
                            ForEach(previews(for: food, bowlTotal: bowlTotal, target: targets.target(for: mode)), id: \.portion) { preview in
                                PortionButton(preview: preview) { add(preview.portion) }
                            }
                        }
                    }
                }
            }
            .padding()
            if let provenance = food.provenance {
                Group {
                    if let url = food.sourceURL {
                        Link(destination: url) { Label(provenance, systemImage: "link") }
                    } else {
                        Text(provenance)
                    }
                }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal)
                    .padding(.bottom)
                    .accessibilityIdentifier("detail.provenance")
            }
        }
        .background(Theme.paper)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let customFood {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("Edit", systemImage: "pencil") { formFor = .edit(customFood) }
                        Button("Delete", systemImage: "trash", role: .destructive) { confirmingDelete = true }
                    } label: {
                        Label("More", systemImage: "ellipsis")
                    }
                    .accessibilityIdentifier("own.menu")
                }
            }
        }
        .confirmationDialog("Delete \(food.name)?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Delete food", role: .destructive) {
                if let customFood {
                    BowlStore(context: context).delete(customFood)
                    onDeleted()
                }
            }
        } message: {
            Text("Anything already in the bowl stays there.")
        }
        .sheet(item: $formFor) { target in
            switch target {
            case .addCarbs:
                OwnFoodForm(prefillName: food.name, editing: nil, onSaved: onShow)
            case .edit(let custom):
                OwnFoodForm(prefillName: nil, editing: custom, onSaved: onShow)
            }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: bowl.count)
        .sheet(item: $pendingPortion) { portion in
            TargetsSheet(current: targets, onSave: { meal, snack in
                targetMeal = meal
                targetSnack = snack
                commit(portion)
            }, onCancel: { commit(portion) })
        }
    }

    private func stat(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.title3.monospacedDigit())
        }
    }

    /// The first add without a number for this mode asks once; the portion is added either way.
    private func add(_ portion: Portion) {
        if shouldAskForTargets(targets, mode: mode, alreadyAsked: askedForTargets) {
            askedForTargets = true
            pendingPortion = portion
        } else {
            commit(portion)
        }
    }

    private func commit(_ portion: Portion) {
        BowlStore(context: context).add(food, portion: portion)
        onAdded()
    }
}
