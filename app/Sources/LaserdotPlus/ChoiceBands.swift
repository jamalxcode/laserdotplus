import LaserdotKit
import SwiftUI

/// Laserdot's compact choices, under the toolbar: each family (what, file,
/// picture, time, photo, music, document) is a band of its own colour and
/// icon, its groups' values as chips with counts, wrapping onto a few rows.
/// A click narrows to a value (several in a group: any of them); ⌥-click
/// leaves it out. Chosen values move into the search box as pills. The calm
/// view shows each group's biggest values and the first bands; More choices
/// shows the rest.
/// Only the values the bands show are watched (the critique: every change in
/// the window — a click, a selection — redrew every chip): the bands redraw
/// when their choices change, nothing else.
struct ChoicesArea: View {
    @ObservedObject var model: LibraryModel

    var body: some View {
        let chosen = Set(model.filters.filter { !$0.value.isEmpty }.keys)
        // Drop-down filters and the kinds as big buttons (0.1.49, the owner's
        // redesign); More opens every choice as bands, as before.
        // Every group, chosen values included: a chosen kind stays as a ticked
        // button, a menu keeps its ticks.
        FilterMenus(model: model, open: model.groups, on: model.chosenTokens, allChoices: model.allChoices,
                    chosen: chosen, hasFilters: model.hasFilters).equatable()
        if model.allChoices {
            ChoiceBands(model: model, open: model.openGroups, allChoices: true, chosen: chosen).equatable()
        }
    }
}

/// A row of drop-downs, one per kind of choice (Folder, Date, Size, Camera…,
/// each listing what can be chosen with how many files), "+ More" and Clear
/// filters; under it the kinds (Photos 2,491 · Videos 183…) as big buttons.
struct FilterMenus: View, Equatable {
    let model: LibraryModel
    let open: [RefineGroup]
    /// The tokens the search has (chosen or left out).
    let on: Set<String>
    let allChoices: Bool
    let chosen: Set<String>
    let hasFilters: Bool

    static func == (a: FilterMenus, b: FilterMenus) -> Bool {
        a.open == b.open && a.on == b.on && a.allChoices == b.allChoices && a.chosen == b.chosen && a.hasFilters == b.hasFilters
    }

    static let maxMenus = 7

