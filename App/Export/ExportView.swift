import QuickLook
import SillageKit
import SwiftUI

/// Files made on demand, to share or to keep.
struct ExportView: View {
    @AppStorage("export.form") private var saved = Data()
    @State private var form = ExportForm()
    @State private var presets = ExportPresets()
    @State private var runner = ExportRunner()
    @State private var naming: Naming?
    @State private var name = ""

    private enum Naming: Equatable { case new, rename(ExportPreset) }

    var body: some View {
        NavigationStack {
            Form {
                if !presets.all.isEmpty { presetList }
                choices
            }
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Export")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button("Save as a preset", systemImage: "bookmark") { name = ""; naming = .new }.disabled(form.isEmpty)
                }
            }
            .safeAreaInset(edge: .bottom) { bar }
        }
        .onAppear { if let last = try? JSONDecoder().decode(ExportForm.self, from: saved) { form = last } }
        .onChange(of: form) { _, now in
            if let data = try? JSONEncoder().encode(now) { saved = data }
        }
        .onChange(of: form.format) { _, format in
            if !format.grains.isEmpty, !format.grains.contains(form.grain) { form.grain = .day }
        }
        .sheet(item: $runner.ready) { ReadyView(files: $0) }
        .alert("The export did not work", isPresented: Binding(get: { runner.problem != nil }, set: { if !$0 { runner.problem = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(verbatim: runner.problem ?? "")
        }
        .alert("Name of the preset", isPresented: Binding(get: { naming != nil }, set: { if !$0 { naming = nil } }), presenting: naming) { naming in
            TextField("Name", text: $name)
            Button("Save") {
                let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !name.isEmpty else { return }
                switch naming {
                case .new: presets.add(name, form)
                case .rename(let preset): presets.rename(preset, name)
                }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    // MARK: - Presets

    private var presetList: some View {
        Section {
            ForEach(presets.all) { preset in
                Button { runner.start(preset.form.request(), name: preset.title) } label: {
                    HStack(spacing: 12) {
                        Image(systemName: preset.form.format.symbol).foregroundStyle(.tint).frame(width: 28).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: preset.title).foregroundStyle(.primary)
                            Text(verbatim: "\(preset.form.format.title) · \(String(localized: preset.form.period.title))").font(.footnote).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 8)
                        Image(systemName: "play.circle.fill").font(.title3).foregroundStyle(.tint).accessibilityHidden(true)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .disabled(runner.isRunning)
                .accessibilityElement(children: .combine)
                .accessibilityHint("Makes the files now")
                .swipeActions {
                    Button("Delete", systemImage: "trash", role: .destructive) { presets.delete(preset) }
                    Button("Rename", systemImage: "pencil") { rename(preset) }
                }
                .contextMenu {
                    Button("Use these choices", systemImage: "slider.horizontal.3") { form = preset.form }
                    Button("Rename", systemImage: "pencil") { rename(preset) }
                    Button("Delete", systemImage: "trash", role: .destructive) { presets.delete(preset) }
                }
            }
        } header: { Text("Presets") }
    }

    private func rename(_ preset: ExportPreset) {
        name = preset.title
        naming = .rename(preset)
    }

    // MARK: - Choices

    @ViewBuilder private var choices: some View {
        Section {
            NavigationLink { FormatList(format: $form.format) } label: {
                LabeledContent { Text(verbatim: form.format.title) } label: { Label("Format", systemImage: "doc") }
            }
            Picker(selection: $form.period) {
                ForEach(ExportPeriod.allCases) { Text($0.title).tag($0) }
            } label: { Label("Period", systemImage: "calendar") }
            if form.period == .custom {
                DatePicker("From", selection: $form.from, in: ...Date.now, displayedComponents: .date)
                DatePicker("To", selection: $form.to, in: form.from...max(form.from, .now), displayedComponents: .date)
            }
            if !form.format.grains.isEmpty {
                Picker(selection: $form.grain) {
                    ForEach(form.format.grains) { Text($0.title).tag($0) }
                } label: { Label("Step", systemImage: "ruler") }
            }
        } header: { Text("New export") } footer: { Text(form.format.purpose) }
        Section {
            if form.format.isPerWorkout {
                Label("One file for each workout", systemImage: "figure.run").foregroundStyle(.secondary)
            } else {
                NavigationLink { MeasurePicker(chosen: $form.measures) } label: {
                    LabeledContent { Text(verbatim: form.measures.count.formatted()) } label: { Label("Measures", systemImage: "waveform.path.ecg") }
                }
                Toggle(isOn: $form.includesWorkouts) { Label("Workouts", systemImage: "figure.run") }
            }
        } footer: {
            if !form.format.isPerWorkout, form.grain == .raw || form.grain == .minute {
                Text("Small steps make large files. A long period is cut into one file for each month.")
            }
        }
    }

    private var bar: some View {
        Group {
            if let progress = runner.progress {
                HStack(spacing: 16) {
                    ProgressView(value: progress) { Text("Making the files") }
                    Button("Cancel", role: .cancel) { runner.cancel() }.buttonStyle(.bordered)
                }
                .padding()
                .glassEffect(.regular, in: .rect(cornerRadius: 24))
            } else {
                Button { runner.start(form.request(), name: String(localized: "Health report")) } label: {
                    Text("Make the files").frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .tint(.deepAccent)
                .controlSize(.large)
                .disabled(form.isEmpty)
                .accessibilityIdentifier("export")
            }
        }
        .frame(maxWidth: 560)
        .padding(.horizontal)
        .padding(.bottom, 8)
    }
}

private struct FormatList: View {
    @Binding var format: ExportFormat
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List(ExportFormat.allCases) { choice in
            Button { format = choice; dismiss() } label: {
                HStack(spacing: 12) {
                    Image(systemName: choice.symbol).foregroundStyle(.tint).frame(width: 28).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: choice.title)
                        Text(choice.purpose).font(.footnote).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 8)
                    if choice == format { Image(systemName: "checkmark").foregroundStyle(.tint).accessibilityHidden(true) }
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(choice == format ? .isSelected : [])
        }
        .navigationTitle("Format")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// The files of an export: a look at them, then the share sheet or a folder.
private struct ReadyView: View {
    let files: ExportedFiles
    @Environment(\.dismiss) private var dismiss
    @State private var archive: URL?
    @State private var asArchive = false
    @State private var zipping = false
    @State private var problem: String?
    @State private var going: Way?
    @State private var preview: URL?

    private enum Way: String, Identifiable { case share, save; var id: String { rawValue } }

    private var sizes: [URL: Int] {
        Dictionary(files.urls.map { ($0, (try? $0.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0) }, uniquingKeysWith: { first, _ in first })
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button("Share", systemImage: "square.and.arrow.up") { go(.share) }
                    Button("Save to Files", systemImage: "folder") { go(.save) }
                    if files.urls.count > 1 { Toggle("As one .zip file", isOn: $asArchive) }
                    if zipping { ProgressView().frame(maxWidth: .infinity) }
                } footer: {
                    if let problem { Text(verbatim: problem).foregroundStyle(.red) }
                }
                .disabled(zipping)
                let sizes = sizes
                Section {
                    ForEach(files.urls, id: \.self) { url in
                        Button { preview = url } label: {
                            LabeledContent { Text(Int64(sizes[url] ?? 0), format: .byteCount(style: .file)) } label: {
                                Text(verbatim: url.lastPathComponent).foregroundStyle(.primary)
                            }
                        }
                    }
                } header: { Text(files.urls.count == 1 ? "1 file" : "\(files.urls.count) files") }
            }
            .navigationTitle(Text(verbatim: files.name))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .quickLookPreview($preview, in: files.urls)
        }
        .presentationDetents([.medium, .large])
        .sheet(item: $going) { way in
            let urls = asArchive ? [archive].compactMap { $0 } : files.urls
            Group {
                switch way {
                case .share: ShareSheet(urls: urls).presentationDetents([.medium, .large])
                case .save: SaveToFiles(urls: urls)
                }
            }
            .ignoresSafeArea()
        }
        .onAppear { asArchive = files.urls.count > 5 }
        .onDisappear { if let archive { ExportService.discard([archive]) } }
    }

    private func go(_ way: Way) {
        problem = nil
        guard asArchive, archive == nil else { going = way; return }
        zipping = true
        Task {
            do {
                archive = try await ExportService.zip(files.urls, name: files.name)
                going = way
            } catch { problem = error.localizedDescription }
            zipping = false
        }
    }
}
