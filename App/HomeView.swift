import SillageKit
import SwiftUI
import UniformTypeIdentifiers

struct HomeView: View {
    @Environment(Exporter.self) private var exporter
    @State private var choosing = false
    @State private var confirming = false

    var body: some View {
        NavigationStack {
            List {
                if exporter.asked { status } else { welcome }
                Section {
                    Button { choosing = true } label: {
                        LabeledContent {
                            Group {
                                switch exporter.place {
                                case .iCloud: Text(verbatim: "iCloud Drive › Sillage")
                                case .chosen: Text("Chosen")
                                case .phone: Text("To choose")
                                }
                            }.foregroundStyle(.secondary)
                        } label: { Label("Folder", systemImage: "folder") }
                    }
                    .foregroundStyle(.primary)
                    if exporter.place == .chosen {
                        Button("Use the Sillage folder in iCloud Drive") { Task { await exporter.useOwnFolder() } }
                    }
                    NavigationLink { MeasuresView() } label: {
                        LabeledContent {
                            Text("\(HealthReader.measureTypes.count - exporter.off.count)")
                        } label: { Label("Measures", systemImage: "waveform.path.ecg") }
                    }
                } footer: {
                    if exporter.place == .phone {
                        Text("iCloud Drive is off for Sillage. Turn it on in Settings, or choose a folder. Until then, the files wait on this iPhone.")
                    } else {
                        Text("The copy of a file on this iPhone is removed once iCloud has it. Workouts are FIT files, and each day of measures is a JSON file.")
                    }
                }
                if exporter.asked {
                    Section {
                        Button("Write everything again", systemImage: "arrow.counterclockwise") { confirming = true }
                            .confirmationDialog("Write every file again?", isPresented: $confirming, titleVisibility: .visible) {
                                Button("Write everything again") { Task { await exporter.startOver() } }
                            } message: { Text("The files that did not change stay as they are.") }
                    }
                }
                Section { } footer: {
                    Text("Sillage has no server. Only the maps of your routes load from the network, from Apple. iOS keeps Apple Health closed while the iPhone is locked, so the files follow when you unlock it.")
                }
            }
            .navigationTitle("Sillage")
            .refreshable { await exporter.sync() }
            .fileImporter(isPresented: $choosing, allowedContentTypes: [.folder]) { result in
                if case .success(let url) = result { Task { await exporter.choose(url) } }
            }
        }
    }

    private var welcome: some View {
        Section {
            VStack(alignment: .leading, spacing: 12) {
                Image(systemName: "point.topleft.down.to.point.bottomright.curvepath.fill")
                    .font(.largeTitle).foregroundStyle(.tint).accessibilityHidden(true)
                Text("Your health data, as files you own").font(.title2.bold())
                Text("Sillage reads Apple Health and writes each workout and each day as files in iCloud Drive. New data follows on its own.")
                    .foregroundStyle(.secondary)
                Button { Task { await exporter.authorize() } } label: {
                    Text("Allow Apple Health").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent).tint(.deepAccent).controlSize(.large).accessibilityIdentifier("allow")
            }
            .padding(.vertical, 8)
        }
    }

    @ViewBuilder private var status: some View {
        Section {
            LabeledContent("Workouts", value: exporter.ledger.files.count.formatted())
                .accessibilityIdentifier("workouts")
            LabeledContent("Last export") {
                if let last = exporter.ledger.lastRun { Text(last, format: .dateTime.day().month().hour().minute()) } else { Text("Not yet") }
            }
            if exporter.place != .phone, !exporter.ledger.onPhone.isEmpty {
                LabeledContent("Waiting for iCloud", value: exporter.ledger.onPhone.count.formatted())
            }
            switch exporter.phase {
            case .idle: EmptyView()
            case .workouts(let count): progress("Writing workouts: \(count)")
            case .days: progress("Writing the last days")
            case .history(let day): progress("Going back in time: \(day)")
            }
            if let problem = exporter.problem { Label(text(problem), systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
            if let problem = exporter.askProblem {
                Label { Text(verbatim: problem) } icon: { Image(systemName: "exclamationmark.triangle.fill") }.foregroundStyle(.orange)
                Button("Allow Apple Health") { Task { await exporter.askForNew(); await exporter.sync() } }
            }
        }
        if !exporter.isPastDone {
            Section {
                ProgressView(value: exporter.historyProgress) { Text("Past days") }
            } footer: {
                Text("The first export takes a while. Keep the app open, or let it go on when the iPhone charges.")
            }
        } else {
            Section { Label("All past days are written", systemImage: "checkmark.circle.fill").foregroundStyle(.green).accessibilityIdentifier("done") }
        }
    }

    private func progress(_ text: LocalizedStringKey) -> some View {
        HStack { Text(text).foregroundStyle(.secondary); Spacer(); ProgressView() }
    }

    private func text(_ problem: Exporter.Problem) -> LocalizedStringKey {
        switch problem {
        case .folder: "The folder cannot be opened. Choose it again."
        case .locked: "The iPhone was locked. The export goes on at the next unlock."
        case .other(let message): "\(message)"
        }
    }
}

struct MeasuresView: View {
    @Environment(Exporter.self) private var exporter
    @State private var search = ""

    private var names: [String] {
        HealthReader.names.filter { search.isEmpty || MeasureNames.title($0).localizedStandardContains(search) }
            .sorted { MeasureNames.title($0).localizedStandardCompare(MeasureNames.title($1)) == .orderedAscending }
    }

    var body: some View {
        List {
            Section {
                ForEach(names, id: \.self) { name in
                    Toggle(isOn: Binding(get: { !exporter.off.contains(name) },
                                         set: { if $0 { exporter.off.remove(name) } else { exporter.off.insert(name) } })) {
                        Text(verbatim: MeasureNames.title(name))
                    }
                }
            } footer: { Text("A change applies to the next days that are written.") }
        }
        .searchable(text: $search)
        .navigationTitle("Measures")
        .navigationBarTitleDisplayMode(.inline)
    }
}
