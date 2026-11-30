import Foundation
import SwiftUI
import os

// Shared by the menu bar app and the desktop widget.

enum PressureLevel: String, Codable {
    case normal, warning, critical

    var color: Color {
        switch self {
        case .normal: return .green
        case .warning: return Tach.caution
        case .critical: return Tach.redline
        }
    }

    var symbol: String {
        switch self {
        case .normal: return "memorychip"
        case .warning: return "exclamationmark.triangle"
        case .critical: return "exclamationmark.octagon.fill"
        }
    }

    var label: String { rawValue.capitalized }
}

struct AppMemoryEntry: Codable, Hashable, Identifiable {
    var id: String { name }
    let name: String
    let bytes: UInt64
    let isAI: Bool
}

struct MemorySnapshot: Codable {
    var date: Date
    var totalBytes: UInt64
    var usedBytes: UInt64
    var swapUsedBytes: UInt64
    var pressure: PressureLevel
    var aiBytes: UInt64
    var topApps: [AppMemoryEntry]
    var loadedModels: [String]
    /// The user's auto-unload threshold, drawn as the redline. Optional so older snapshots decode.
    var redline: Double? = nil

    var usedFraction: Double {
        totalBytes == 0 ? 0 : min(1, Double(usedBytes) / Double(totalBytes))
    }
    var aiFraction: Double {
        totalBytes == 0 ? 0 : min(1, Double(aiBytes) / Double(totalBytes))
    }

    static let placeholder = MemorySnapshot(
        date: .now, totalBytes: 32 << 30, usedBytes: 21 << 30, swapUsedBytes: 0,
        pressure: .normal, aiBytes: 9 << 30,
        topApps: [
            .init(name: "Ollama", bytes: 9 << 30, isAI: true),
            .init(name: "Google Chrome", bytes: 4 << 30, isAI: false),
            .init(name: "Xcode", bytes: 3 << 30, isAI: false),
            .init(name: "Slack", bytes: 1 << 30, isAI: false),
        ],
        loadedModels: ["llama3.1:8b"])
}

enum SharedStore {
    static var groupID: String {
        Bundle.main.object(forInfoDictionaryKey: "AppGroupID") as? String ?? ""
    }
    private static var defaults: UserDefaults? { UserDefaults(suiteName: groupID) }
    private static let key = "snapshot"
    private static let log = Logger(subsystem: "ramwatch", category: "SharedStore")

    static func save(_ snapshot: MemorySnapshot) {
        guard let defaults else {
            log.error("save: no defaults for group '\(groupID, privacy: .public)'"); return
        }
        do {
            defaults.set(try JSONEncoder().encode(snapshot), forKey: key)
            log.info("save ok to '\(groupID, privacy: .public)'")
        } catch {
            log.error("save encode failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    static func load() -> MemorySnapshot? {
        guard let defaults else {
            log.error("load: no defaults for group '\(groupID, privacy: .public)'"); return nil
        }
        guard let data = defaults.data(forKey: key) else {
            log.error("load: no snapshot in '\(groupID, privacy: .public)'"); return nil
        }
        do {
            return try JSONDecoder().decode(MemorySnapshot.self, from: data)
        } catch {
            log.error("load decode failed: \(String(describing: error), privacy: .public)")
            return nil
        }
    }
}

func formatBytes(_ bytes: UInt64) -> String {
    let gb = Double(bytes) / 1_073_741_824
    if gb >= 1 { return String(format: "%.1f GB", gb) }
    return String(format: "%.0f MB", Double(bytes) / 1_048_576)
}
