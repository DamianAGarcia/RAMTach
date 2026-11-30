import AppKit
import SwiftUI
import WidgetKit
import UserNotifications

@MainActor
final class AppState: ObservableObject {
    @Published private(set) var system = SystemMemory.zero
    @Published private(set) var groups: [ProcessGroup] = []
    @Published private(set) var ollamaRunning = false
    @Published private(set) var ollamaModels: [OllamaModel] = []
    /// Ollama answered but its model list couldn't be fully read.
    @Published private(set) var ollamaUnreadable = false
    /// Model names picked out of an unreadable reply (no sizes), so they can still be unloaded.
    @Published private(set) var ollamaUnreadableNames: [String] = []
    @Published private(set) var lmStudioModels: [String] = []
    @Published private(set) var busy = false
    @Published var status: String?

    // Settings
    @Published var autoGuard: Bool { didSet { defaults.set(autoGuard, forKey: "autoGuard") } }
    @Published var guardThreshold: Double { didSet { defaults.set(guardThreshold, forKey: "guardThreshold") } }
    @Published var keywordsText: String { didSet { defaults.set(keywordsText, forKey: "keywords") } }

    var aiGroups: [ProcessGroup] { groups.filter(\.isAI) }
    var otherGroups: [ProcessGroup] { groups.filter { !$0.isAI } }
    var aiBytes: UInt64 { aiGroups.reduce(0) { $0 + $1.bytes } }
    var hasLoadedModels: Bool {
        !ollamaModels.isEmpty || !ollamaUnreadableNames.isEmpty || !lmStudioModels.isEmpty
    }
    var lmStudioRunning: Bool { groups.contains { $0.name.lowercased().contains("lm studio") } }

    private let defaults = UserDefaults.standard
    private var timer: Timer?
    private var pressureSource: DispatchSourceMemoryPressure?
    private var refreshing = false
    private var lastWidgetPush = Date.distantPast
    private var lastPressure = PressureLevel.normal
    private var lastGuardFire = Date.distantPast

    init() {
        defaults.register(defaults: [
            "autoGuard": true, "guardThreshold": 0.90, "keywords": AIKeywords.defaultList,
        ])
        autoGuard = defaults.bool(forKey: "autoGuard")
        guardThreshold = defaults.double(forKey: "guardThreshold")
        keywordsText = defaults.string(forKey: "keywords") ?? AIKeywords.defaultList

        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
        startMonitoring()
    }

    // MARK: Monitoring

