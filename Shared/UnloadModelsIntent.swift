import AppIntents
import Foundation
import WidgetKit

/// Powers the "Unload AI" button on the desktop widget (and appears in Shortcuts).
struct UnloadAllModelsIntent: AppIntent {
    static let notificationName = Notification.Name("ramwatch.unloadAllModels")

    static var title: LocalizedStringResource = "Unload Local AI Models"
    static var description = IntentDescription("Unloads every model loaded in Ollama to free up memory.")

    func perform() async throws -> some IntentResult {
        await OllamaClient.unloadAll()
        // Ask the menu bar app (if running) to unload LM Studio models and refresh the snapshot.
        DistributedNotificationCenter.default().postNotificationName(
            Self.notificationName, object: nil, userInfo: nil, deliverImmediately: true)
        if var snapshot = SharedStore.load() {
            snapshot.loadedModels = []
            SharedStore.save(snapshot)
        }
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}
