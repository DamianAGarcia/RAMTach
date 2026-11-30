import WidgetKit
import SwiftUI
import AppIntents

// The desktop / Notification Center widget. Data comes from the menu bar app,
// which writes a snapshot to the shared App Group about once a minute.

struct RAMEntry: TimelineEntry {
    let date: Date
    let snapshot: MemorySnapshot
    let isPlaceholder: Bool

    /// Seconds after which a snapshot means the menu bar app has stopped updating.
    static let staleAfter: TimeInterval = 600
}

struct RAMProvider: TimelineProvider {
    func placeholder(in context: Context) -> RAMEntry {
        RAMEntry(date: .now, snapshot: .placeholder, isPlaceholder: true)
    }

    func getSnapshot(in context: Context, completion: @escaping (RAMEntry) -> Void) {
        completion(current(preview: context.isPreview))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<RAMEntry>) -> Void) {
        let now = current(preview: false)
        var entries = [now]
        // If the app stops sending data, flip to "Open RAMTach" right when the snapshot
        // turns stale instead of waiting for the next 5-minute reload.
        let staleAt = now.snapshot.date.addingTimeInterval(RAMEntry.staleAfter)
        if !now.isPlaceholder, staleAt > now.date {
            entries.append(RAMEntry(date: staleAt, snapshot: now.snapshot, isPlaceholder: false))
        }
        completion(Timeline(entries: entries, policy: .after(.now.addingTimeInterval(300))))
    }

    private func current(preview: Bool) -> RAMEntry {
        if let snapshot = SharedStore.load() {
            return RAMEntry(date: .now, snapshot: snapshot, isPlaceholder: false)
        }
        return RAMEntry(date: .now, snapshot: .placeholder, isPlaceholder: !preview)
    }
}

struct RAMWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: RAMEntry
    private var s: MemorySnapshot { entry.snapshot }
    // Uses the entry's date (not the clock) so the scheduled stale entry renders as stale.
    private var isStale: Bool { entry.date.timeIntervalSince(s.date) >= RAMEntry.staleAfter }

    var body: some View {
        Group {
            switch family {
            case .systemSmall: small
            default: wide(rows: family == .systemLarge ? 8 : 4)
            }
        }
        .redacted(reason: entry.isPlaceholder ? .placeholder : [])
    }

    private var small: some View {
        VStack(spacing: 6) {
            TachGauge(used: s.usedFraction, ai: s.aiFraction, redline: s.redline ?? Tach.defaultRedline, pressure: s.pressure)
                .frame(width: 78, height: 78)
            Text("AI \(formatBytes(s.aiBytes))").font(.caption.weight(.semibold)).foregroundStyle(Tach.ai)
            footer
        }
    }

    private func wide(rows: Int) -> some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(spacing: 6) {
                TachGauge(used: s.usedFraction, ai: s.aiFraction, redline: s.redline ?? Tach.defaultRedline, pressure: s.pressure)
                    .frame(width: 84, height: 84)
                Text("\(formatBytes(s.usedBytes)) / \(formatBytes(s.totalBytes))")
                    .font(.caption2).foregroundStyle(.secondary)
                Button(intent: UnloadAllModelsIntent()) {
                    Label("Unload AI", systemImage: "eject.fill").font(.caption)
                }
                .tint(Tach.ai)
                .disabled(s.loadedModels.isEmpty)
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Label(s.pressure.label, systemImage: "circle.fill")
                        .font(.caption.weight(.semibold)).foregroundStyle(s.pressure.color)
                    Spacer()
                    footer
                }
                ForEach(s.topApps.prefix(rows)) { app in
                    HStack {
                        Circle().fill(app.isAI ? Tach.ai : Color.blue).frame(width: 6, height: 6)
                        Text(app.name).font(.caption).lineLimit(1)
                        Spacer()
                        Text(formatBytes(app.bytes)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    }
                }
                if !s.loadedModels.isEmpty {
                    Text("Loaded: " + s.loadedModels.joined(separator: ", "))
                        .font(.caption2).foregroundStyle(Tach.ai).lineLimit(2)
                }
            }
        }
    }

    private var footer: some View {
        Group {
            if isStale {
                Text("Open RAMTach")
            } else {
                Text(s.date, style: .relative) + Text(" ago")
            }
        }
        .font(.caption2).foregroundStyle(.tertiary)
    }
}

struct RAMWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "RAMWidget", provider: RAMProvider()) { entry in
            RAMWidgetView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("RAMTach")
        .description("A tachometer for your RAM: see how hard local AI is pushing toward redline.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

@main
struct RAMTachWidgetBundle: WidgetBundle {
    var body: some Widget { RAMWidget() }
}