    var body: some View {
        let groups = RefineLogic.arranged(open).filter { $0.options.contains { ChoiceBands.isLive($0) || isOn($0) } }
        let kinds = groups.first { $0.id == "kind" }
        let menus = groups.filter { $0.id != "kind" }
        VStack(alignment: .leading, spacing: 6) {
            if !menus.isEmpty || hasFilters {
                HStack(spacing: 6) {
                    ForEach(menus.prefix(Self.maxMenus), id: \.id) { g in menu(g) }
                    if menus.count > Self.maxMenus || allChoices {
                        Button(allChoices ? L("choices.fewer") : "+ " + String(format: L("filters.more"), menus.count - Self.maxMenus)) {
                            model.allChoices.toggle()
                        }
                        .help(L("filters.more.help"))
                    }
                    Spacer(minLength: 4)
                    if hasFilters {
                        Button(L("filters.clear")) { model.clearFilters() }.buttonStyle(.link)
                    }
                }
                .controlSize(.regular)
            }
            if let kinds {
                HStack(spacing: 8) {
                    ForEach(kinds.options.filter { ChoiceBands.isLive($0) || isOn($0) }.prefix(8), id: \.token) { o in kindButton(o, in: kinds) }
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
    }

    private func isOn(_ o: RefineOption) -> Bool { !o.isExcluded && (o.isSelected || on.contains(o.token)) }

    private func menu(_ g: RefineGroup) -> some View {
        let picked = g.options.filter { isOn($0) && !$0.isExcluded }.count
        return Menu {
            ForEach(g.options.filter { ChoiceBands.isLive($0) || isOn($0) }.prefix(40), id: \.token) { o in
                let label = ChoiceBands.label(o)
                Toggle(isOn: Binding(get: { isOn(o) }, set: { _ in model.toggle(g.id, o.token, label: label) })) {
                    Text(o.count > 0 ? "\(label)   \(o.count)" : label)
                }
            }
            if picked > 0 {
                Divider()
                Button(L("filters.clearOne")) {
                    for o in g.options where isOn(o) { model.toggle(g.id, o.token, label: ChoiceBands.label(o)) }
                }
            }
        } label: {
            Text(ChoiceBands.groupTitle(g.id) + (picked > 0 ? " · \(picked)" : ""))
                .fontWeight(picked > 0 ? .semibold : .regular)
        }
        .fixedSize()
        .tint(picked > 0 ? .accentColor : nil)
        .help(String(format: L("filters.menu.help"), ChoiceBands.groupTitle(g.id)))
    }

    private func kindButton(_ o: RefineOption, in g: RefineGroup) -> some View {
        let label = ChoiceBands.label(o)
        let on = isOn(o) && !o.isExcluded
        let kind = Palette.kind(ofToken: o.token)
        let color = kind.map { Palette.kind($0) } ?? Color.accentColor
        return Button {
            if NSEvent.modifierFlags.contains(.option) { model.exclude(g.id, o.token, label: label) } else { model.toggle(g.id, o.token, label: label) }
        } label: {
            HStack(spacing: 6) {
                if on { Image(systemName: "checkmark").font(.caption.weight(.bold)) }
                else if let kind { Image(systemName: Palette.kindIcon(kind)).foregroundStyle(color) }
                Text(label).font(.callout.weight(.medium))
                Text(o.count.formatted()).font(.caption.monospacedDigit())
                    .padding(.horizontal, 6).padding(.vertical, 1)
                    .background(Capsule().fill(on ? Color.white.opacity(0.25) : Color.secondary.opacity(0.15)))
            }
            .padding(.horizontal, 12).padding(.vertical, 5)
            .foregroundStyle(on ? Color.white : Color.primary)
            .background(Capsule().fill(on ? color : Color.secondary.opacity(0.08)))
            .overlay(Capsule().strokeBorder(on ? Color.clear : Color.secondary.opacity(0.3)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(String(format: L("choices.help"), label))
    }
}

struct ChoiceBands: View, Equatable {
    let model: LibraryModel
    let open: [RefineGroup]
    let allChoices: Bool
    /// Groups with a value chosen: their other values add to it ("or").
    let chosen: Set<String>

    static func == (a: ChoiceBands, b: ChoiceBands) -> Bool { a.allChoices == b.allChoices && a.open == b.open && a.chosen == b.chosen }
    /// Groups whose quiet values (no results now) are unfolded.
    @State private var revealed: Set<String> = []
    /// Bands opened to all their lines (each starts as one line — the review:
    /// the choices took a third of the window before any file showed).
    @State private var unfolded: Set<String> = []

    static func isLive(_ o: RefineOption) -> Bool { o.count > 0 || o.isWaitingDrive }
    static func hasLive(_ g: RefineGroup) -> Bool { g.options.contains(where: isLive) }

    var body: some View {
        let calm = RefineLogic.compact(RefineLogic.arranged(open), expanded: allChoices)
        if !open.isEmpty {
            // The top area scrolls (it can be made smaller or bigger).
            Group {
                let all = RefineLogic.bands(calm.shown)
                let everyLive = all.filter { $0.groups.contains(where: Self.hasLive) }
                // One band at first (0.1.46: the bands took a quarter of the
                // window before any file): the first, and any with a choice
                // made; More choices opens the rest.
                let liveBands = allChoices ? everyLive : everyLive.enumerated()
                    .filter { $0.offset == 0 || $0.element.groups.contains { chosen.contains($0.id) } }.map(\.element)
                let foldedGroups = everyLive.filter { b in !liveBands.contains { $0.family == b.family } }.reduce(0) { $0 + $1.groups.count }
                let quietBands = allChoices ? all.filter { !$0.groups.contains(where: Self.hasLive) } : []
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(liveBands, id: \.family) { band in
                        let isOpen = unfolded.contains(band.family) || allChoices
                        HStack(alignment: .top, spacing: 6) {
                            Capsule().fill(Self.color(band.family)).frame(width: 4)
                            // The band's icon folds and unfolds it.
                            Button {
                                if unfolded.contains(band.family) { unfolded.remove(band.family) } else { unfolded.insert(band.family) }
                            } label: {
                                HStack(spacing: 1) {
                                    Image(systemName: isOpen ? "chevron.down" : "chevron.right")
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundStyle(.secondary)
                                    Image(systemName: Self.icon(band.family))
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(Self.color(band.family))
                                }
                                .frame(width: 28, height: 20)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .help(String(format: L(isOpen ? "choices.fold" : "choices.unfold"),
                                         band.groups.map { Self.groupTitle($0.id) }.joined(separator: ", ")))
                            .accessibilityLabel(Text(String(format: L(isOpen ? "choices.fold" : "choices.unfold"),
                                                            band.groups.map { Self.groupTitle($0.id) }.joined(separator: ", "))))
                            FlowLayout(spacing: 4, lineSpacing: 5, maxLines: isOpen ? 0 : 1) {
                                ForEach(Array(band.groups.enumerated()), id: \.element.id) { gi, g in
                                    // A group with a choice made: its values add
                                    // to it (0.1.40: "Kind: Videos" beside a
                                    // chosen kind:image read as a swap).
                                    Text(chosen.contains(g.id) ? String(format: L("choices.orGroup"), Self.groupTitle(g.id)) : Self.groupTitle(g.id))
                                        .font(.caption.weight(.medium))
                                        .foregroundStyle(.secondary)
                                        .help(chosen.contains(g.id) ? L("choices.orGroup.help") : "")
                                        .padding(.leading, gi == 0 ? 0 : 12)
                                        .fixedSize()
                                    // What can be chosen, then the rest folded into
                                    // a small "+N" (click to see them).
                                    // At most 40 chips a group (a drive with thousands
                                    // of folders drew them all and stalled the window);
                                    // the rest fold into "+N" with the quiet ones.
                                    let allLive = g.options.filter(Self.isLive)
                                    let live = Array(allLive.prefix(40))
                                    let quiet = Array(allLive.dropFirst(40)) + g.options.filter { !Self.isLive($0) }
                                    ForEach(live, id: \.token) { o in
                                        chip(o, in: g).fixedSize()
                                    }
                                    if revealed.contains(g.id) {
                                        ForEach(quiet, id: \.token) { o in
                                            chip(o, in: g).fixedSize()
                                        }
                                    }
                                    if !quiet.isEmpty {
                                        Button(revealed.contains(g.id) ? "−" : "+\(quiet.count)") {
                                            if revealed.contains(g.id) { revealed.remove(g.id) } else { revealed.insert(g.id) }
                                        }
                                        .buttonStyle(.plain)
                                        .font(.system(size: 10))
                                        .foregroundStyle(.tertiary)
                                        .help(String(format: L("choices.quiet"), quiet.count))
                                        .fixedSize()
                                    }
                                }
                            }
                            .padding(.vertical, 3)
                        }
                        .padding(.leading, 4)
                        .padding(.trailing, 8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        // One cue per band (its stripe and icon): no tinted box.
                    }
                    if !quietBands.isEmpty {
                        // Bands with nothing to choose now: one short line.
                        Text(String(format: L("choices.nothingIn"),
                                    quietBands.flatMap(\.groups).map { Self.groupTitle($0.id) }.joined(separator: " · ")))
                            .font(.system(size: 10))
                            .foregroundStyle(.tertiary)
                            .lineLimit(2)
                            .padding(.leading, 6)
                    }
                    if calm.hidden + foldedGroups > 0 || allChoices {
                        Button(allChoices ? L("choices.fewer") : String(format: L("choices.more"), calm.hidden + foldedGroups)) {
                            model.allChoices.toggle()
                        }
                        .buttonStyle(.link)
                        .font(.caption)
                        .padding(.leading, 6)
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
            }
        }
    }

    @ViewBuilder private func chip(_ o: RefineOption, in g: RefineGroup) -> some View {
        let label = Self.label(o)
        if o.count == 0 && !o.isWaitingDrive {
            // Nothing to choose here now: small and quiet, it grows back into
            // a chip as soon as it gives results.
            Text(label)
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
                .padding(.horizontal, 2)
                .padding(.vertical, 3)
                .help(String(format: L("choices.none"), label))
        } else {
            liveChip(o, label: label, in: g)
        }
    }

    @ViewBuilder private func liveChip(_ o: RefineOption, label: String, in g: RefineGroup) -> some View {
        // Kinds and file types wear their kind's colour and icon.
        if let kind = Palette.kind(ofToken: o.token), g.id == "kind" || g.id == "type" {
            chipButton(o, label: label, in: g, icon: Palette.kindIcon(kind), color: Palette.kind(kind))
                .buttonStyle(TintedChipStyle(color: Palette.kind(kind)))
        } else {
            chipButton(o, label: label, in: g, icon: nil, color: nil)
        }
    }

    private func chipButton(_ o: RefineOption, label: String, in g: RefineGroup, icon: String?, color: Color?) -> some View {
        Button {
            if NSEvent.modifierFlags.contains(.option) {
                model.exclude(g.id, o.token, label: label)
            } else {
                model.toggle(g.id, o.token, label: label)
            }
        } label: {
            HStack(spacing: 3) {
                if let icon, let color {
                    Image(systemName: icon).font(.system(size: 10, weight: .semibold)).foregroundStyle(color)
                        .accessibilityHidden(true)
                }
                Text("\(label) ").font(.system(size: 12)) + Text(o.count > 0 ? "\(o.count)" : "").font(.system(size: 12)).foregroundColor(.secondary)
            }
        }
        .help(String(format: L("choices.help"), label))
        .accessibilityLabel(Text(o.count > 0 ? "\(label), \(o.count)" : label))
        .contextMenu {
            Button(L("choices.leaveOut")) { model.exclude(g.id, o.token, label: label) }
        }
    }

    static func groupTitle(_ id: String) -> String {
        let s = L("refine.group." + id)
        return s == "refine.group." + id ? id.capitalized : s
    }

    static func label(_ o: RefineOption) -> String {
        if let k = o.key {
            let s = L("refine." + k)
            if s != "refine." + k { return s }
        }
        return o.label
    }

    /// Okabe–Ito colours (distinct for colour-blind eyes), one per family.
    static func color(_ family: String) -> Color {
        func rgb(_ r: Double, _ g: Double, _ b: Double) -> Color { Color(red: r / 255, green: g / 255, blue: b / 255) }
        switch family {
        case "where": return rgb(0, 114, 178)
        case "what": return rgb(230, 159, 0)
        case "file": return rgb(86, 180, 233)
        case "picture": return rgb(0, 158, 115)
        case "time": return rgb(213, 94, 0)
        case "photo": return rgb(204, 121, 167)
        case "music": return rgb(181, 160, 0)
        case "doc": return .primary
        default: return .gray
        }
    }

    static func icon(_ family: String) -> String {
        switch family {
        case "where": return "externaldrive"
        case "what": return "square.grid.2x2"
        case "file": return "doc"
        case "picture": return "photo"
        case "time": return "clock"
        case "photo": return "camera"
        case "music": return "music.note"
        case "doc": return "doc.text.magnifyingglass"
        default: return "line.3.horizontal.decrease"
        }
    }
}

/// The chosen values, as pills in the search box (✕ takes one out; a left-
/// out one reads "not …").
struct FilterPills: View {
    @ObservedObject var model: LibraryModel
    @ObservedObject var drives: DrivesModel

    /// A place's pill is the places' blue; a kind's or type's, its kind's colour.
    static func tint(_ p: LibraryModel.Pill) -> Color {
        if p.isPlace { return Palette.place }
        if let k = Palette.kind(ofToken: p.token) { return Palette.kind(k) }
        return .accentColor
    }

    var body: some View {
        HStack(spacing: 3) {
            ForEach(model.pills, id: \.token) { p in
                HStack(spacing: 2) {
                    let wait = p.isPlace ? drives.waiting(named: p.label) : nil
                    if p.isPlace {
                        Image(systemName: wait != nil ? "hourglass" : p.label == L("place.thisMac") ? "desktopcomputer" : "externaldrive")
                    }
                    Text(p.excluded ? String(format: L("choices.not"), p.label) : p.label)
                        .strikethrough(p.excluded)
                        .lineLimit(1)
                    if let wait {
                        Text(wait).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Button { model.removePill(p) } label: { Image(systemName: "xmark") }
                        .buttonStyle(.plain)
                        .help(L("choices.remove"))
                }
                .font(.caption)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Capsule().fill(Self.tint(p).opacity(p.excluded ? 0.10 : 0.22)))
                .overlay(Capsule().strokeBorder(Self.tint(p).opacity(p.excluded ? 0.3 : 0.7), lineWidth: 1))
                .fixedSize()
            }
        }
    }
}
