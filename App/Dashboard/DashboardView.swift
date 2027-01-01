import SillageKit
import SwiftUI

/// The numbers of the last days and weeks.
struct DashboardView: View {
    enum Page: Hashable { case measure(String), training, measures }

    @Environment(Exporter.self) private var exporter
    @Environment(\.scenePhase) private var scene
    @State private var model = DashboardModel()
    @State private var visit = 0
    @State private var wasAway = false
    @State private var editing = false
    @AppStorage("dashboardRange") private var range = DashboardRange.month
    @AppStorage("dashboardCards") private var order = CardOrder()
    // Only to read again when the page of a workout changes them.
    @AppStorage(HeartSettings.maximumKey) private var maximum = 0.0
    @AppStorage(HeartSettings.restingKey) private var resting = 0.0

    private var key: DashboardModel.Key { .init(range: range, lastRun: exporter.ledger.lastRun, maximum: maximum, resting: resting, visit: visit) }
    private var names: [String] { order.visible.filter { $0 == CardOrder.training ? model.training != nil : model.cards[$0] != nil } }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    Picker("Period", selection: $range) {
                        ForEach(DashboardRange.allCases) { Text("\($0.rawValue) days").tag($0) }
                    }
                    .pickerStyle(.segmented)
                    if let problem = model.problem { ProblemLabel(problem: problem) }
                    content
                }
                .padding()
                .frame(maxWidth: 1100)
                .frame(maxWidth: .infinity)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Overview")
            .toolbar {
                Button("Choose the cards", systemImage: "slider.horizontal.3") { editing = true }
            }
            .refreshable { await model.load(key, store: exporter.store, force: true) }
            .sheet(isPresented: $editing) { CardEditor(order: $order) }
            .navigationDestination(for: Page.self) { page in
                switch page {
                case .measure(let name): MetricDetailView(name: name)
                case .training: TrainingView(model: model)
                case .measures: MeasureListView(model: model)
                }
            }
        }
        // On the stack, not on its first page: opening a card must not stop the reading.
        .task(id: key) { await model.load(key, store: exporter.store) }
        .onChange(of: scene) { _, now in
            if now == .background { wasAway = true } else if now == .active, wasAway { (wasAway, visit) = (false, visit + 1) }
        }
    }

    @ViewBuilder private var content: some View {
        if !model.hasCards || model.loaded == nil && names.isEmpty {
            if model.problem == nil { ProgressView("Reading Apple Health").padding(.vertical, 80) }
        } else if model.cards.isEmpty && model.training == nil {
            ContentUnavailableView("No data yet", systemImage: "heart.text.clipboard",
                                   description: Text("Apple Health has no measure for this period, or Sillage may not read it. The permissions are in the Health app, under your profile, Apps."))
        } else {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 16)], spacing: 16) {
                ForEach(names, id: \.self) { name in
                    if name == CardOrder.training, let training = model.training {
                        NavigationLink(value: Page.training) { TrainingCard(data: training) }
                    } else if let card = model.cards[name] {
                        NavigationLink(value: Page.measure(name)) { MeasureCard(card: card, range: model.shown) }
                    }
                }
            }
            .buttonStyle(.plain)
        }
        if model.hasCards {
            NavigationLink(value: Page.measures) {
                Label("All measures", systemImage: "list.bullet").frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered).controlSize(.large)
        }
    }
}

struct ProblemLabel: View {
    let problem: DashboardModel.Problem

    var body: some View {
        Label {
            switch problem {
            case .locked: Text("Apple Health is closed while the iPhone is locked. Pull down to read it again.")
            case .other(let message): Text(verbatim: message)
            }
        } icon: { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
        .font(.subheadline)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The frame that all the cards share.
struct DashboardCard<Content: View>: View {
    let title: String
    let symbol: String
    let color: Color
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label { Text(verbatim: title) } icon: { Image(systemName: symbol).foregroundStyle(color) }
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary).accessibilityHidden(true)
            }
            content
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 20))
        .contentShape(.rect(cornerRadius: 20))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

struct MeasureCard: View {
    let card: MeasureCardData
    let range: DashboardRange

