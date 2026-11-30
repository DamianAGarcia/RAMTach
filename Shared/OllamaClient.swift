import Foundation

/// Talks to the local Ollama server (default http://127.0.0.1:11434).
/// Unloading a model frees its RAM and throws away its context (KV cache).
struct OllamaModel: Decodable, Identifiable, Hashable {
    let name: String
    let size: UInt64
    let size_vram: UInt64?
    var id: String { name }
}

enum OllamaStatus {
    case notRunning
    /// Ollama answered, but its reply didn't match the expected format (e.g. a changed API).
    /// `names` holds whatever model names could still be picked out, so they can be unloaded.
    case unreadable(names: [String])
    case running([OllamaModel])
}

enum OllamaClient {
    static let baseURL = URL(string: "http://127.0.0.1:11434")!

    static func status() async -> OllamaStatus {
        struct Response: Decodable { let models: [OllamaModel]? }
        var request = URLRequest(url: baseURL.appending(path: "api/ps"))
        request.timeoutInterval = 1.5
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return .notRunning }
        guard let decoded = try? JSONDecoder().decode(Response.self, from: data) else {
            return .unreadable(names: modelNames(in: data))
        }
        return .running(decoded.models ?? [])
    }

    /// Loose fallback: pull just the model names out of an /api/ps reply whose other
    /// fields changed shape, so the models can still be unloaded.
    static func modelNames(in data: Data) -> [String] {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let models = json["models"] as? [[String: Any]] else { return [] }
        return models.compactMap { ($0["name"] as? String) ?? ($0["model"] as? String) }
    }

    /// Setting keep_alive to 0 tells Ollama to evict the model immediately.
    /// Returns true if Ollama accepted the request.
    @discardableResult
    static func unload(_ name: String) async -> Bool {
        let body: [String: Any] = ["model": name, "keep_alive": 0]
        if await post("api/generate", body) { return true }
        return await post("api/embed", body)   // embedding-only models reject /generate
    }

    /// Unloads every loaded model and returns how many unloads Ollama accepted.
    @discardableResult
    static func unloadAll() async -> Int {
        let names: [String]
        switch await status() {
        case .notRunning: return 0
        case .unreadable(let found): names = found
        case .running(let models): names = models.map(\.name)
        }
        var unloaded = 0
        for name in names where await unload(name) { unloaded += 1 }
        return unloaded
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
