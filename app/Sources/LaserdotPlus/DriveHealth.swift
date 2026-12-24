import AppKit
import LaserdotKit
import SwiftUI

/// Drive Health (0.1.47, the owner's redesign): each disk plugged in, with
/// what the disk itself reports about its health (its S.M.A.R.T. status, from
/// `diskutil`, read off the main thread), how it is connected, whether it is
/// an SSD, its file system and free space. Many USB drives don't pass their
/// health report on: they say so. Nothing is written anywhere.
struct DriveHealthView: View {
    @ObservedObject var drives: DrivesModel
    @Environment(\.dismiss) private var dismiss
    @State private var rows: [HealthRow] = []
    @State private var reading = true

    struct HealthRow: Identifiable {
        let id: String
        let name: String
        let health: String // "good", "failing", "unknown"
        let media: String
        let bus: String
        let solid: Bool?
        let fs: String
        let total: UInt64
        let free: UInt64
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(L("health.title"), systemImage: "waveform.path.ecg").font(.headline)
                Spacer()
                Button(L("action.done")) { dismiss() }.keyboardShortcut(.defaultAction)
            }
            Text(L("health.intro")).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if reading && rows.isEmpty {
                ProgressView().frame(maxWidth: .infinity)
            }
            ScrollView {
                VStack(spacing: 10) {
                    ForEach(rows) { r in card(r) }
                }
            }
        }
        .padding(16)
        .frame(minWidth: 520, minHeight: 360)
        .task { await load() }
    }

    private func card(_ r: HealthRow) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: r.health == "good" ? "checkmark.seal.fill" : r.health == "failing" ? "exclamationmark.octagon.fill" : "questionmark.circle")
                .font(.title2)
                .foregroundStyle(r.health == "good" ? Color.green : r.health == "failing" ? Color.red : Color.secondary)
                .frame(width: 30)
            VStack(alignment: .leading, spacing: 3) {
                Text(r.name).font(.callout.weight(.semibold))
                Text(L("health." + r.health)).font(.callout)
                    .foregroundStyle(r.health == "failing" ? Color.red : Color.primary)
                Text([r.media, r.bus, r.solid.map { $0 ? L("health.ssd") : L("health.hdd") } ?? "", r.fs]
                    .filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
                if r.total > 0 {
                    Text(Sidebar.usedText(total: r.total, free: r.free)).font(.caption).foregroundStyle(.secondary)
                    FullBar(total: r.total, free: r.free).frame(maxWidth: 260)
                }
            }
            Spacer()
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.secondary.opacity(0.08)))
    }

    private func load() async {
        let mounts = [("/", L("place.thisMac"))] + drives.drives.map { ($0.mount, $0.name) }
        let found = await Task.detached(priority: .utility) { () -> [HealthRow] in
            mounts.map { Self.read(mount: $0.0, name: $0.1) }
        }.value
        rows = found
        reading = false
    }

    /// `diskutil info -plist <mount>`: the disk's own report.
    nonisolated static func read(mount: String, name: String) -> HealthRow {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/diskutil")
        p.arguments = ["info", "-plist", mount]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        var info: [String: Any] = [:]
        if (try? p.run()) != nil {
            let data = out.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            info = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any] ?? [:]
        }
        let smart = (info["SMARTStatus"] as? String) ?? ""
        let health = smart == "Verified" ? "good" : smart == "Failing" ? "failing" : "unknown"
        let v = try? URL(fileURLWithPath: mount).resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey])
        return HealthRow(id: mount, name: name, health: health,
                         media: (info["MediaName"] as? String) ?? "",
                         bus: (info["BusProtocol"] as? String) ?? "",
                         solid: info["SolidState"] as? Bool,
                         fs: (info["FilesystemName"] as? String) ?? "",
                         total: UInt64(max(v?.volumeTotalCapacity ?? 0, 0)),
                         free: UInt64(max(v?.volumeAvailableCapacityForImportantUsage ?? 0, 0)))
    }
}
