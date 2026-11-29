import Foundation

/// Talks to the local Ollama server (default http://127.0.0.1:11434).
/// Unloading a model frees its RAM and throws away its context (KV cache).
struct OllamaModel: Decodable, Identifiable, Hashable {
    let name: String
    let size: UInt64
    let size_vram: UInt64?
    var id: String { name }
}

enum OllamaClient {
    static let baseURL = URL(string: "http://127.0.0.1:11434")!

    /// Returns nil when Ollama isn't running.
    static func loadedModels() async -> [OllamaModel]? {
        struct Response: Decodable { let models: [OllamaModel]? }
        var request = URLRequest(url: baseURL.appending(path: "api/ps"))
        request.timeoutInterval = 1.5
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return (try? JSONDecoder().decode(Response.self, from: data))?.models ?? []
    }

    /// Setting keep_alive to 0 tells Ollama to evict the model immediately.
    static func unload(_ name: String) async {
        let body: [String: Any] = ["model": name, "keep_alive": 0]
        if await post("api/generate", body) { return }
        _ = await post("api/embed", body)   // embedding-only models reject /generate
    }

    @discardableResult
    static func unloadAll() async -> Int {
        let models = await loadedModels() ?? []
        for model in models { await unload(model.name) }
        return models.count
    }

    private static func post(_ path: String, _ body: [String: Any]) async -> Bool {
        var request = URLRequest(url: baseURL.appending(path: path))
        request.httpMethod = "POST"
        request.timeoutInterval = 10
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        guard let (_, response) = try? await URLSession.shared.data(for: request) else { return false }
        return (response as? HTTPURLResponse)?.statusCode == 200
    }
}
