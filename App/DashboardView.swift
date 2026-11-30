import SwiftUI
import AppKit
import ServiceManagement

struct DashboardView: View {
    @EnvironmentObject var state: AppState
    @Environment(\.openWindow) private var openWindow
    var isPanel = false

    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            UsageBar(total: state.system.total, used: state.system.used,
                     ai: state.aiBytes, pressure: state.system.pressure,
                     redline: state.guardThreshold)
            stats
            Divider()
            aiSection
            Divider()
            appsSection
            if !isPanel {
                Divider()
                actions
                settings
            }
            if let status = state.status {
                Text(status).font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .frame(width: isPanel ? 300 : 360)
    }

    // MARK: Sections

    private var header: some View {
        HStack {
            Text("Memory").font(.headline)
            Spacer()
            Label(state.system.pressure.label, systemImage: "circle.fill")
                .font(.caption.weight(.semibold))
                .foregroundStyle(state.system.pressure.color)
                .help("macOS memory pressure. Yellow or red means your Mac is starting to struggle.")
        }
    }

    private var stats: some View {
        HStack(spacing: 16) {
            stat("Used", "\(formatBytes(state.system.used)) of \(formatBytes(state.system.total))")
            stat("Local AI", formatBytes(state.aiBytes), color: Tach.ai)
            stat("Swap", formatBytes(state.system.swapUsed),
                 color: state.system.swapUsed > (2 << 30) ? Tach.caution : .secondary)
        }
    }

    private func stat(_ title: String, _ value: String, color: Color = .primary) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption2).foregroundStyle(.secondary)
            Text(value).font(.callout.monospacedDigit()).foregroundStyle(color)
        }
    }

    private var aiSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Local AI").font(.subheadline.weight(.semibold))
                Spacer()
                Button("Unload all") { Task { await state.unloadAllModels() } }
                    .controlSize(.small)
                    .disabled(!state.hasLoadedModels || state.busy)
                    .help("Unloads every loaded model. This frees its RAM and clears its context.")
            }

            if state.ollamaRunning {
                if state.ollamaUnreadable {
                    note("Ollama is running, but its model list couldn't be fully read.")
                } else if state.ollamaModels.isEmpty {
                    note("Ollama is running, no models loaded.")
                }
                ForEach(state.ollamaModels) { model in
                    modelRow(name: model.name, detail: "Ollama · \(formatBytes(model.size))") {
                        Task { await state.unloadOllama(model.name) }
                    }
                }
                ForEach(state.ollamaUnreadableNames, id: \.self) { name in
                    modelRow(name: name, detail: "Ollama · size unknown") {
                        Task { await state.unloadOllama(name) }
                    }
                }
            }

            ForEach(state.lmStudioModels, id: \.self) { id in
                modelRow(name: id, detail: "LM Studio") { Task { await state.unloadLMStudio(id) } }
            }

            if state.aiGroups.isEmpty {
                note("No local AI apps detected.")
            } else {
                ForEach(state.aiGroups) { group in
                    AppRow(group: group, total: state.system.total, tint: Tach.ai) { force in
                        state.quit(group, force: force)
                    }
                }
            }
        }
    }

    private var appsSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Top apps").font(.subheadline.weight(.semibold))
            ForEach(state.otherGroups.prefix(isPanel ? 5 : 8)) { group in
                AppRow(group: group, total: state.system.total, tint: .blue) { force in
                    state.quit(group, force: force)
                }
            }
        }
    }

    private var actions: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                Task { await state.freeMemoryNow() }
            } label: {
                Label(state.busy ? "Working…" : "Free memory now", systemImage: "bolt.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(state.busy)

            HStack {
                Button("Purge disk cache…") { Task { await state.purgeDiskCache() } }
                    .help("Runs macOS 'purge' (asks for your password). Mostly frees file cache, not app memory.")
                Spacer()
                Button("Live panel") {
                    openWindow(id: "live-panel")
                    NSApp.activate()
                }
                Button("Quit") { NSApp.terminate(nil) }
            }
            .controlSize(.small)
        }
    }

    private var settings: some View {
        DisclosureGroup("Settings") {
            VStack(alignment: .leading, spacing: 8) {
                Toggle("Auto-unload models when memory is low", isOn: $state.autoGuard)
                HStack {
                    Text("Trigger at")
                    Slider(value: $state.guardThreshold, in: 0.70...0.98, step: 0.01)
                    Text("\(Int(state.guardThreshold * 100))%").monospacedDigit()
                }
                .disabled(!state.autoGuard)
                note("Also triggers whenever macOS reports critical memory pressure.")

                Text("AI app names (comma separated)").font(.caption)
                TextField("", text: $state.keywordsText, axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .font(.caption)
                    .lineLimit(2...4)

                Toggle("Launch at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, enabled in
                        do {
                            try enabled ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister()
                        } catch {
                            state.status = "Couldn't change Launch at login: \(error.localizedDescription)"
                        }
                        // Show what macOS actually did (it can refuse, or need approval in Settings).
                        let actual = SMAppService.mainApp.status == .enabled
                        if actual != launchAtLogin { launchAtLogin = actual }
                    }
            }
            .padding(.top, 6)
        }
        .font(.callout)
    }

    // MARK: Pieces

    private func modelRow(name: String, detail: String, unload: @escaping () -> Void) -> some View {
        HStack {
            Image(systemName: "cpu").foregroundStyle(Tach.ai)
            VStack(alignment: .leading, spacing: 0) {
                Text(name).lineLimit(1)
                Text(detail).font(.caption2).foregroundStyle(.secondary)
            }
            Spacer()
            Button(action: unload) { Image(systemName: "eject.fill") }
                .buttonStyle(.borderless)
                .help("Unload this model (frees RAM and clears its context)")
        }
        .font(.callout)
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(.secondary)
    }
}