    private var history: MeasureHistory { card.history }

    var body: some View {
        let look = MeasureLook(history.name)
        DashboardCard(title: look.title, symbol: look.symbol, color: look.color) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline) { newest; Spacer(minLength: 12); summary(.trailing) }
                VStack(alignment: .leading, spacing: 4) { newest; summary(.leading) }
            }
            // One point has no scale and no curve.
            if card.buckets.count > 1 {
                MeasureChart(history: history, buckets: card.buckets, step: range.step, isSmall: true)
                    .frame(height: 110)
                    .accessibilityHidden(true)
            }
        }
    }

    private var newest: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: MeasureText.full(card.newest.value, unit: history.unit, name: history.name)).font(.title2.bold()).monospacedDigit()
            Text(verbatim: MeasureText.day(card.newest.date)).font(.caption).foregroundStyle(.secondary)
        }
    }

    private func summary(_ side: HorizontalAlignment) -> some View {
        VStack(alignment: side, spacing: 2) {
            Text("Average \(MeasureText.full(card.average, unit: history.unit, name: history.name))")
            if let trend = card.trend { TrendLabel(change: trend, days: range.rawValue) }
        }
        .font(.caption).foregroundStyle(.secondary)
    }
}

/// Without a colour for good or bad: a higher weight or energy is neither.
struct TrendLabel: View {
    let change: Double
    let days: Int

    private var isSteady: Bool { abs(change) < 0.01 }
    private var percent: String { abs(change).formatted(.percent.precision(.fractionLength(0))) }

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: isSteady ? "arrow.right" : change > 0 ? "arrow.up.right" : "arrow.down.right")
            if isSteady { Text("Steady") } else { Text(verbatim: percent) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
    }

    private var label: Text {
        if isSteady { return Text("Steady against the \(days) days before") }
        return change > 0 ? Text("Up \(percent) against the \(days) days before") : Text("Down \(percent) against the \(days) days before")
    }
}

/// Which cards, and in which order.
struct CardEditor: View {
    @Binding var order: CardOrder
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(order.names, id: \.self) { name in
                        Toggle(isOn: Binding(get: { !order.hidden.contains(name) },
                                             set: { if $0 { order.hidden.remove(name) } else { order.hidden.insert(name) } })) {
                            let look = MeasureLook(name)
                            Label { Text(verbatim: look.title) } icon: { Image(systemName: look.symbol).foregroundStyle(look.color) }
                        }
                    }
                    .onMove { order.names.move(fromOffsets: $0, toOffset: $1) }
                } footer: { Text("Drag a card to move it. A card without data in the period stays hidden.") }
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle("Cards")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}

/// Every measure that has data.
struct MeasureListView: View {
    let model: DashboardModel
    @Environment(Exporter.self) private var exporter
    @State private var search = ""

    private var found: [(look: MeasureLook, last: Date)] {
        (model.measures ?? [:]).map { (MeasureLook($0), $1) }
            .filter { search.isEmpty || $0.look.title.localizedStandardContains(search) }
            .sorted { $0.look.title.localizedStandardCompare($1.look.title) == .orderedAscending }
    }

    var body: some View {
        let found = found
        List {
            if let problem = model.problem { ProblemLabel(problem: problem) }
            ForEach(found, id: \.look.name) { item in
                NavigationLink(value: DashboardView.Page.measure(item.look.name)) {
                    LabeledContent {
                        Text(verbatim: MeasureText.day(item.last))
                    } label: {
                        Label { Text(verbatim: item.look.title) } icon: { Image(systemName: item.look.symbol).foregroundStyle(item.look.color) }
                    }
                }
            }
        }
        .overlay {
            if model.measures == nil {
                if model.problem == nil { ProgressView("Looking for measures") }
            } else if found.isEmpty {
                if search.isEmpty { ContentUnavailableView("No data yet", systemImage: "heart.text.clipboard") } else { ContentUnavailableView.search(text: search) }
            }
        }
        .searchable(text: $search)
        .navigationTitle("All measures")
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.findMeasures(exporter.store) }
        .refreshable { await model.findMeasures(exporter.store) }
    }
}
