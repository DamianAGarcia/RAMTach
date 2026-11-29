import Foundation

/// LM Studio support: lists loaded models through its local server (port 1234,
/// when enabled) and unloads them with the `lms` command-line tool LM Studio installs.
enum LMStudio {
    static var cliPath: String? {
        let path = NSHomeDirectory() + "/.lmstudio/bin/lms"
        return FileManager.default.isExecutableFile(atPath: path) ? path : nil
    }

    static func loadedModels() async -> [String] {
        struct Response: Decodable {
            struct Model: Decodable { let id: String; let state: String? }
            let data: [Model]
        }
        var request = URLRequest(url: URL(string: "http://127.0.0.1:1234/api/v0/models")!)
        request.timeoutInterval = 1
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let decoded = try? JSONDecoder().decode(Response.self, from: data) else { return [] }
        return decoded.data.filter { $0.state == "loaded" }.map(\.id)
    }

    enum UnloadResult { case ok, noCLI, failed }

    @discardableResult
    static func unload(_ identifier: String? = nil) async -> UnloadResult {
        guard let cli = cliPath else { return .noCLI }
        let args = identifier.map { ["unload", $0] } ?? ["unload", "--all"]
        return await Shell.run(cli, args) == 0 ? .ok : .failed
    }
}

enum Shell {
    static func run(_ path: String, _ args: [String]) async -> Int32 {
        await withCheckedContinuation { continuation in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: path)
            process.arguments = args
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            process.terminationHandler = { continuation.resume(returning: $0.terminationStatus) }
            do { try process.run() } catch { continuation.resume(returning: -1) }
        }
    }
}
