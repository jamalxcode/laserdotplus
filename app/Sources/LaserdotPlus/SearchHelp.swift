import AppKit
import LaserdotKit
import SwiftUI

/// The file's name with the letters the search matched in bold.
func nameText(_ h: Hit) -> Text {
    guard !h.match.isEmpty else { return Text(h.name) }
    var a = AttributedString(h.name)
    let n = a.unicodeScalars.count
    for r in h.match where r.lowerBound >= 0 && r.upperBound <= n {
        let scalars = a.unicodeScalars // fresh indices after each change
        let lo = scalars.index(scalars.startIndex, offsetBy: r.lowerBound)
        let hi = scalars.index(scalars.startIndex, offsetBy: r.upperBound)
        a[lo ..< hi].inlinePresentationIntent = .stronglyEmphasized
    }
    return Text(a)
}

/// Why a file is in the results when its name does not say it: the detail
/// that matched ("Artist: Fairouz") or a close spelling.
func whyText(_ h: Hit) -> String? {
    if let f = h.whyField, let v = h.whyValue {
        let key = "why." + f
        let label = L(key) == key ? f : L(key)
        return String(format: L("why.detail"), label, v)
    }
    return h.typo ? L("why.typo") : nil
}

/// Compare Places: which files are only on one place, or on both (matched by
/// name and size), within what the search box finds.
struct ComparePlacesView: View {
    @ObservedObject var model: LibraryModel
    @ObservedObject var drives: DrivesModel
    @Environment(\.dismiss) private var dismiss
    @State private var a = "local"
    @State private var b = ""
    @State private var mode = "only_a"
    @State private var result: Comparison?
    @State private var running = false
    @State private var problem: String?
    @State private var selection: Set<String> = []

    struct Choice: Hashable { let id: String; let label: String }

    /// This Mac, then the drives whose index is ready.
    private var places: [Choice] {
        [Choice(id: "local", label: L("place.thisMac"))]
            + drives.drives.filter { $0.state == "attached" }.map { Choice(id: $0.name, label: $0.name) }
    }

    private func label(_ id: String) -> String { places.first { $0.id == id }?.label ?? id }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L("compare.title")).font(.title2.weight(.semibold))
            Text(L("compare.help")).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Picker(L("compare.a"), selection: $a) { ForEach(places, id: \.id) { Text($0.label).tag($0.id) } }
                Picker(L("compare.b"), selection: $b) { ForEach(places, id: \.id) { Text($0.label).tag($0.id) } }
                Button(L("compare.run")) { run() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(a == b || b.isEmpty || running)
            }
            let scope = scopeWords
            if !scope.isEmpty {
                Text(String(format: L("compare.scope"), scope)).font(.caption).foregroundStyle(.secondary)
            }
            if running {
                ProgressView().controlSize(.small)
            } else if let problem {
                Text(problem).foregroundStyle(.red)
            } else if let r = result {
                Picker("", selection: $mode) {
                    Text(String(format: L("compare.onlyA"), label(a), Int(r.onlyA))).tag("only_a")
                    Text(String(format: L("compare.onlyB"), label(b), Int(r.onlyB))).tag("only_b")
                    Text(String(format: L("compare.both"), Int(r.both))).tag("both")
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .onChange(of: mode) { _, _ in run() }
                Text(String(format: L("compare.size"), bytesText(r.bytes))).font(.callout).foregroundStyle(.secondary)
                Table(r.files, selection: $selection) {
                    TableColumn(L("column.name")) { h in Text(h.name).lineLimit(1).truncationMode(.middle) }
                    TableColumn(L("column.size")) { h in Text(bytesText(h.size)).monospacedDigit().foregroundStyle(.secondary) }
                        .width(min: 50, ideal: 80)
                    TableColumn(L("column.where")) { h in Text(whereText(h.path)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.head) }
                }
                .contextMenu(forSelectionType: String.self) { ids in
                    let hits = r.files.filter { ids.contains($0.path) }
                    Button(L("action.open")) { model.open(hits) }
                    Button(L("action.reveal")) { model.reveal(hits) }
                } primaryAction: { ids in
                    model.reveal(r.files.filter { ids.contains($0.path) })
                }
                .frame(minHeight: 240)
            } else {
                Spacer(minLength: 0)
            }
            HStack {
                Spacer()
                Button(L("compare.done")) { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(20)
        .frame(minWidth: 640, minHeight: 460)
        .onAppear {
            if b.isEmpty { b = places.dropFirst().first?.id ?? "" }
            if SelfTest.active, !b.isEmpty { run() }
        }
    }

    /// The search box's words and choices, without the place (both places
    /// are compared).
    private var scopeWords: String {
        let q = model.effectiveQuery
        let place = model.place.token ?? ""
        return q.replacingOccurrences(of: place, with: "")
            .replacingOccurrences(of: "-kind:folder", with: "")
            .trimmingCharacters(in: .whitespaces)
    }

    private func run() {
        guard a != b, !b.isEmpty else { return }
        running = true
        problem = nil
        let (engine, a, b, mode, scope) = (model.engine, a, b, mode, scopeWords)
        DispatchQueue.global(qos: .userInitiated).async {
            let outcome = Result { try engine.compare(a: a, b: b, scope: scope, mode: mode) }
            DispatchQueue.main.async {
                running = false
                switch outcome {
                case let .success(r): result = r
                case let .failure(e): problem = (e as? LaserdotError)?.message ?? e.localizedDescription
                }
            }
        }
    }
}

/// Under the search box while typing: what the word could be, with how many
/// files each finds. Click, Tab (the picked or first one), → (the grey
/// completion), or ↓ and Return puts it in the box.
struct SuggestionRow: View {
    @ObservedObject var model: LibraryModel

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(Array(model.suggestions.enumerated()), id: \.offset) { i, s in
                    Button { model.pick(s) } label: {
                        HStack(spacing: 4) {
                            if !s.detail.isEmpty { Text(suggestionDetail(s.detail)).foregroundStyle(.secondary) }
                            Text(s.label)
                            if s.count > 0 { Text(Int(s.count).formatted()).foregroundStyle(.secondary).monospacedDigit() }
                        }
                        .font(.callout)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(model.suggestionPick == i ? Color.accentColor.opacity(0.25) : Color.primary.opacity(0.07)))
                    }
                    .buttonStyle(.plain)
                    .help(s.insert)
                }
            }
        }
        .accessibilityLabel(Text(L("suggest.title")))
    }
}

/// A suggestion's kind in words ("Artist", "Kind"): the choice row's group
/// names, else the filter's own word.
func suggestionDetail(_ d: String) -> String {
    let why = "why." + d
    if L(why) != why { return L(why) }
    let key = "refine.group." + d
    return L(key) == key ? d : L(key)
}
