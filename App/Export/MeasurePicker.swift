import SillageKit
import SwiftUI

/// Which measures an export holds, by group.
struct MeasurePicker: View {
    @Binding var chosen: Set<String>
    @State private var search = ""

    private func found(_ group: MeasureGroup) -> [String] {
        let words = search.trimmingCharacters(in: .whitespaces)
        return MeasureNames.names(group).filter { words.isEmpty || MeasureNames.title($0).localizedStandardContains(words) }
    }

    var body: some View {
        let groups = MeasureGroup.allCases.map { ($0, found($0)) }.filter { !$0.1.isEmpty }
        List {
            ForEach(groups, id: \.0) { group, names in
                Section {
                    ForEach(names, id: \.self) { name in
                        Toggle(isOn: Binding(get: { chosen.contains(name) }, set: { if $0 { chosen.insert(name) } else { chosen.remove(name) } })) {
                            Text(verbatim: MeasureNames.title(name))
                        }
                    }
                } header: {
                    HStack {
                        Text(group.title)
                        Spacer()
                        let isFull = chosen.isSuperset(of: names)
                        Button { if isFull { chosen.subtract(names) } else { chosen.formUnion(names) } } label: {
                            if isFull { Text("None") } else { Text("All") }
                        }
                        .font(.footnote)
                        .accessibilityLabel(isFull ? Text("Select none: \(String(localized: group.title))") : Text("Select all: \(String(localized: group.title))"))
                    }
                }
            }
        }
        .overlay { if groups.isEmpty { ContentUnavailableView.search(text: search) } }
        .searchable(text: $search)
        .navigationTitle("Measures")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Menu("Selection", systemImage: "checklist") {
                Button("Select all") { chosen = Set(HealthReader.names) }
                Button("Select none") { chosen = [] }
                Button("Usual measures") { chosen = Set(MeasureNames.usual) }
            }
        }
    }
}
