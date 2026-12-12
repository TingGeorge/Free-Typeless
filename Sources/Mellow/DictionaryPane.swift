import SwiftUI
import DictationCore

struct DictionaryPane: View {
    @AppStorage("dictionary") private var stored = ""
    @State private var heard = ""
    @State private var written = ""
    @State private var query = ""
    @State private var undo: String?
    @State private var editing: Term?
    private var filtered: [Term] {
        if query.isEmpty { return entries }
        return entries.filter { $0.heard.localizedCaseInsensitiveContains(query) || $0.written.localizedCaseInsensitiveContains(query) }
    }
    @FocusState private var input: Field?
    private enum Field { case source, replacement }

    private var entries: [Term] { Term.parse(stored) }
    private var duplicate: Int? {
        let key = heard.trimmingCharacters(in: .whitespacesAndNewlines)
        return entries.firstIndex { $0.heard.caseInsensitiveCompare(key) == .orderedSame }
    }

    private var conflict: Bool {
        guard let editing, let duplicate else { return false }
        return entries[duplicate] != editing
    }

    private func save() {
        guard let term = Term(heard, written) else { return }
        var list = entries
        let current = editing.flatMap { list.firstIndex(of: $0) }
        if let duplicate, current != nil && duplicate != current { return }
        undo = stored
        if let index = current ?? duplicate { list[index] = term }
        else { list.append(term) }
        stored = Term.store(list)
        editing = nil
        query = ""
        heard = ""
        written = ""
        input = .source
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Correct names, acronyms and words that Mellow often mishears.")
                .font(.system(size: 14)).foregroundStyle(.secondary)
            HStack(alignment: .bottom, spacing: 12) {
                field("Heard as", "get hub", $heard, .source)
                Image(systemName: "arrow.right").foregroundStyle(.secondary).frame(height: 36)
                field("Replace with", "GitHub", $written, .replacement)
                if editing != nil {
                    Button { editing = nil; heard = ""; written = "" } label: { Image(systemName: "xmark") }
                        .buttonStyle(.plain).help("Cancel edit")
                }
                Button(duplicate == nil && editing == nil ? "Add" : "Update") { save() }
                    .buttonStyle(MinorAction(prominent: true)).frame(height: 36)
                    .disabled(Term(heard, written) == nil || conflict)
            }.padding(18).modifier(Surface()).padding(.top, 24)
            if conflict { Text("That phrase already has a replacement.").font(.callout).foregroundStyle(.secondary) }
            HStack(spacing: 7) {
                SectionTitle("Your words")
                Text(String(entries.count)).font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
                    .padding(.horizontal, 6).frame(height: 19).background(.primary.opacity(0.06), in: Capsule())
                Spacer()
                if undo != nil {
                    Button("Undo") {
                        if let undo { stored = undo }
                        undo = nil
                        heard = ""
                        written = ""
                        editing = nil
                        query = ""
                    }.buttonStyle(.plain).foregroundStyle(Palette.signal)
                }
                if entries.count > 4 || !query.isEmpty {
                    TextField("Search words", text: $query).textFieldStyle(.roundedBorder).frame(width: 170)
                }
            }.padding(.top, 30).padding(.bottom, 13)
            Divider()
            if entries.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "book.closed").font(.system(size: 22, weight: .medium))
                        .foregroundStyle(Palette.signal).frame(width: 48, height: 48)
                        .background(Palette.signal.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
                    Text("No words yet").font(.system(size: 15, weight: .semibold))
                    Text("Add a pair above to apply it to future dictations.")
                        .foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if filtered.isEmpty {
                Text("No matching words").foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(filtered.enumerated()), id: \.offset) { _, term in
                            HStack(spacing: 16) {
                                Text(term.heard).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                                Image(systemName: "arrow.right").foregroundStyle(.secondary)
                                Text(term.written).frame(maxWidth: .infinity, alignment: .leading)
                                Button {
                                    editing = term
                                    heard = term.heard
                                    written = term.written
                                    input = .replacement
                                } label: { Image(systemName: "pencil") }.help("Edit")
                                Button {
                                    var list = entries
                                    guard let index = list.firstIndex(of: term) else { return }
                                    if editing == term { editing = nil; heard = ""; written = "" }
                                    undo = stored
                                    list.remove(at: index)
                                    stored = Term.store(list)
                                } label: { Image(systemName: "trash") }.help("Remove")
                            }.buttonStyle(.plain).lineLimit(1).frame(height: 45)
                            Divider()
                        }
                    }
                }
            }
            Label("Stored on this Mac", systemImage: "lock").font(.callout).foregroundStyle(.secondary)
                .padding(.top, 12)
        }.padding(.bottom, 7)
    }

    private func field(_ label: String, _ example: String, _ value: Binding<String>, _ role: Field) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label).font(.system(size: 12.5, weight: .medium))
            TextField(example, text: value).textFieldStyle(.plain)
                .focused($input, equals: role)
                .padding(.horizontal, 11).frame(height: 36)
                .overlay(RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(input == role ? Palette.signal : Color.primary.opacity(0.13)))
                .onSubmit {
                    if role == .source { input = .replacement } else { save() }
                }.accessibilityLabel(label)
        }
    }
}