struct AppRow: View {
    let group: ProcessGroup
    let total: UInt64
    let tint: Color
    let onQuit: (Bool) -> Void

    /// Quit only from the right-click menu, so a stray click can't end your work
    /// (quitting Claude Code would end its running sessions).
    private static let menuOnly: Set<String> = [FriendlyNames.claudeCode]
    private var canQuit: Bool { group.canQuit }
    private var showsQuitButton: Bool { canQuit && !Self.menuOnly.contains(group.name) }

    var body: some View {
        HStack(spacing: 8) {
            icon
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(group.name).lineLimit(1)
                    Spacer()
                    Text(formatBytes(group.bytes)).monospacedDigit().foregroundStyle(.secondary)
                }
                GeometryReader { geo in
                    Capsule().fill(tint.opacity(0.7))
                        .frame(width: geo.size.width * min(1, Double(group.bytes) / Double(max(total, 1))))
                }
                .frame(height: 3)
            }
            if showsQuitButton {
                Button { onQuit(false) } label: { Image(systemName: "xmark.circle") }
                    .buttonStyle(.borderless)
                    .help("Quit \(group.name). Right-click for Force Quit.")
            }
        }
        .font(.callout)
        .contextMenu {
            if canQuit {
                Button("Quit \(group.name)") { onQuit(false) }
                Button("Force Quit \(group.name)", role: .destructive) { onQuit(true) }
            }
        }
    }

    @ViewBuilder private var icon: some View {
        if let path = group.bundlePath {
            Image(nsImage: NSWorkspace.shared.icon(forFile: path))
                .resizable().frame(width: 16, height: 16)
        } else {
            Image(systemName: "terminal").frame(width: 16, height: 16).foregroundStyle(.secondary)
        }
    }
}

struct UsageBar: View {
    let total: UInt64
    let used: UInt64
    let ai: UInt64
    let pressure: PressureLevel
    let redline: Double

    var body: some View {
        VStack(spacing: 2) {
            GeometryReader { geo in
                let width = geo.size.width
                let usedWidth = width * fraction(used)
                ZStack(alignment: .leading) {
                    Capsule().fill(.quaternary)
                    // Redline zone: from the auto-unload threshold to full.
                    Rectangle().fill(Tach.redline.opacity(0.3))
                        .frame(width: width * (1 - redline))
                        .offset(x: width * redline)
                    Capsule().fill(Tach.zoneColor(used: fraction(used), redline: redline, pressure: pressure).gradient)
                        .frame(width: usedWidth)
                    Capsule().fill(Tach.ai.gradient).frame(width: min(usedWidth, width * fraction(ai)))
                }
                .clipShape(Capsule())
            }
            .frame(height: 10)
            ticks
        }
        .help("Orange: local AI. Red zone: redline (auto-unload threshold).")
    }

    /// Tach-style tick marks every 10%, longer at 0/50/100, red inside the redline zone.
    private var ticks: some View {
        GeometryReader { geo in
            ForEach(0...10, id: \.self) { i in
                let f = Double(i) / 10
                Rectangle()
                    .fill(f >= redline - 0.001 ? Tach.redline : Color.secondary.opacity(0.6))
                    .frame(width: 1, height: i % 5 == 0 ? 5 : 3)
                    .offset(x: min(geo.size.width - 1, geo.size.width * f))
            }
        }
        .frame(height: 5)
    }

    private func fraction(_ value: UInt64) -> Double {
        total == 0 ? 0 : min(1, Double(value) / Double(total))
    }
}
