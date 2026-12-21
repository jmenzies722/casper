import CasperCore
import SwiftUI

struct HistoryView: View {
    @Bindable var model: Model
    @State var showPrompts = false
    @State var selected: UUID?
    @State private var query = ""
    @State private var values: [String: String] = [:]
    @State private var making = false
    @State private var confirmClear = false
    @FocusState private var searching: Bool

    private var library: Library { model.library }
    private var dictations: [Dictation] { library.data.dictations(matching: query) }
    private var prompts: [SavedPrompt] { library.data.prompts(matching: query) }

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 6) {
                    Chip("Dictations", on: !showPrompts) { showPrompts = false; selected = nil }
                    Chip("Prompts", on: showPrompts) { showPrompts = true; selected = nil }
                }
                TextField("Search", text: $query).textFieldStyle(.plain).focused($searching)
                    .padding(.horizontal, 12).frame(height: 36)
                    .background(Theme.well, in: .rect(cornerRadius: 10))
                    .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.line) }
                ScrollView {
                    LazyVStack(spacing: 4) {
                        if showPrompts { ForEach(prompts) { p in row(p.id, p.title, p.body) } }
                        else { ForEach(dictations) { d in row(d.id, d.text, "\(d.app), \(d.at.formatted(.relative(presentation: .named)))") } }
                    }
                }
                .overlay { if (showPrompts ? prompts.isEmpty : dictations.isEmpty) { Text(emptyText).font(.system(size: 13)).foregroundStyle(Theme.soft).multilineTextAlignment(.center).padding() } }
                if !showPrompts && !library.data.dictations.isEmpty {
                    Button("Clear all dictations…") { confirmClear = true }.buttonStyle(.plain).font(.system(size: 13)).foregroundStyle(Theme.soft)
                }
            }
            .padding(16).padding(.top, 20).frame(width: 290).background(Theme.card)
            Group {
                if let p = library.data.prompts.first(where: { $0.id == selected }) { promptDetail(p) }
                else if let d = library.data.dictations.first(where: { $0.id == selected }) { dictationDetail(d) }
                else { VStack(spacing: 12) { Ghost().frame(width: 56, height: 56); Text(showPrompts ? "Pick a prompt" : "Pick a dictation").foregroundStyle(Theme.soft) }.frame(maxWidth: .infinity, maxHeight: .infinity) }
            }
            .padding(22).padding(.top, 14)
        }
        .font(.system(size: 14))
        .frame(minWidth: 780, minHeight: 500)
        .background(Theme.black).foregroundStyle(Theme.text).tint(Theme.blue).environment(\.colorScheme, .dark)
        .onChange(of: selected) { values = [:] }
        .confirmationDialog("Delete all \(library.data.dictations.count) dictations?", isPresented: $confirmClear) {
            Button("Delete all", role: .destructive) { selected = nil; library.change { $0.dictations = [] } }
        } message: { Text("This can't be undone. Saved prompts stay.") }
    }

    private var emptyText: String {
        if !query.isEmpty { return "Nothing matches" }
        return showPrompts ? "Open a dictation and choose Make a prompt" : model.keepHistory ? "What you dictate shows up here" : "History is off in Settings"
    }

    private func row(_ id: UUID, _ title: String, _ sub: String) -> some View {
        Button { selected = id } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).lineLimit(2).multilineTextAlignment(.leading)
                Text(sub).font(.system(size: 12)).foregroundStyle(selected == id ? .white.opacity(0.8) : Theme.soft).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 10).padding(.vertical, 8)
            .background(selected == id ? AnyShapeStyle(Theme.blue) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 10))
            .contentShape(.rect)
        }
        .buttonStyle(.plain).accessibilityAddTraits(selected == id ? .isSelected : [])
    }

    private func dictationDetail(_ d: Dictation) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("\(d.app), \(d.at.formatted(date: .abbreviated, time: .shortened))").font(.system(size: 13)).foregroundStyle(Theme.soft)
            ScrollView { Text(d.text).font(.system(size: 17)).lineSpacing(4).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }
            HStack(spacing: 8) {
                primary(making ? "Making it…" : "Make a prompt") {
                    making = true
                    Task {
                        let p = await Polisher.reusable(d.text)
                        library.change { $0.prompts.insert(p, at: 0) }
                        making = false; query = ""; showPrompts = true; selected = p.id
                    }
                }.disabled(making)
                Button("Insert") { model.reuse(d.text) }.buttonStyle(Quiet())
                Button("Copy") { model.copy(d.text) }.buttonStyle(Quiet())
                Spacer()
                Button("Delete") { selected = nil; library.change { $0.dictations.removeAll { $0.id == d.id } } }.buttonStyle(Quiet())
            }
        }
    }

    private func promptDetail(_ p: SavedPrompt) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            TextField("Title", text: bind(p, \.title)).textFieldStyle(.plain).font(.system(size: 22, weight: .bold))
            TextEditor(text: bind(p, \.body)).font(.system(size: 16)).lineSpacing(3).scrollContentBackground(.hidden)
                .padding(10).background(Theme.well, in: .rect(cornerRadius: 12))
            if p.blanks.isEmpty {
                Text("Put a part that changes in brackets, like [file name], and Casper will ask for it.").font(.system(size: 13)).foregroundStyle(Theme.soft)
            }
            ForEach(p.blanks, id: \.self) { b in
                HStack {
                    Text(b).foregroundStyle(Theme.glow).lineLimit(1).frame(width: 130, alignment: .leading)
                    TextField("Fill in", text: Binding { values[b] ?? "" } set: { values[b] = $0 }).textFieldStyle(.plain)
                        .padding(.horizontal, 12).frame(height: 34).overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.line) }
                }
            }
            HStack(spacing: 8) {
                primary("Insert") { model.reuse(PromptText.fill(p.body, values)) }
                Button("Copy") { model.copy(PromptText.fill(p.body, values)) }.buttonStyle(Quiet())
                Spacer()
                Button("Delete") { selected = nil; library.change { $0.prompts.removeAll { $0.id == p.id } } }.buttonStyle(Quiet())
            }
        }
    }

    private func bind(_ p: SavedPrompt, _ k: WritableKeyPath<SavedPrompt, String>) -> Binding<String> {
        Binding { library.data.prompts.first { $0.id == p.id }?[keyPath: k] ?? "" }
        set: { v in library.change { h in if let i = h.prompts.firstIndex(where: { $0.id == p.id }) { h.prompts[i][keyPath: k] = v } } }
    }

    private func primary(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title).fontWeight(.semibold).padding(.horizontal, 16).frame(height: 42) }
            .buttonStyle(.plain).foregroundStyle(.white).background(Theme.blue, in: .rect(cornerRadius: 12))
    }
}
