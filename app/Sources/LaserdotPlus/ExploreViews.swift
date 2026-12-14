import LaserdotKit
import SwiftUI

/// Range sliders (0.1.38): size, length, date and picture height as bars of
/// how many files fall where. Drag across bars to keep only those files
/// (a pill like any choice); a click picks one bar; ✕ clears.
struct RangesBar: View {
    @ObservedObject var model: LibraryModel

    var body: some View {
        // A measure with one value (or none) is a line of words under the
        // charts, not a chart of its own (0.1.40: three columns said "All 1
        // file"); one with a range chosen stays a chart, to clear it.
        let flat = LibraryModel.rangeFields.filter { f in
            guard model.rangeToken(f) == nil, let h = model.histograms[f] else { return false }
            return h.bins.count <= 1
        }
        let charted = LibraryModel.rangeFields.filter { !flat.contains($0) }
        VStack(alignment: .leading, spacing: 4) {
            if !charted.isEmpty {
                HStack(alignment: .top, spacing: 14) {
                    ForEach(charted, id: \.self) { f in
                        HistogramView(model: model, field: f, histogram: model.histograms[f], token: model.rangeToken(f))
                    }
                }
            }
            if !flat.isEmpty {
                Text(flat.map { Self.flatText($0, model.histograms[$0]) }.joined(separator: "  ·  "))
                    .font(.caption2).foregroundStyle(.secondary).lineLimit(2)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }

    /// "Length: all 1 file, 0 s–5 s" or "Length: none".
    static func flatText(_ field: String, _ h: Histogram?) -> String {
        let name = L("ranges." + field)
        guard let h, let b = h.bins.first else { return String(format: L("ranges.flatNone"), name) }
        return String(format: L("ranges.flat"), name, countText(Int(h.total), "file"), b.loText + "–" + b.hiText)
    }
}

struct HistogramView: View {
    @ObservedObject var model: LibraryModel
    let field: String
    let histogram: Histogram?
    let token: String?
    @State private var drag: (Int, Int)?
    @State private var hover: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Text(L("ranges." + field)).font(.caption.weight(.semibold)).lineLimit(1)
                Spacer(minLength: 2)
                if token != nil {
                    Button { model.setRange(field, token: nil, label: "") } label: {
                        Image(systemName: "xmark.circle.fill")
                    }
                    .buttonStyle(.plain).foregroundStyle(.secondary).help(L("ranges.clear"))
                }
            }
            if let h = histogram, h.bins.count == 1 {
                // Every file the same: one line, not one big bar.
                Capsule().fill(Color.secondary.opacity(0.3)).frame(height: 3).frame(height: 34, alignment: .bottom)
                Text(String(format: L("ranges.all"), countText(Int(h.total), "file"), h.bins[0].loText + "–" + h.bins[0].hiText))
                    .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            } else if let h = histogram, !h.bins.isEmpty {
                bars(h)
                Text(caption(h)).font(.caption2).foregroundStyle(.secondary).lineLimit(1).monospacedDigit()
            } else {
                RoundedRectangle(cornerRadius: 3).fill(Color.secondary.opacity(0.08)).frame(height: 34)
                Text(histogram == nil ? " " : L("ranges.none")).font(.caption2).foregroundStyle(.tertiary)
            }
        }
        // Never wider than the window gives (four side by side).
        .frame(minWidth: 0, maxWidth: .infinity)
    }

    /// The bars chosen now: the drag, else the range in the search.
    private func chosen(_ h: Histogram) -> ClosedRange<Int>? {
        if let d = drag { return min(d.0, d.1)...max(d.0, d.1) }
        guard let token, let r = token.split(separator: ":", maxSplits: 1).last else { return nil }
        let ends = r.components(separatedBy: "..")
        guard ends.count == 2,
              let i = h.bins.firstIndex(where: { $0.lo == ends[0] }),
              let j = h.bins.lastIndex(where: { $0.hi == ends[1] }), i <= j else { return nil }
        return i...j
    }

    private func bars(_ h: Histogram) -> some View {
        let top = sqrt(Double(max(1, h.bins.map(\.count).max() ?? 1)))
        let sel = chosen(h)
        return GeometryReader { g in
            let w = g.size.width / CGFloat(h.bins.count)
            let index = { (x: CGFloat) in min(max(Int(x / max(w, 1)), 0), h.bins.count - 1) }
            HStack(alignment: .bottom, spacing: min(2, w * 0.15)) {
                ForEach(Array(h.bins.enumerated()), id: \.offset) { i, b in
                    // √ of the count: a few files still show beside thousands.
                    let frac = b.count == 0 ? 0 : max(0.08, sqrt(Double(b.count)) / top)
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill((sel?.contains(i) ?? false) ? Color.accentColor
                            : (hover == i ? Color.primary.opacity(0.45) : Color.secondary.opacity(sel == nil ? 0.45 : 0.22)))
                        .frame(height: max(b.count == 0 ? 1 : 2, g.size.height * frac))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                if case let .active(p) = phase { hover = index(p.x) } else { hover = nil }
            }
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { v in drag = (index(v.startLocation.x), index(v.location.x)) }
                .onEnded { v in
                    let (a, b) = (index(v.startLocation.x), index(v.location.x))
                    drag = nil
                    model.chooseRange(field, h, from: a, to: b)
                })
        }
        .frame(height: 34)
        .help(L("ranges.help"))
        .accessibilityElement()
        .accessibilityLabel(L("ranges." + field))
        .accessibilityValue(caption(h))
    }

    /// Under the bars: the bar pointed at, the bars chosen, or the whole span.
    private func caption(_ h: Histogram) -> String {
        if let i = hover, h.bins.indices.contains(i) {
            let b = h.bins[i]
            return b.loText + "–" + b.hiText + ": " + countText(Int(b.count), "file")
        }
        if let r = chosen(h) {
            let n = h.bins[r].reduce(0) { $0 + $1.count }
            return h.bins[r.lowerBound].loText + "–" + h.bins[r.upperBound].hiText + ": " + countText(Int(n), "file")
        }
        return h.bins[0].loText + "–" + h.bins[h.bins.count - 1].hiText
    }
}