    private func startMonitoring() {
        Task { await refresh() }
        timer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.refresh() }
        }
        // React instantly when macOS itself signals memory pressure.
        let source = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .main)
        source.setEventHandler { [weak self] in
            Task { @MainActor in await self?.refresh() }
        }
        source.resume()
        pressureSource = source

        // The widget's "Unload AI" button runs in the sandboxed widget, which can reach Ollama
        // but can't run LM Studio's `lms` tool. It pings us so we can unload LM Studio too.
        DistributedNotificationCenter.default().addObserver(
            forName: UnloadAllModelsIntent.notificationName, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in await self?.unloadAllModels() }
        }
    }

    /// The timer skips a tick if a refresh is already running. Callers that need fresh
    /// numbers afterwards (Free memory now, post-action refreshes) wait their turn instead.
    func refresh(waitIfBusy: Bool = false) async {
        if refreshing {
            guard waitIfBusy else { return }
            while refreshing { try? await Task.sleep(for: .milliseconds(50)) }
        }
        refreshing = true
        defer { refreshing = false }

        let keywords = AIKeywords.parse(keywordsText)
        let (sys, procs) = await Task.detached(priority: .utility) {
            (MemoryProbe.system(), MemoryProbe.processGroups(aiKeywords: keywords))
        }.value
        system = sys
        groups = procs

        switch await OllamaClient.status() {
        case .running(let models):
            ollamaRunning = true; ollamaUnreadable = false; ollamaModels = models
            ollamaUnreadableNames = []
        case .unreadable(let names):
            ollamaRunning = true; ollamaUnreadable = true; ollamaModels = []
            ollamaUnreadableNames = names
        case .notRunning:
            ollamaRunning = false; ollamaUnreadable = false; ollamaModels = []
            ollamaUnreadableNames = []
        }
        lmStudioModels = lmStudioRunning ? await LMStudio.loadedModels() : []

        pushToWidget(force: sys.pressure != lastPressure)
        lastPressure = sys.pressure
        await runGuardIfNeeded()
    }

    // MARK: Auto-guard

    private func runGuardIfNeeded() async {
        guard autoGuard, hasLoadedModels else { return }
        let overLimit = system.pressure == .critical || system.usedFraction >= guardThreshold
        guard overLimit, Date().timeIntervalSince(lastGuardFire) > 120 else { return }
        lastGuardFire = Date()

        let count = await unloadModelsQuietly()
        guard count > 0 else { return }
        notify(title: "Memory running low",
               body: "RAMTach unloaded \(count) local AI model\(count == 1 ? "" : "s") to ease off before redline.")
        scheduleRefresh()
    }

    // MARK: Actions

    func unloadAllModels() async {
        busy = true
        let count = await unloadModelsQuietly()
        busy = false
        show(count == 0 ? "No models were loaded." : "Unloaded \(count) model\(count == 1 ? "" : "s").")
        scheduleRefresh()
    }

    func unloadOllama(_ name: String) async {
        let ok = await OllamaClient.unload(name)
        show(ok ? "Unloaded \(name) and cleared its context."
                : "Ollama didn't unload \(name). Is it still running?")
        scheduleRefresh()
    }

    func unloadLMStudio(_ id: String) async {
        switch await LMStudio.unload(id) {
        case .ok: show("Unloaded \(id).")
        case .noCLI: show("LM Studio's lms tool isn't installed. Run ~/.lmstudio/bin/lms bootstrap once.")
        case .failed: show("LM Studio couldn't unload \(id).")
        }
        scheduleRefresh()
    }

    func quit(_ group: ProcessGroup, force: Bool) {
        guard group.canQuit else {
            show("\(group.name) is protected and can't be quit from RAMTach.")
            return
        }
        if let path = group.bundlePath,
           let app = NSWorkspace.shared.runningApplications.first(where: { $0.bundleURL?.path == path }) {
            // false means macOS didn't deliver the request (e.g. the app already quit).
            guard force ? app.forceTerminate() : app.terminate() else {
                show("\(group.name) didn't accept the quit request.")
                scheduleRefresh()
                return
            }
        } else {
            // Only signal pids that still run the same program we listed. If a process
            // exited and macOS reused its pid since the last refresh, leave it alone.
            let live = group.pids.filter { pid in
                guard let seen = group.paths[pid] else { return false }
                return MemoryProbe.executablePath(pid) == seen
            }
            guard !live.isEmpty else {
                show("\(group.name) has already quit.")
                scheduleRefresh()
                return
            }
            for pid in live { kill(pid, force ? SIGKILL : SIGTERM) }
        }
        show(force ? "Force quit \(group.name)." : "Asked \(group.name) to quit.")
        scheduleRefresh()
    }

    /// Runs macOS's `purge`, which drops the disk cache. Asks for your admin password.
    /// It rarely helps with AI models (unloading them does) but can help after heavy file work.
    func purgeDiskCache() async {
        busy = true
        let script = "do shell script \"/usr/sbin/purge\" with administrator privileges"
        let code = await Shell.run("/usr/bin/osascript", ["-e", script])
        busy = false
        show(code == 0 ? "Disk cache purged." : "Purge cancelled.")
        scheduleRefresh()
    }

    /// The big button: unload every model, then report what was freed.
    func freeMemoryNow() async {
        let before = system.used
        busy = true
        _ = await unloadModelsQuietly()
        try? await Task.sleep(for: .seconds(1.5))
        busy = false
        await refresh(waitIfBusy: true)
        let freed = before > system.used ? before - system.used : 0
        show(freed > 0 ? "Freed about \(formatBytes(freed))." : "Nothing big to free. Try quitting a heavy app below.")
    }

    // MARK: Helpers

    private func unloadModelsQuietly() async -> Int {
        var count = 0
        if ollamaRunning { count += await OllamaClient.unloadAll() }
        if lmStudioRunning {
            // Count what actually left: compare the loaded list before and after.
            let before = Set(lmStudioModels)
            if await LMStudio.unload() == .ok {
                let after = Set(await LMStudio.loadedModels())
                count += before.subtracting(after).count
            }
        }
        return count
    }

    private func scheduleRefresh() {
        Task {
            try? await Task.sleep(for: .seconds(1))
            await refresh(waitIfBusy: true)
            pushToWidget(force: true)
        }
    }

    private func show(_ message: String) {
        status = message
        Task {
            try? await Task.sleep(for: .seconds(6))
            if status == message { status = nil }
        }
    }

    private func notify(title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    private func pushToWidget(force: Bool = false) {
        guard force || Date().timeIntervalSince(lastWidgetPush) > 60 else { return }
        lastWidgetPush = Date()
        let top = groups.prefix(8).map { AppMemoryEntry(name: $0.name, bytes: $0.bytes, isAI: $0.isAI) }
        SharedStore.save(MemorySnapshot(
            date: .now, totalBytes: system.total, usedBytes: system.used,
            swapUsedBytes: system.swapUsed, pressure: system.pressure, aiBytes: aiBytes,
            topApps: Array(top), loadedModels: ollamaModels.map(\.name) + ollamaUnreadableNames + lmStudioModels,
            redline: guardThreshold))
        WidgetCenter.shared.reloadAllTimelines()
    }
}
