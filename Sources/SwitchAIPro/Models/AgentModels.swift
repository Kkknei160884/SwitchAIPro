import AppKit
import Foundation
import SwiftUI

enum AgentKind: String, Codable, CaseIterable {
    case ide = "IDE"
    case desktop = "Desktop"
    case cli = "CLI"
    case localModel = "Local LLM"
}

enum AgentActivityState: Equatable {
    case running(task: String)
    case completed(task: String, finishedAt: Date)
    case idle

    var isExecuting: Bool {
        if case .running = self { return true }
        return false
    }

    var isCompleted: Bool {
        if case .completed = self { return true }
        return false
    }

    var taskTitle: String? {
        switch self {
        case .running(let task):
            return task
        case .completed(let task, _):
            return task
        case .idle:
            return nil
        }
    }
}

struct RunningAgent: Identifiable, Equatable {
    let id: String
    let name: String
    let kind: AgentKind
    let primaryPID: pid_t
    let hostAppPID: pid_t?
    let bundleIdentifier: String?
    let bundleURL: URL?
    let memoryBytes: UInt64
    let cpuPercent: Double
    let processCount: Int
    var state: AgentActivityState
    let accentHex: UInt32
    let symbolFallback: String
    let isAntigravity: Bool

    static func == (lhs: RunningAgent, rhs: RunningAgent) -> Bool {
        lhs.id == rhs.id &&
        lhs.primaryPID == rhs.primaryPID &&
        lhs.memoryBytes == rhs.memoryBytes &&
        Int(lhs.cpuPercent * 10) == Int(rhs.cpuPercent * 10) &&
        lhs.state == rhs.state &&
        lhs.processCount == rhs.processCount
    }

    var memoryMB: Double {
        Double(memoryBytes) / (1024.0 * 1024.0)
    }

    var formattedMemory: String {
        MemoryFormatter.format(bytes: memoryBytes)
    }

    var accentColor: Color {
        Color(hex: accentHex)
    }
}

struct SystemMemorySnapshot: Equatable {
    var usedBytes: UInt64 = 0
    var totalBytes: UInt64 = ProcessInfo.processInfo.physicalMemory
    var aiTotalBytes: UInt64 = 0
    var wiredBytes: UInt64 = 0
    var compressedBytes: UInt64 = 0

    var usageRatio: Double {
        guard totalBytes > 0 else { return 0 }
        return min(max(Double(usedBytes) / Double(totalBytes), 0), 1)
    }

    var aiShareOfTotal: Double {
        guard totalBytes > 0 else { return 0 }
        return min(max(Double(aiTotalBytes) / Double(totalBytes), 0), 1)
    }

    var aiShareOfUsed: Double {
        guard usedBytes > 0 else { return 0 }
        return min(max(Double(aiTotalBytes) / Double(usedBytes), 0), 1)
    }
}

enum MemoryFormatter {
    static func format(bytes: UInt64) -> String {
        let mb = Double(bytes) / (1024.0 * 1024.0)
        if mb >= 1024.0 {
            return String(format: "%.2f GB", mb / 1024.0)
        } else if mb >= 100.0 {
            return String(format: "%.0f MB", mb)
        } else {
            return String(format: "%.1f MB", max(mb, 0.1))
        }
    }

    static func numberAndUnit(bytes: UInt64) -> (value: Double, decimals: Int, unit: String) {
        let mb = Double(bytes) / (1024.0 * 1024.0)
        if mb >= 1024.0 {
            return (mb / 1024.0, 2, "GB")
        } else if mb >= 100.0 {
            return (mb, 0, "MB")
        } else {
            return (max(mb, 0.1), 1, "MB")
        }
    }
}

enum AppearancePreference: String, CaseIterable, Identifiable {
    case system = "自适应"
    case light = "柔光浅色"
    case dark = "深空暗色"

    var id: String { rawValue }

    var symbolName: String {
        switch self {
        case .system: return "circle.lefthalf.filled"
        case .light: return "sun.max.fill"
        case .dark: return "moon.stars.fill"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    var nsAppearance: NSAppearance? {
        switch self {
        case .system: return nil
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        }
    }
}

extension Color {
    init(hex: UInt32, opacity: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: opacity)
    }
}