/// What These Have in Common: the facts the selected files share, each a
/// tick; the files they find together, live; Show Files searches for them.
struct CommonView: View {
    @ObservedObject var model: LibraryModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let c = model.common {
                Text(String(format: L("common.title"), c.files)).font(.headline)
                if c.loading {
                    ProgressView().frame(maxWidth: .infinity)
                } else if let p = c.problem {
                    Text(p).foregroundStyle(.secondary)
                } else if c.facts.isEmpty {
                    Text(L("common.none")).foregroundStyle(.secondary)
                } else {
                    Text(L("common.help")).font(.callout).foregroundStyle(.secondary)
                    ScrollView {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(c.facts) { f in
                                Toggle(isOn: Binding(get: { model.common?.chosen.contains(f.token) ?? false },
                                                     set: { _ in model.toggleFact(f) })) {
                                    HStack(spacing: 6) {
                                        // The fact's name reads as the choice; its value
                                        // in grey (0.1.41: a grey name looked disabled).
                                        Text(fieldText(f.field)).frame(width: 90, alignment: .leading)
                                        Text(valueText(f)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                                    }
                                }
                                .toggleStyle(.checkbox)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 280)
                    Group {
                        if let n = c.count {
                            Text(String(format: L("common.finds"), countText(Int(n), "file")))
                        } else if c.chosen.isEmpty {
                            Text(L("common.nothingChosen"))
                        } else {
                            Text(L("common.counting"))
                        }
                    }
                    .font(.callout).foregroundStyle(.secondary).monospacedDigit()
                }
                HStack {
                    Spacer()
                    Button(L("common.cancel")) { model.common = nil }.keyboardShortcut(.cancelAction)
                    Button(L("common.show")) { model.applyCommon() }
                        .keyboardShortcut(.defaultAction)
                        .disabled(c.chosen.isEmpty || c.loading)
                }
            }
        }
        .padding(18)
        .frame(width: 420)
    }

    private func fieldText(_ field: String) -> String {
        let s = L("common.field." + field)
        return s == "common.field." + field ? field.capitalized : s
    }

    private func valueText(_ f: SharedFact) -> String {
        switch f.field {
        case "kind": return kindText(f.value)
        case "folder": return friendlyPath(f.value)
        case "ext", "res": return f.value.uppercased()
        default: return f.value
        }
    }
}
