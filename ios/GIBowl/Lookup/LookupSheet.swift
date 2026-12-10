import GIBowlCore
import SwiftData
import SwiftUI

/// Looks a food up, shows what came back and where from, and keeps it only on Save.
struct LookupSheet: View {
    let name: String
    let client: LookupClient
    let onSaved: (SearchableFood) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context

    private enum Phase {
        case looking
        case found(LookupResult)
        case failed(LookupFailure)
    }

    @State private var phase = Phase.looking
    @State private var editing: LookupResult?
    @State private var attempt = 0

    var body: some View {
        NavigationStack {
            Group {
                switch phase {
                case .looking:
                    VStack(spacing: 12) {
                        ProgressView()
                        Text("Looking up \(name)…")
                            .foregroundStyle(.secondary)
                        Text("This searches the web and can take a little while.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityIdentifier("lookup.looking")
                case .found(let result):
                    if result.isEmpty {
                        ContentUnavailableView {
                            Label("Nothing found for \(name)", systemImage: "magnifyingglass")
                        } description: {
                            Text("No published GI or carb numbers turned up. You can add it yourself.")
                        } actions: {
                            Button("Add it yourself") { editing = result }
                        }
                    } else {
                        ResultView(result: result)
                    }
                case .failed(let failure):
                    ContentUnavailableView {
                        Label("Couldn't look it up", systemImage: failure == .offline ? "wifi.slash" : "exclamationmark.triangle")
                    } description: {
                        Text(failure.message)
                    } actions: {
                        Button("Try again") { attempt += 1 }
                    }
                    .accessibilityIdentifier("lookup.failed")
                }
            }
            .background(Theme.paper)
            .navigationTitle("Look it up")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                if case .found(let result) = phase, !result.isEmpty {
                    ToolbarItem(placement: .confirmationAction) {
                        if result.canSaveDirectly {
                            Button("Save") { save(result) }
                                .accessibilityIdentifier("lookup.save")
                        } else {
                            Button("Add carbs") { editing = result }
                        }
                    }
                    ToolbarItem(placement: .bottomBar) {
                        Button("Edit before saving", systemImage: "square.and.pencil") { editing = result }
                            .accessibilityIdentifier("lookup.edit")
                    }
                }
            }
            .task(id: attempt) { await run() }
            .sheet(item: $editing) { result in
                OwnFoodForm(prefillName: result.name, editing: nil, onSaved: finish, lookup: result)
            }
        }
    }

    private func run() async {
        phase = .looking
        do {
            phase = .found(try await client.lookUp(name))
        } catch {
            phase = .failed(error)
        }
    }

    private func save(_ result: LookupResult) {
        let food = BowlStore(context: context).saveCustomFood(
            name: result.name,
            gi: result.gi,
            portions: result.portions,
            source: result.foodSource
        )
        finish(food.searchable)
    }

    private func finish(_ food: SearchableFood) {
        dismiss()
        onSaved(food)
    }
}

extension LookupResult: @retroactive Identifiable {
    public var id: String { name }
}

/// What the lookup found, with its sources.
private struct ResultView: View {
    let result: LookupResult

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text(result.name)
                        .font(Theme.display)
                        .fixedSize(horizontal: false, vertical: true)
                    if let note = result.note {
                        Text(note)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                .listRowBackground(Color.clear)
            }
            Section {
                if let gi = result.gi {
                    LabeledContent("GI") {
                        HStack(spacing: 6) {
                            if let band = giBand(gi) {
                                Circle().fill(Theme.color(band.state)).frame(width: 10, height: 10)
                                Text(band.title).foregroundStyle(Theme.textColor(band.state))
                            }
                            Text("\(gi)").monospacedDigit()
                        }
                    }
                    .accessibilityIdentifier("lookup.gi")
                } else {
                    Text("No published GI found.")
                        .foregroundStyle(.secondary)
                }
                if let source = result.giSource { SourceLink(source: source) }
            } header: {
                Text("Glycemic index")
            }
            Section {
                if result.portions.isEmpty {
                    Text("No carb numbers found. Add your own before saving.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(result.portions, id: \.label) { portion in
                        LabeledContent(portion.label, value: aboutCarbs(portion.carbs))
                    }
                }
                if let source = result.carbSource { SourceLink(source: source) }
            } header: {
                Text("Net carbs")
            } footer: {
                Text("Looked up from the pages linked here. Check anything that looks off before you rely on it.")
            }
        }
        .scrollContentBackground(.hidden)
    }
}

private struct SourceLink: View {
    let source: LookupResult.Source

    var body: some View {
        if let url = URL(string: source.url), ["https", "http"].contains(url.scheme) {
            Link(destination: url) {
                Label(source.title, systemImage: "link")
                    .font(.subheadline)
                    .lineLimit(2)
            }
        }
    }
}
